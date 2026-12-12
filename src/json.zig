const std = @import("std");
const model = @import("model.zig");

//----------------------------------------------------------------------------------------------------------------------
const Allocator = std.mem.Allocator;
const json = std.json;
const ParseError = json.ParseError(json.Scanner);
const testing = std.testing;
const Text = Scalar([]const u8);
const Coordinate = Scalar(f64);
const Index = Scalar(u32);
const Version = [2]Index;

//======================================================================================================================
// Scalar codecs
//======================================================================================================================
// The default Zig decoder accepts strings as numbers and byte arrays as strings.
// The project formats require the original JSON token types.
fn Scalar(comptime T: type) type {
    return struct {
        value: T,

        pub fn jsonParse(
            allocator: Allocator,
            source: *json.Scanner,
            options: json.ParseOptions,
        ) ParseError!@This() {
            if (T == []const u8) {
                if (try source.peekNextTokenType() != .string) return error.UnexpectedToken;
                return .{ .value = try json.innerParse(T, allocator, source, options) };
            }

            const token = try source.next();
            if (token != .number) return error.UnexpectedToken;
            if (T == f64) return .{ .value = try readCoordinate(token.number) };
            return .{ .value = try std.fmt.parseUnsigned(T, token.number, 10) };
        }

        pub fn jsonStringify(self: @This(), writer: *json.Stringify) json.Stringify.Error!void {
            if (T == f64) return writeCoordinate(writer, self.value);
            try writer.write(self.value);
        }
    };
}

//----------------------------------------------------------------------------------------------------------------------
// Convert each exact power once, avoiding accumulated rounding from repeated f64 multiplication.
const powers_of_ten = blk: {
    var table: [309]f64 = undefined;
    var power: comptime_int = 1;
    for (&table) |*entry| {
        entry.* = @floatFromInt(power);
        power *= 10;
    }
    break :blk table;
};

//----------------------------------------------------------------------------------------------------------------------
fn appendDigits(value: *u64, digits: []const u8) usize {
    for (digits, 0..) |ch, i| {
        const digit: u64 = ch - '0';
        if (value.* > (std.math.maxInt(u64) - digit) / 10) return i;
        value.* = value.* * 10 + digit;
    }
    return digits.len;
}

//----------------------------------------------------------------------------------------------------------------------
// The Rust SDK uses serde_json's default two-step conversion. Rounding the significand before
// scaling can change the last bit and consequently the four decimal places exported to LP text.
fn readCoordinate(token: []const u8) error{InvalidNumber}!f64 {
    const negative = token[0] == '-';
    const end = std.mem.findAny(u8, token, "eE") orelse token.len;
    const mantissa = token[@intFromBool(negative)..end];
    const point = std.mem.findScalar(u8, mantissa, '.') orelse mantissa.len;
    const whole = mantissa[0..point];
    const fraction = if (point < mantissa.len) mantissa[point + 1 ..] else "";

    var digits: u64 = 0;
    const skipped = whole.len - appendDigits(&digits, whole);
    const kept = appendDigits(&digits, fraction);
    var exponent: i64 = @as(i64, @intCast(skipped)) - @as(i64, @intCast(kept));
    if (end < token.len) {
        const suffix = token[end + 1 ..];
        // The scanner has already validated the grammar. Only overflow is possible here.
        exponent += std.fmt.parseInt(i32, suffix, 10) catch
            if (suffix[0] == '-') std.math.minInt(i32) else std.math.maxInt(i32);
    }

    var value: f64 = @floatFromInt(digits);
    if (negative) value = -value;
    if (digits == 0) return value;
    if (exponent > 308) return error.InvalidNumber;
    while (exponent < -308 and value != 0) : (exponent += 308) value /= 1e308;
    if (value == 0) return value;
    const scale = powers_of_ten[@intCast(@abs(exponent))];
    if (exponent < 0) return value / scale;
    value *= scale;
    if (!std.math.isFinite(value)) return error.InvalidNumber;
    return value;
}

