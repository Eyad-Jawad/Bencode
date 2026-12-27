const std = @import("std");
const testing = std.testing;

const ParsingIntErrors = error{
    NonDigitCharacter,
    LeadingZero,
    NegativeZero,
    EmptyPlaceholder,
    IntegerTooLarge,
    MissingDelimiter,
};

const ParsingByteStringErrors = ParsingIntErrors || error{
    NegativeLength,
    UnexpectedEOF,
    LengthTooLarge,
};

const ParsingListErrors = ParsingByteStringErrors || error{
    ListNestedTooDeep,
};

const ParsingDictionaryErrors = ParsingListErrors || error{
    KeyIsNotAString,
    DuplicateKey,
    KeysNotSorted,
    MissingValue,
    DictionaryNestedTooDeep,
};

const Item = struct {
    value: Value,
    size: u64, // the size of the string, bytes read, ex: "i42e" is size 4, "0:" is size 2, and etc.
};

const Value = union(enum) {
    number: i128,
    string: []const u8,
    list: []Item,
    dictionary: std.StringHashMap(Item),
};

const BYTE_STRING_SIZE_LIMTI = 128 * 1024;
const NESTED_TYPES_DPETH_LIMIT = 15;

fn _parseInt(digits: []const u8, negative: bool, delimiter: u8) ParsingIntErrors!Item {
    if (digits.len < 1) return ParsingIntErrors.EmptyPlaceholder; // "i-e"
    if (digits[0] == '0') {
        if (digits.len > 1 and digits[1] != delimiter) return ParsingIntErrors.LeadingZero; // "i01e", "i-01e"
        if (negative) return ParsingIntErrors.NegativeZero; // "i-0e"
    }

    var value: i128 = 0;
    for (digits, 1..) |d, i| {
        if (!(d >= '0' and d <= '9')) {
            if (d == delimiter) return Item{ .value = .{ .number = value }, .size = i + @intFromBool(negative) };
            return ParsingIntErrors.NonDigitCharacter;
        }

        const digit = d - '0';

        value = std.math.mul(i128, value, 10) catch return ParsingIntErrors.IntegerTooLarge;
        value = (if (negative) std.math.sub(i128, value, digit) else std.math.add(i128, value, digit)) catch return ParsingIntErrors.IntegerTooLarge;
    }

    return ParsingIntErrors.MissingDelimiter; // ex: "i42" with no 'e'
}

fn parseInt(c: []const u8) ParsingIntErrors!Item {
    // There's no number : "ie", "i", "e"
    if (c.len < 3 or (c.len == 3 and c[1] == '-')) return ParsingIntErrors.EmptyPlaceholder;

    std.debug.assert(c[0] == 'i');

    const number = c[1..];
    const negative: bool = number[0] == '-';
    const digits = if (negative) number[1..] else number;

    var s = try _parseInt(digits, negative, 'e');
    s.size += 1; // for the 'i' in i<int>e
    return s;
}

test "empty placeholders" {
    try testing.expectError(ParsingIntErrors.EmptyPlaceholder, parseInt("ie"));
    try testing.expectError(ParsingIntErrors.EmptyPlaceholder, parseInt("i"));
    try testing.expectError(ParsingIntErrors.EmptyPlaceholder, parseInt("e"));
    try testing.expectError(ParsingIntErrors.EmptyPlaceholder, parseInt("i-e"));
}

test "missing delimiter" {
    try testing.expectError(ParsingIntErrors.MissingDelimiter, parseInt("i42"));
}

test "leading zero" {
    try testing.expectEqual(Item{ .value = .{ .number = 0 }, .size = 3 }, parseInt("i0e"));
    try testing.expectError(ParsingIntErrors.LeadingZero, parseInt("i01e"));
    try testing.expectError(ParsingIntErrors.LeadingZero, parseInt("i-01e"));
    try testing.expectError(ParsingIntErrors.LeadingZero, parseInt("i00e"));
}

