const std = @import("std");
const testing = std.testing;

const example_string = "i1701411834604692317316873037158841057279e";

const ParsingIntErrors = error{
    NonDigitCharacter,
    LeadingZero,
    NegativeZero,
    EmptyPlaceholder,
    IntegerTooLarge,
};

// const BenCodeErrors = ParsingIntErrors || error{};

fn parseInt(c: []const u8) ParsingIntErrors!i128 {
    // There's no number : "ie", "i", "e"
    if (c.len < 3 or (c.len == 3 and c[1] == '-')) return ParsingIntErrors.EmptyPlaceholder;

    std.debug.assert(c[0] == 'i' and c[c.len - 1] == 'e');

    const number = c[1 .. c.len - 1];
    const negative: bool = number[0] == '-';
    const digits = if (negative) number[1..] else number;

    if (digits.len == 0) return ParsingIntErrors.EmptyPlaceholder; // "i-e"
    if (digits[0] == '0') {
        if (digits.len > 1) return ParsingIntErrors.LeadingZero; // "i01e", "i-01e"
        if (negative) return ParsingIntErrors.NegativeZero; // "i-0e"
    }

    var value: i128 = 0;
    for (digits) |d| {
        if (!(d >= '0' and d <= '9')) return ParsingIntErrors.NonDigitCharacter;

        const digit = d - '0';

        value = std.math.mul(i128, value, 10) catch return ParsingIntErrors.IntegerTooLarge;
        value = (if (negative) std.math.sub(i128, value, digit) else std.math.add(i128, value, digit)) catch return ParsingIntErrors.IntegerTooLarge;
    }

    return value;
}

test "empty placeholders" {
    try testing.expectError(ParsingIntErrors.EmptyPlaceholder, parseInt("ie"));
    try testing.expectError(ParsingIntErrors.EmptyPlaceholder, parseInt("i"));
    try testing.expectError(ParsingIntErrors.EmptyPlaceholder, parseInt("e"));
    try testing.expectError(ParsingIntErrors.EmptyPlaceholder, parseInt("i-e"));
}

test "leading zero" {
    try testing.expectEqual(0, parseInt("i0e"));
    try testing.expectError(ParsingIntErrors.LeadingZero, parseInt("i01e"));
    try testing.expectError(ParsingIntErrors.LeadingZero, parseInt("i-01e"));
    try testing.expectError(ParsingIntErrors.LeadingZero, parseInt("i00e"));
}

test "i128 limit" {
    try testing.expectEqual(170141183460469231731687303715884105727, parseInt("i170141183460469231731687303715884105727e"));
    try testing.expectEqual(-170141183460469231731687303715884105728, parseInt("i-170141183460469231731687303715884105728e"));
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
    try testing.expectEqual(42, parseInt("i42e"));
    try testing.expectEqual(-42, parseInt("i-42e"));
    try testing.expectEqual(1874801, parseInt("i1874801e"));
}

pub fn main() void {
    std.debug.print("Value: {any}\n", .{parseInt(example_string)});
    return;
}