//----------------------------------------------------------------------------------------------------------------------
// Match serde_json's decimal range, including the .0 on integral coordinates.
fn writeCoordinate(writer: *json.Stringify, value: f64) json.Stringify.Error!void {
    if (!std.math.isFinite(value)) return writer.write(null);
    const magnitude = @abs(value);
    if (magnitude != 0 and magnitude < 1e-5) return writer.print("{e}", .{value});
    if (magnitude >= 1e16) {
        var buffer: [std.fmt.float.min_buffer_size]u8 = undefined;
        const number = std.fmt.float.render(&buffer, value, .{}) catch unreachable;
        const significand, const exponent = std.mem.cutScalar(u8, number, 'e').?;
        return writer.print("{s}e+{s}", .{ significand, exponent });
    }
    if (@trunc(value) == value) return writer.print("{d}.0", .{value});
    try writer.print("{d}", .{value});
}

//======================================================================================================================
// Project file schemas
//======================================================================================================================
// Serde's regular structs accept both objects and sequences in declaration order.
// Decode objects through std.json with the same fields and no custom parser on the outer type.
fn Record(comptime T: type) type {
    return struct {
        pub fn read(allocator: Allocator, source: *json.Scanner, options: json.ParseOptions) ParseError!T {
            const info = @typeInfo(T).@"struct";
            var result: T = undefined;
            if (try source.peekNextTokenType() != .array_begin) {
                const Fields = @Struct(.auto, null, info.field_names, info.field_types, info.field_attrs);
                const fields = try json.innerParse(Fields, allocator, source, options);
                inline for (info.field_names) |key| @field(result, key) = @field(fields, key);
                return result;
            }

            _ = try source.next();
            inline for (info.field_names, info.field_types, info.field_attrs, 0..) |name, Field, attrs, i| {
                if (try source.peekNextTokenType() == .array_end) {
                    @field(result, name) = attrs.defaultValue(Field) orelse return error.MissingField;
                } else {
                    // The v2 reader first deserializes a one-field version record.
                    if (T == V2 and i != 0) return error.LengthMismatch;
                    @field(result, name) = try json.innerParse(Field, allocator, source, options);
                }
            }
            if (try source.next() != .array_end) return error.LengthMismatch;
            return result;
        }
    };
}

//----------------------------------------------------------------------------------------------------------------------
const default_version: Version = .{ .{ .value = 1 }, .{ .value = 0 } };

//----------------------------------------------------------------------------------------------------------------------
const V1 = struct {
    schema_version: Index = version,
    lp_version: Version = default_version,
    categories: []Text = &.{},
    comment: Text = .{ .value = "" },
    pages: []Page = &.{},

    const version: Index = .{ .value = 1 };

    pub const jsonParse = Record(@This()).read;

    const Page = struct {
        name: Text,
        labels: []Label = &.{},

        pub const jsonParse = Record(@This()).read;
    };

    const Label = struct {
        x: Coordinate,
        y: Coordinate,
        category_index: Index,
        translation: Text = .{ .value = "" },
        proofread_text: Text = .{ .value = "" },
        proofread_confirmed: bool = false,

        pub const jsonParse = Record(@This()).read;
    };
};

//----------------------------------------------------------------------------------------------------------------------
const V2 = struct {
    schema_version: Index,
    name: Text = .{ .value = "" },
    lp_version: Version = default_version,
    categories: []Text = &.{},
    comment: Text = .{ .value = "" },
    proofread_mode: bool = false,
    pages: []Page = &.{},

    const version: Index = .{ .value = 2 };

    pub const jsonParse = Record(@This()).read;

    const Page = struct {
        name: Text,
        proofread_initialized: bool = false,
        translation_labels: []Translation = &.{},
        proofread_labels: []Proofread = &.{},

        pub const jsonParse = Record(@This()).read;
    };

    const Translation = struct {
        x: Coordinate,
        y: Coordinate,
        category_index: Index,
        text: Text,

        pub const jsonParse = Record(@This()).read;
    };

    // The original flattened proofread record is map-only.
    const Proofread = struct {
        x: Coordinate,
        y: Coordinate,
        category_index: Index,
        text: Text,
        proofread_confirmed: bool = false,
        deleted: bool = false,
        origin_translation_index: ?Scalar(usize) = null,
    };
};