test "i128 limit" {
    try testing.expectEqual(Item{ .value = .{ .number = 170141183460469231731687303715884105727 }, .size = 41 }, parseInt("i170141183460469231731687303715884105727e"));
    try testing.expectEqual(Item{ .value = .{ .number = -170141183460469231731687303715884105728 }, .size = 42 }, parseInt("i-170141183460469231731687303715884105728e"));
    try testing.expectError(ParsingIntErrors.IntegerTooLarge, parseInt("i99994118346046923173168730371588410572678956787e"));
    try testing.expectError(ParsingIntErrors.IntegerTooLarge, parseInt("i999941183460469231731687303715884105727e"));
    try testing.expectError(ParsingIntErrors.IntegerTooLarge, parseInt("i-999941183460469231731687303715884105727e"));
    try testing.expectError(ParsingIntErrors.IntegerTooLarge, parseInt("i170141183460469231731687303715884105728e"));
    try testing.expectError(ParsingIntErrors.IntegerTooLarge, parseInt("i-170141183460469231731687303715884105729e"));
}

test "negative zero" {
    try testing.expectError(ParsingIntErrors.NegativeZero, parseInt("i-0e"));
}

test "invalid digit in number" {
    try testing.expectError(ParsingIntErrors.NonDigitCharacter, parseInt("i1a0e"));
    try testing.expectError(ParsingIntErrors.NonDigitCharacter, parseInt("i1 !0e"));
}

test "parseInt with valid input" {
    try testing.expectEqual(Item{ .value = .{ .number = 42 }, .size = 4 }, parseInt("i42e"));
    try testing.expectEqual(Item{ .value = .{ .number = -42 }, .size = 5 }, parseInt("i-42e"));
    try testing.expectEqual(Item{ .value = .{ .number = 1874801 }, .size = 9 }, parseInt("i1874801e"));
}

fn parseByteString(c: []const u8) ParsingByteStringErrors!Item {
    if (c.len < 2) return ParsingByteStringErrors.EmptyPlaceholder;

    if (c.len >= 3 and c[0] == '-') return ParsingByteStringErrors.NegativeLength;

    const length = _parseInt(c, false, ':') catch |err| switch (err) {
        ParsingIntErrors.EmptyPlaceholder => return ParsingByteStringErrors.EmptyPlaceholder,
        ParsingIntErrors.IntegerTooLarge => return ParsingByteStringErrors.IntegerTooLarge,
        ParsingIntErrors.NonDigitCharacter => return ParsingByteStringErrors.MissingDelimiter,
        else => return err,
    };

    if (length.value.number > BYTE_STRING_SIZE_LIMTI or length.value.number < 0) return ParsingByteStringErrors.LengthTooLarge;

    if (length.size > c.len) return ParsingByteStringErrors.UnexpectedEOF;

    const str_start: usize = length.size;
    const str_end: usize = str_start + @as(usize, @intCast(length.value.number));

    if (str_end > c.len) return ParsingByteStringErrors.UnexpectedEOF;

    return Item{ .value = .{ .string = c[str_start..str_end] }, .size = str_end };
}

test "byte string negative length" {
    try testing.expectError(ParsingByteStringErrors.NegativeLength, parseByteString("-2:"));
}

test "byte string missing delimiter" {
    try testing.expectError(ParsingByteStringErrors.MissingDelimiter, parseByteString("3abc"));
    try testing.expectError(ParsingByteStringErrors.EmptyPlaceholder, parseByteString("0"));
    try testing.expectError(ParsingByteStringErrors.MissingDelimiter, parseByteString("111"));
}

test "byte string unexpected EOF" {
    try testing.expectError(ParsingByteStringErrors.UnexpectedEOF, parseByteString("5:abc"));
}

test "byte string length too large" {
    try testing.expectError(ParsingByteStringErrors.LengthTooLarge, parseByteString("12312348923456784567834567844:"));
}

