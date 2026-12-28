# BenCode
Bencode is a binary coding format that bittorrent clinets use, implemented in Zig.

## Usage

You can parse a file that is bencoded by calling:

```Zig

    const items: []Items = try readBenCode(bytes_read, allocator);

```

The allocator is an arena allocator that must be freed later on, and the bytes read is of type `[]const u8`.  

---

You can also write a bencoded files, by calling:

```Zig

    for (items) |item| {
        const bencoded_items = try printItems(item, allocator);
        std.debug.print("\n{s}\n", .{bencoded_items});
    }

```

As you can see, `printItems` takes an arena allocator as well.  
You could call `printItems` with each individual item, but you could also coerce `items` into a list of `items` and just discard the first and last character:


```Zig

    const bencoded_items = try printItems(.{ .value = .{ .list = items }, .size = 0 }, allocator);
    const actual_bencoded_items = bencoded_items[1 .. bencoded_items.len - 1];

```
---
The structure of `Item` is as goes:

```Zig

const Item = struct {
    value: Value,
    size: u64, // the size of the string, bytes read, ex: "i42e" is size 4, "0:" is size 2, and etc.
};

const Value = union(enum) {
    number: i128,
    string: []const u8,
    list: []Item,
    dictionary: std.array_hash_map.String(Item),
};

```

If you have, say, a list of numers, you can access the first number as follows: 

```Zig

// list: Item

list.value.list[0].value.number

```
---
Most of the function that can return an error, have their errors at the start of the file, but you'll encounter these, as well as allocation errors:

```Zig

error{
    DictionaryNestedTooDeep,
    DuplicateKey,
    EmptyPlaceholder,
    IntegerTooLarge,
    KeyIsNotAString,
    KeysNotSorted,
    LeadingZero,
    LengthTooLarge,
    ListNestedTooDeep,
    MissingDelimiter,
    MissingValue,
    NegativeLength,
    NegativeZero,
    NonDigitCharacter,
    UnexpectedEOF
}

```

Well, I think the names say enough. Although the tracing could use more logging.  

Lastly, there are two more things to be considered, `BYTE_STRING_SIZE_LIMTI` is about 128kb, which is small so you should change it, and `NESTED_TYPES_DPETH_LIMIT = 15`, which means lists and dictionaries can't be nested more than 15 times.  

## Example Program

```Zig

const std = @import("std");
const bencode = @import("./bencode");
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
        const bencoded_items = try printItems(item, allocator);
        std.debug.print("\n{s}\n", .{bencoded_items});
    }

    return;
}

```

And that's it, thanks for reading,  
- Eyad