//======================================================================================================================
// Import
//======================================================================================================================
pub fn parse(allocator: Allocator, input: []const u8, enhanced: bool) !*model.Project {
    const bytes = std.mem.cutPrefix(u8, input, "\u{feff}") orelse input;
    return if (enhanced) readProject(V2, allocator, bytes) else readProject(V1, allocator, bytes);
}

//----------------------------------------------------------------------------------------------------------------------
fn readProject(comptime File: type, allocator: Allocator, input: []const u8) !*model.Project {
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const doc = json.parseFromSliceLeaky(File, arena.allocator(), input, .{
        .ignore_unknown_fields = true,
    }) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return error.InvalidFormat,
    };
    if (doc.schema_version.value != File.version.value) return error.InvalidFormat;

    const project = try model.Project.create(allocator);
    errdefer project.release();
    project.lp_version = .{ doc.lp_version[0].value, doc.lp_version[1].value };
    for (doc.categories) |category| try project.addCategory(category.value);
    project.comment = try allocator.dupe(u8, doc.comment.value);
    if (File == V2) {
        project.name = try allocator.dupe(u8, doc.name.value);
        project.proofread_mode = doc.proofread_mode;
    }

    for (doc.pages) |entry| {
        const page = try project.addPage(entry.name.value);
        if (File == V2) {
            try readLayers(allocator, page, entry);
            if (doc.proofread_mode and page.proofread_labels.items.len == 0) try page.initialize();
        } else {
            for (entry.labels) |item| {
                const label = try page.addLabel(
                    false,
                    item.x.value,
                    item.y.value,
                    item.category_index.value,
                    item.translation.value,
                );
                label.proofread_text = try allocator.dupe(u8, item.proofread_text.value);
                label.proofread_confirmed = item.proofread_confirmed;
            }
        }
    }
    return project;
}

//----------------------------------------------------------------------------------------------------------------------
fn readLayers(allocator: Allocator, page: *model.Page, entry: V2.Page) !void {
    page.proofread_initialized = entry.proofread_initialized;
    for (entry.translation_labels) |item| {
        _ = try page.addLabel(false, item.x.value, item.y.value, item.category_index.value, item.text.value);
    }

    if (entry.proofread_labels.len == 0) return;
    const used = try allocator.alloc(bool, entry.translation_labels.len);
    defer allocator.free(used);
    @memset(used, false);
    for (entry.proofread_labels) |item| {
        const label = try page.addLabel(true, item.x.value, item.y.value, item.category_index.value, item.text.value);
        label.proofread_confirmed = item.proofread_confirmed;
        label.deleted = item.deleted;
        if (item.origin_translation_index) |origin| {
            const index = origin.value;
            if (index >= used.len or used[index]) return error.InvalidFormat;
            used[index] = true;
            label.origin = page.labels.items[index].retain();
        } else if (item.deleted) {
            return error.InvalidFormat;
        }
    }
}

//======================================================================================================================
// Export
//======================================================================================================================
pub fn serialize(allocator: Allocator, project: *const model.Project, enhanced: bool) ![]u8 {
    return if (enhanced) writeProject(V2, allocator, project) else writeProject(V1, allocator, project);
}

//----------------------------------------------------------------------------------------------------------------------
fn writeProject(comptime File: type, allocator: Allocator, project: *const model.Project) ![]u8 {
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const temp = arena.allocator();
    var doc: File = .{
        .schema_version = File.version,
        .lp_version = .{ .{ .value = project.lp_version[0] }, .{ .value = project.lp_version[1] } },
        .categories = try temp.alloc(Text, project.categories.items.len),
        .comment = .{ .value = project.comment },
        .pages = try temp.alloc(File.Page, project.pages.items.len),
    };
    if (File == V2) {
        doc.name = .{ .value = project.name };
        doc.proofread_mode = project.proofread_mode;
    }
    for (doc.categories, project.categories.items) |*out, category| out.* = .{ .value = category };
    for (doc.pages, project.pages.items) |*out, page| {
        out.* = .{ .name = .{ .value = page.name } };
        if (File == V2) {
            try writeLayers(temp, allocator, out, page);
        } else {
            out.labels = try temp.alloc(V1.Label, page.labels.items.len);
            for (out.labels, page.labels.items) |*item, label| {
                item.* = .{
                    .x = .{ .value = label.x },
                    .y = .{ .value = label.y },
                    .category_index = .{ .value = label.category_index },
                    .translation = .{ .value = label.text },
                    .proofread_text = .{ .value = label.proofread_text },
                    .proofread_confirmed = label.proofread_confirmed,
                };
            }
        }
    }
    return json.Stringify.valueAlloc(allocator, doc, .{ .whitespace = .indent_2 });
}