test "byte string empty placeholder" {
    try testing.expectError(ParsingByteStringErrors.EmptyPlaceholder, parseByteString("1"));
    try testing.expectError(ParsingByteStringErrors.EmptyPlaceholder, parseByteString(":"));
    try testing.expectError(ParsingByteStringErrors.EmptyPlaceholder, parseByteString("a"));
    try testing.expectError(ParsingByteStringErrors.EmptyPlaceholder, parseByteString(""));
}

test "byte string with valid input" {
    {
        const item = try parseByteString("0:");
        try testing.expectEqualStrings("", item.value.string);
        try testing.expectEqual(2, item.size);
    }
    {
        const item = try parseByteString("1:a");
        try testing.expectEqualStrings("a", item.value.string);
        try testing.expectEqual(3, item.size);
    }
    {
        const item = try parseByteString("7:bencode");
        try testing.expectEqualStrings("bencode", item.value.string);
        try testing.expectEqual(9, item.size);
    }
}

fn parseList(c: []const u8, allocator: std.mem.Allocator, depth: u8) anyerror!Item {
    if (depth > NESTED_TYPES_DPETH_LIMIT) return ParsingListErrors.ListNestedTooDeep;

    if (c.len < 2) return ParsingListErrors.EmptyPlaceholder;
    std.debug.assert(c[0] == 'l');

    var list: []Item = try allocator.alloc(Item, 2);
    var actual_length: usize = 0;
    var reading_ptr: usize = 1;

    while (reading_ptr < c.len and c[reading_ptr] != 'e') {
        const item = try chooseParser(c[reading_ptr..], allocator, depth + 1);

        if (list.len <= actual_length) list = try allocator.realloc(list, list.len * 2);

        list[actual_length] = item;
        actual_length += 1;
        reading_ptr += item.size;
    }

    if (reading_ptr >= c.len or c[reading_ptr] != 'e') return ParsingListErrors.MissingDelimiter;

    list = try allocator.realloc(list, actual_length);
    return .{ .value = .{ .list = list }, .size = reading_ptr + 1 };
}

test "parse list missing delimiter" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const allocator = arena.allocator();

    try testing.expectError(ParsingListErrors.MissingDelimiter, parseList("li42e", allocator, 0));
    try testing.expectError(ParsingListErrors.MissingDelimiter, parseList("l7:bencode", allocator, 0));
    try testing.expectError(ParsingListErrors.MissingDelimiter, parseList("l ", allocator, 0));
}

test "parse list empty placeholder" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const allocator = arena.allocator();

    try testing.expectError(ParsingListErrors.EmptyPlaceholder, parseList("", allocator, 0));
    try testing.expectError(ParsingListErrors.EmptyPlaceholder, parseList("l", allocator, 0));
    try testing.expectError(ParsingListErrors.EmptyPlaceholder, parseList("e", allocator, 0));
}

test "parse list with deformed items" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const allocator = arena.allocator();

    try testing.expectError(ParsingListErrors.NonDigitCharacter, parseList("li42ei4uee", allocator, 0));
    try testing.expectError(ParsingListErrors.NegativeLength, parseList("li42e-7:bencodee", allocator, 0));
    try testing.expectError(ParsingListErrors.LeadingZero, parseList("li42ei04ee", allocator, 0));
}

test "parse list with valid input" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const allocator = arena.allocator();

    const result = try parseList("li42e7:bencodeli-42eee", allocator, 0);

    const number = result.value.list[0].value.number;
    const string = result.value.list[1].value.string;
    const list = result.value.list[2];

    try testing.expectEqual(42, number);
    try testing.expectEqualStrings("bencode", string);

    const nested_number = list.value.list[0].value.number;

    try testing.expectEqual(-42, nested_number);

    try testing.expectEqual(22, result.size);
    try testing.expectEqual(7, list.size);
}

