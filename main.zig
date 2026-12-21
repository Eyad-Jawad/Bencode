const std = @import("std");
const testing = std.testing;

const example_string = "i1701411834604692317316873037158841057279e";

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

// const BenCodeErrors = ParsingByteStringErrors || error{};

const ParsedNumber = struct {
    value: i128,
    size: u64, // including the delimiter, ex: "123e" is size 4, and "12:" is size 3 from _parseInt, "i42e" is size 4 from parseInt
};

const ParsedString = struct {
    string: []const u8,
    size: u64, // including everything, ex: "3:abc" is size 5
};

fn _parseInt(digits: []const u8, negative: bool, delimiter: u8) ParsingIntErrors!ParsedNumber {
    if (digits.len < 1) return ParsingIntErrors.EmptyPlaceholder; // "i-e"
    if (digits[0] == '0') {
        if (digits.len > 1 and digits[1] != delimiter) return ParsingIntErrors.LeadingZero; // "i01e", "i-01e"
        if (negative) return ParsingIntErrors.NegativeZero; // "i-0e"
    }

    var value: i128 = 0;
    for (digits, 1..) |d, i| {
        if (!(d >= '0' and d <= '9')) {
            if (d == delimiter) return ParsedNumber{ .value = value, .size = i + @intFromBool(negative) };
            return ParsingIntErrors.NonDigitCharacter;
        }

        const digit = d - '0';

        value = std.math.mul(i128, value, 10) catch return ParsingIntErrors.IntegerTooLarge;
        value = (if (negative) std.math.sub(i128, value, digit) else std.math.add(i128, value, digit)) catch return ParsingIntErrors.IntegerTooLarge;
    }

    return ParsingIntErrors.MissingDelimiter; // ex: "i42" with no 'e'
}

fn parseInt(c: []const u8) ParsingIntErrors!ParsedNumber {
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
    try testing.expectEqual(ParsedNumber{ .value = 0, .size = 3 }, parseInt("i0e"));
    try testing.expectError(ParsingIntErrors.LeadingZero, parseInt("i01e"));
    try testing.expectError(ParsingIntErrors.LeadingZero, parseInt("i-01e"));
    try testing.expectError(ParsingIntErrors.LeadingZero, parseInt("i00e"));
}

test "i128 limit" {
    try testing.expectEqual(ParsedNumber{ .value = 170141183460469231731687303715884105727, .size = 41 }, parseInt("i170141183460469231731687303715884105727e"));
    try testing.expectEqual(ParsedNumber{ .value = -170141183460469231731687303715884105728, .size = 42 }, parseInt("i-170141183460469231731687303715884105728e"));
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
    try testing.expectEqual(ParsedNumber{ .value = 42, .size = 4 }, parseInt("i42e"));
    try testing.expectEqual(ParsedNumber{ .value = -42, .size = 5 }, parseInt("i-42e"));
    try testing.expectEqual(ParsedNumber{ .value = 1874801, .size = 9 }, parseInt("i1874801e"));
}

fn parseByteString(c: []const u8) ParsingByteStringErrors!ParsedString {
    if (c.len < 2) return ParsingByteStringErrors.EmptyPlaceholder;

    if (c.len >= 3 and c[0] == '-') return ParsingByteStringErrors.NegativeLength;

    const length = _parseInt(c, false, ':') catch |err| switch (err) {
        ParsingIntErrors.EmptyPlaceholder => return ParsingByteStringErrors.EmptyPlaceholder,
        ParsingIntErrors.IntegerTooLarge => return ParsingByteStringErrors.IntegerTooLarge,
        ParsingIntErrors.NonDigitCharacter => return ParsingByteStringErrors.MissingDelimiter,
        else => return err,
    };

    if (length.value > 128 or length.value < 0) return ParsingByteStringErrors.LengthTooLarge;

    if (length.size > c.len) return ParsingByteStringErrors.UnexpectedEOF;

    const str_start: usize = length.size;
    const str_end: usize = str_start + @as(usize, @intCast(length.value));

    if (str_end > c.len) return ParsingByteStringErrors.UnexpectedEOF;

    return ParsedString{ .string = c[str_start..str_end], .size = str_end };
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
    try testing.expectError(ParsingByteStringErrors.LengthTooLarge, parseByteString("129:"));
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
        const parsed_byte_string = try parseByteString("0:");
        try testing.expect(std.mem.eql(u8, "", parsed_byte_string.string));
        try testing.expectEqual(2, parsed_byte_string.size);
    }
    {
        const parsed_byte_string = try parseByteString("1:a");
        try testing.expect(std.mem.eql(u8, "a", parsed_byte_string.string));
        try testing.expectEqual(3, parsed_byte_string.size);
    }
    {
        const parsed_byte_string = try parseByteString("7:bencode");
        try testing.expect(std.mem.eql(u8, "bencode", parsed_byte_string.string));
        try testing.expectEqual(9, parsed_byte_string.size);
    }
}

pub fn main() void {
    std.debug.print("Value: {any}\n", .{parseInt(example_string)});
    return;
}