//----------------------------------------------------------------------------------------------------------------------
fn writeLayers(temp: Allocator, allocator: Allocator, out: *V2.Page, page: *const model.Page) !void {
    // Origins follow translation objects when either list is reordered.
    var indices: std.AutoHashMapUnmanaged(*model.Label, usize) = .empty;
    defer indices.deinit(allocator);
    out.proofread_initialized = page.proofread_initialized;
    out.translation_labels = try temp.alloc(V2.Translation, page.labels.items.len);
    out.proofread_labels = try temp.alloc(V2.Proofread, page.proofread_labels.items.len);
    for (out.translation_labels, page.labels.items, 0..) |*item, label, i| {
        if (out.proofread_labels.len != 0) try indices.put(allocator, label, i);
        item.* = .{
            .x = .{ .value = label.x },
            .y = .{ .value = label.y },
            .category_index = .{ .value = label.category_index },
            .text = .{ .value = label.text },
        };
    }
    for (out.proofread_labels, page.proofread_labels.items) |*item, label| {
        item.* = .{
            .x = .{ .value = label.x },
            .y = .{ .value = label.y },
            .category_index = .{ .value = label.category_index },
            .text = .{ .value = label.text },
            .proofread_confirmed = label.proofread_confirmed,
            .deleted = label.deleted,
        };
        if (label.origin) |origin| {
            item.origin_translation_index = .{ .value = indices.get(origin) orelse return error.InvalidFormat };
        }
    }
}

//======================================================================================================================
// Compatibility and ownership tests
//======================================================================================================================
test "JSON coordinates retain serde_json rounding, subnormals and signed zero" {
    const input =
        \\{"pages":[{"name":"p","labels":[
        \\ {"x":1.6722350932330041,"y":0.000049999999999999996,"category_index":0},
        \\ {"x":5e-324,"y":-1E-21474836490,"category_index":0},
        \\ {"x":1234567890123456789012345e-24,"y":0e+4294967296,"category_index":0}
        \\]}]}
    ;
    const project = try parse(testing.allocator, input, false);
    defer project.release();
    const labels = project.pages.items[0].labels.items;
    try testing.expectEqual(@as(f64, 1.672235093233004), labels[0].x);
    try testing.expectEqual(@as(f64, 0.00005), labels[0].y);
    try testing.expectEqual(@as(f64, 5e-324), labels[1].x);
    try testing.expectEqual(@as(u64, 1) << 63, @as(u64, @bitCast(labels[1].y)));
    try testing.expectEqual(@as(f64, 12345678901234567890.0) / 1e19, labels[2].x);
    try testing.expectEqual(0, labels[2].y);
    try testing.expectError(error.InvalidNumber, readCoordinate("1e+99999999999999"));
    try testing.expectError(error.InvalidNumber, readCoordinate("2e308"));
}