fn parseDictionary(c: []const u8, allocator: std.mem.Allocator, depth: u8) anyerror!Item {
    if (depth > NESTED_TYPES_DPETH_LIMIT) return ParsingDictionaryErrors.DictionaryNestedTooDeep;

    if (c.len < 2) return ParsingDictionaryErrors.EmptyPlaceholder;
    std.debug.assert(c[0] == 'd');

    var dict = std.StringHashMap(Item).init(allocator);
    var reading_ptr: usize = 1;
    var past_key: []const u8 = "";

    while (reading_ptr < c.len and c[reading_ptr] != 'e') {
        const key = parseByteString(c[reading_ptr..]) catch |e| switch (e) {
            ParsingByteStringErrors.NonDigitCharacter, ParsingByteStringErrors.MissingDelimiter => return ParsingDictionaryErrors.KeyIsNotAString,
            else => return e,
        };

        reading_ptr += key.size;

        if (reading_ptr >= c.len) return ParsingDictionaryErrors.UnexpectedEOF;
        if (c[reading_ptr] == 'e') return ParsingDictionaryErrors.MissingValue;

        const value = try chooseParser(c[reading_ptr..], allocator, depth + 1);
        reading_ptr += value.size;

        if (dict.get(key.value.string)) |_| {
            return ParsingDictionaryErrors.DuplicateKey;
        }

        if (std.mem.order(u8, past_key, key.value.string) != .lt) return ParsingDictionaryErrors.KeysNotSorted;
        past_key = key.value.string;

        try dict.put(key.value.string, value);
    }

    if (reading_ptr >= c.len or c[reading_ptr] != 'e') return ParsingListErrors.MissingDelimiter;

    return .{ .value = .{ .dictionary = dict }, .size = reading_ptr + 1 };
}

test "parse dictionary empty placeholder" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const allocator = arena.allocator();

    try testing.expectError(ParsingDictionaryErrors.EmptyPlaceholder, parseDictionary("", allocator, 0));
    try testing.expectError(ParsingDictionaryErrors.EmptyPlaceholder, parseDictionary("d", allocator, 0));
    try testing.expectError(ParsingDictionaryErrors.EmptyPlaceholder, parseDictionary("e", allocator, 0));
}

test "parse dictionary key is not string" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const allocator = arena.allocator();

    try testing.expectError(ParsingDictionaryErrors.KeyIsNotAString, parseDictionary("di42ei43ee", allocator, 0));
}

test "parse dictionary keys not sorted" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const allocator = arena.allocator();

    try testing.expectError(ParsingDictionaryErrors.KeysNotSorted, parseDictionary("d1:bi42e1:ai43ee", allocator, 0));
}

test "parse dictionary duplicate key" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const allocator = arena.allocator();

    try testing.expectError(ParsingDictionaryErrors.DuplicateKey, parseDictionary("d1:bi42e1:bi43ee", allocator, 0));
}

test "parse dictionary missing delimiter" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const allocator = arena.allocator();

    try testing.expectError(ParsingDictionaryErrors.MissingDelimiter, parseDictionary("d1:bi42e1:ci43e", allocator, 0));
}

test "parse dictionary valid input" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const allocator = arena.allocator();

    const dict = try parseDictionary("d7:bencodei42e4:eyadi1ee", allocator, 0);

    const num1 = dict.value.dictionary.get("bencode").?.value.number;
    const num2 = dict.value.dictionary.get("eyad").?.value.number;

    try testing.expectEqual(42, num1);
    try testing.expectEqual(1, num2);
    try testing.expectEqual(24, dict.size);
}

fn chooseParser(c: []const u8, allocator: std.mem.Allocator, depth: u8) anyerror!Item {
    if (c.len < 2) return ParsingByteStringErrors.MissingDelimiter;

    switch (c[0]) {
        'l' => return try parseList(c, allocator, depth),
        'd' => return try parseDictionary(c, allocator, depth),
        'i' => return try parseInt(c),
        '0'...'9' => return try parseByteString(c),
        else => |char| {
            if (char == '-') return ParsingByteStringErrors.NegativeLength;
            return ParsingByteStringErrors.MissingDelimiter;
        },
    }
}