//----------------------------------------------------------------------------------------------------------------------
test "positional records obey required fields, defaults and schema-specific restrictions" {
    const empty = try parse(testing.allocator, "[]", false);
    defer empty.release();
    try testing.expectEqual([2]u32{ 1, 0 }, empty.lp_version);
    const input =
        \\[1,[7,8],["A"],"note",[["name",[[0,1,2],[1,2,3,"text","edited",true]]],["blank"]]]
    ;
    const project = try parse(testing.allocator, input, false);
    defer project.release();
    try testing.expectEqual([2]u32{ 7, 8 }, project.lp_version);
    try testing.expectEqualStrings("note", project.comment);
    const labels = project.pages.items[0].labels.items;
    try testing.expectEqualStrings("", labels[0].text);
    try testing.expectEqualStrings("edited", labels[1].effectiveText());
    try testing.expectEqual(0, project.pages.items[1].labels.items.len);

    const version = try parse(testing.allocator, "[2]", true);
    defer version.release();
    try testing.expectEqualStrings("", version.name);
    const enhanced = try parse(testing.allocator,
        \\{"schema_version":2,"pages":[["a",false,[[1,2,0,"source"]]]]}
    , true);
    defer enhanced.release();
    try testing.expectEqualStrings("source", enhanced.pages.items[0].labels.items[0].text);
    try testing.expectError(error.InvalidFormat, parse(testing.allocator, "[2,[1,0]]", true));
    try testing.expectError(error.InvalidFormat, parse(testing.allocator,
        \\{"schema_version":2,"pages":[["a",true,[],[[1,2,0,"added"]]]]}
    , true));

    for ([_][]const u8{
        "[\"1\"]",
        "[1,[1,0],[],\"\",[],false]",
        "{\"pages\":[[]]}",
        "{\"pages\":[[\"p\",[[1,2]]]]}",
        "{\"pages\":[[\"p\",[[1,\"2\",3]]]]}",
    }) |invalid| {
        try testing.expectError(error.InvalidFormat, parse(testing.allocator, invalid, false));
    }
}

//----------------------------------------------------------------------------------------------------------------------
test "v1 defaults, UTF-8, unknown fields, and coordinate spelling" {
    const input =
        \\{"lp_version":[3,4],"categories":[" A ","框内"],"comment":"x\u0000y","name":"ignored","unknown":{"foo":1},
        \\ "pages":[{"name":"a.png","labels":[
        \\   {"x":1,"y":-0.0,"category_index":0},
        \\   {"x":1e-6,"y":1e16,"category_index":1,"translation":"abc","proofread_text":"校对",
        \\    "proofread_confirmed":true}
        \\ ]}]}
    ;
    const project = try parse(testing.allocator, "\u{feff}" ++ input, false);
    defer project.release();
    try testing.expectEqualStrings(" A ", project.categories.items[0]);
    try testing.expectEqualStrings("", project.name);
    try testing.expectEqualStrings("x\x00y", project.comment);
    try testing.expectEqual([2]u32{ 3, 4 }, project.lp_version);
    const labels = project.pages.items[0].labels.items;
    try testing.expectEqualStrings("", labels[0].text);
    try testing.expectEqualStrings("校对", labels[1].proofread_text);
    try testing.expect(labels[1].proofread_confirmed);
    const bytes = try serialize(testing.allocator, project, false);
    defer testing.allocator.free(bytes);
    try testing.expect(std.mem.startsWith(u8, bytes, "{\n  \"schema_version\": 1,"));
    try testing.expect(std.mem.find(u8, bytes, "\n  \"name\":") == null);
    try testing.expect(std.mem.find(u8, bytes, "\"x\": 1.0") != null);
    try testing.expect(std.mem.find(u8, bytes, "\"y\": -0.0") != null);
    try testing.expect(std.mem.find(u8, bytes, "\"x\": 1e-6") != null);
    try testing.expect(std.mem.find(u8, bytes, "\"y\": 1e+16") != null);
    const restored = try parse(testing.allocator, bytes, false);
    defer restored.release();
    try testing.expectEqualStrings("abc", restored.pages.items[0].labels.items[1].text);
}

//----------------------------------------------------------------------------------------------------------------------
test "v2 restores origins by identity after a move and retains deleted labels" {
    const input =
        \\{"schema_version":2,"pages":[{"name":"x","proofread_initialized":true,
        \\ "translation_labels":[
        \\   {"x":0,"y":0,"category_index":0,"text":"A"},
        \\   {"x":0,"y":1,"category_index":0,"text":"B"}
        \\ ],"proofread_labels":[
        \\   {"x":1,"y":1,"category_index":0,"text":"edited","origin_translation_index":1,"deleted":true},
        \\   {"x":1,"y":2,"category_index":0,"text":"added"}
        \\ ]}]}
    ;
    const project = try parse(testing.allocator, "\u{feff}" ++ input, true);
    defer project.release();
    const labels = project.pages.items[0].labels.items;
    std.mem.swap(*model.Label, &labels[0], &labels[1]);
    const bytes = try serialize(testing.allocator, project, true);
    defer testing.allocator.free(bytes);
    try testing.expect(std.mem.find(u8, bytes, "\"origin_translation_index\": 0") != null);
    try testing.expect(std.mem.find(u8, bytes, "\"origin_translation_index\": null") != null);
    const restored = try parse(testing.allocator, bytes, true);
    defer restored.release();
    const page = restored.pages.items[0];
    const proofs = page.proofread_labels.items;
    try testing.expect(page.proofread_initialized and !restored.proofread_mode);
    try testing.expect(proofs[0].deleted and proofs[0].origin == page.labels.items[0]);
    try testing.expectEqualStrings("B", proofs[0].origin.?.text);
    try testing.expect(proofs[1].origin == null);
}

//----------------------------------------------------------------------------------------------------------------------
test "v2 preserves an explicitly initialized empty proofread layer" {
    const input =
        \\{"schema_version":2,"proofread_mode":true,"pages":[{"name":"p","proofread_initialized":true,
        \\ "translation_labels":[{"x":0,"y":0,"category_index":0,"text":"source"}]}]}
    ;
    const project = try parse(testing.allocator, input, true);
    defer project.release();
    const page = project.pages.items[0];
    try testing.expect(page.proofread_initialized);
    try testing.expectEqual(1, page.labels.items.len);
    try testing.expectEqual(0, page.proofread_labels.items.len);
}

//----------------------------------------------------------------------------------------------------------------------
test "reject malformed fields, unsupported schemas and invalid origins" {
    const item =
        \\{"x":0,"y":1,"category_index":0,"text":"a","origin_translation_index":0}
    ;
    const prefix =
        \\{"schema_version":2,"pages":[{"name":"a","translation_labels":[
    ++ item ++ "],\"proofread_labels\":[";
    for ([_][]const u8{
        "{}",
        "{\"schema_version\":1}",
        "{\"schema_version\":\"2\"}",
        "{\"schema_version\":2,\"name\":null}",
        "{\"schema_version\":2,\"name\":[65]}",
        "{\"schema_version\":2,\"schema_version\":2}",
        prefix ++ item ++ "," ++ item ++ "]}]}",
        prefix ++ "{\"x\":0,\"y\":1,\"category_index\":0,\"text\":\"\",\"deleted\":true}]}]}",
        prefix ++ "{\"x\":0,\"y\":1,\"category_index\":0,\"text\":\"\",\"origin_translation_index\":1}]}]}",
    }) |input| {
        try testing.expectError(error.InvalidFormat, parse(testing.allocator, input, true));
    }
    for ([_][]const u8{
        "{\"schema_version\":2}",
        "{\"schema_version\":1.0}",
        "{\"lp_version\":[-1,0]}",
        "{\"lp_version\":[0,4294967296]}",
        "{\"comment\":[65]}",
        "{\"pages\":[{}]}",
        "{\"pages\":[{\"name\":\"a\",\"labels\":[{\"x\":\"0\",\"y\":0,\"category_index\":0}]}]}",
        "{\"pages\":[{\"name\":\"a\",\"labels\":[{\"x\":1e500,\"y\":0,\"category_index\":0}]}]}",
    }) |input| {
        try testing.expectError(error.InvalidFormat, parse(testing.allocator, input, false));
    }
}

//----------------------------------------------------------------------------------------------------------------------
fn roundTrip(allocator: Allocator) !void {
    const input =
        \\{"schema_version":2,"name":"项目\u0000A","proofread_mode":true,"comment":"note","categories":["x"],
        \\ "pages":[{"name":"a","translation_labels":[{"x":0,"y":0,"category_index":0,"text":"A"}]}]}
    ;
    const project = try parse(allocator, input, true);
    defer project.release();
    const bytes = try serialize(allocator, project, true);
    defer allocator.free(bytes);
    const restored = try parse(allocator, bytes, true);
    defer restored.release();
    try testing.expectEqualStrings("项目\x00A", restored.name);
    const page = restored.pages.items[0];
    try testing.expect(page.proofread_initialized);
    try testing.expect(page.proofread_labels.items[0].origin == page.labels.items[0]);
}

//----------------------------------------------------------------------------------------------------------------------
test "v2 initializes missing proofread labels and cleans up after allocation failures" {
    try testing.checkAllAllocationFailures(testing.allocator, roundTrip, .{});
}