test "nesting too deep" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const allocator = arena.allocator();

    try testing.expectError(ParsingDictionaryErrors.DictionaryNestedTooDeep, chooseParser("lllllllllllllllld1:ai42eeeeeeeeeeeeeeeeee", allocator, 0));
}

fn readBenCode(c: []const u8, allocator: std.mem.Allocator) ![]Item {
    var idx: usize = 0;
    var items = try allocator.alloc(Item, 3);
    var actual_size: usize = 0;

    while (idx < c.len) {
        if (actual_size >= items.len) items = try allocator.realloc(items, items.len * 2);

        const item = try chooseParser(c[idx..], allocator, 0);

        idx += item.size;
        items[actual_size] = item;
        actual_size += 1;
    }

    items = try allocator.realloc(items, actual_size);
    return items;
}

test "readBenCode with valid input" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const allocator = arena.allocator();

    const items = try readBenCode("li42eeli43ee", allocator);
    const num1 = items[0].value.list[0].value.number;
    const num2 = items[1].value.list[0].value.number;

    try testing.expectEqual(num1, 42);
    try testing.expectEqual(num2, 43);
    try testing.expectEqual(6, items[0].size);
    try testing.expectEqual(6, items[1].size);
}

fn printItemsFormatted(item: Item, tab_level: u8) void {
    switch (item.value) {
        .number => |n| {
            std.debug.print("{}", .{n});
        },
        .string => |s| {
            std.debug.print("{s}", .{s});
        },
        .list => |l| {
            std.debug.print("[\n", .{});
            for (l) |i| {
                for (0..tab_level + 1) |_|
                    std.debug.print("\t", .{});
                printItemsFormatted(i, tab_level + 1);
                std.debug.print("\n", .{});
            }

            for (0..tab_level) |_|
                std.debug.print("\t", .{});
            std.debug.print("]", .{});
        },
        .dictionary => |d| {
            std.debug.print("{{\n", .{});

            var iter = d.iterator();
            while (iter.next()) |entry| {
                const key = entry.key_ptr.*;
                const value = entry.value_ptr.*;

                for (0..tab_level + 1) |_|
                    std.debug.print("\t", .{});

                std.debug.print("{s} : ", .{key});
                printItemsFormatted(value, tab_level + 1);
                std.debug.print("\n", .{});
            }
            for (0..tab_level) |_|
                std.debug.print("\t", .{});
            std.debug.print("}}", .{});
        },
    }

    return;
}

fn printItems(item: Item) void {
    switch (item.value) {
        .number => |n| {
            std.debug.print("i{d}e", .{n});
        },
        .string => |s| {
            std.debug.print("{d}:{s}", .{ s.len, s });
        },
        .list => |l| {
            std.debug.print("l", .{});
            for (l) |i| {
                printItems(i);
            }
            std.debug.print("e", .{});
        },
        .dictionary => |d| {
            std.debug.print("d", .{});

            var iter = d.iterator();
            while (iter.next()) |entry| {
                const key = entry.key_ptr.*;
                const value = entry.value_ptr.*;

                printItems(Item{ .value = .{ .string = key }, .size = 0 });
                printItems(value);
            }
            std.debug.print("e", .{});
        },
    }

    return;
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const cwd = std.Io.Dir;
    const dir = std.Io.Dir.cwd();

    var buffer: [1000]u8 = undefined;
    const bytes_read = try cwd.readFile(dir, io, "folder.torrent", &buffer);

    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();

    const allocator = arena.allocator();

    const items = try readBenCode(bytes_read, allocator);
    for (items) |item| {
        printItemsFormatted(item, 0);
        std.debug.print("\n", .{});
        printItems(item);
    }

    return;
}
