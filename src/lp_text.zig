//! LabelPlus TXT import and export for both project types.

const std = @import("std");
const model = @import("model.zig");

//----------------------------------------------------------------------------------------------------------------------
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const testing = std.testing;
const Lines = std.mem.SplitIterator(u8, .scalar);

//======================================================================================================================
// UTF-8 and line endings
//======================================================================================================================
/// Input must be valid UTF-8. Rust str::trim follows Unicode White_Space.
pub fn trim(s: []const u8) []const u8 {
    var iter = std.unicode.Utf8View.initUnchecked(s).iterator();
    var start: usize = 0;
    var end: usize = 0;
    while (iter.nextCodepoint()) |codepoint| {
        switch (codepoint) {
            0x09...0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000...0x200a, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000 => {
                if (end == 0) start = iter.i;
            },
            else => end = iter.i,
        }
    }
    return if (end == 0) "" else s[start..end];
}

//----------------------------------------------------------------------------------------------------------------------
pub fn normalizeCategory(allocator: Allocator, name: []const u8) ![]u8 {
    const result = try std.mem.replaceOwned(u8, allocator, trim(name), "\r\n", " ");
    for (result) |*byte| {
        switch (byte.*) {
            '\r', '\n', '\t' => byte.* = ' ',
            else => {},
        }
    }
    return result;
}

//======================================================================================================================
// Parsing
//======================================================================================================================
const LabelHeader = struct {
    x: f64,
    y: f64,
    category: u32,
};

//----------------------------------------------------------------------------------------------------------------------
fn parseUnsigned(raw: []const u8) ?u32 {
    const s = trim(raw);
    if (std.mem.findAny(u8, s, "-_") != null) return null;
    return std.fmt.parseInt(u32, s, 10) catch null;
}

//----------------------------------------------------------------------------------------------------------------------
fn parseCoordinate(raw: []const u8) ?f64 {
    const s = trim(raw);
    if (std.mem.findAny(u8, s, "_xX") != null) return null;
    const value = std.fmt.parseFloat(f64, s) catch return null;
    return if (std.math.isFinite(value)) value else null;
}

//----------------------------------------------------------------------------------------------------------------------
fn pageHeader(line: []const u8) ?[]const u8 {
    const rest = std.mem.cutPrefix(u8, line, ">>>>>>>>[") orelse return null;
    return std.mem.cutSuffix(u8, rest, "]<<<<<<<<");
}

//----------------------------------------------------------------------------------------------------------------------
fn labelHeader(line: []const u8) ?LabelHeader {
    const rest = std.mem.cutPrefix(u8, line, "----------------[") orelse return null;
    const number, const fields = std.mem.cut(u8, rest, "]----------------[") orelse return null;
    _ = parseUnsigned(number) orelse return null;
    var parts = std.mem.splitScalar(u8, std.mem.cutSuffix(u8, fields, "]") orelse return null, ',');
    const x = parseCoordinate(parts.first()) orelse return null;
    const y = parseCoordinate(parts.next() orelse return null) orelse return null;
    const group = if (parts.next()) |s| parseUnsigned(s) orelse return null else 1;
    return .{ .x = x, .y = y, .category = group -| 1 };
}

//----------------------------------------------------------------------------------------------------------------------
/// Before the first page, even a valid label header is part of the comment.
fn takeBlock(lines: *Lines, comptime comment: bool) []const u8 {
    const block = lines.rest();
    while (lines.peek()) |line| {
        const header = trim(line);
        if (pageHeader(header) != null or (!comment and labelHeader(header) != null)) break;
        _ = lines.next();
    }
    return std.mem.trimEnd(u8, block[0 .. block.len - lines.rest().len], "\n");
}

//----------------------------------------------------------------------------------------------------------------------
pub fn parse(allocator: Allocator, input: []const u8) !*model.Project {
    if (!std.unicode.utf8ValidateSlice(input)) return error.InvalidFormat;
    const stripped = std.mem.cutPrefix(u8, input, "\u{feff}") orelse input;
    const normalized = if (std.mem.findScalar(u8, stripped, '\r') != null)
        try std.mem.replaceOwned(u8, allocator, stripped, "\r\n", "\n")
    else
        null;
    defer if (normalized) |s| allocator.free(s);
    if (normalized) |s| std.mem.replaceScalar(u8, s, '\r', '\n');

    var lines = std.mem.splitScalar(u8, normalized orelse stripped, '\n');
    const major, const minor = std.mem.cutScalar(u8, lines.first(), ',') orelse return error.InvalidFormat;
    const project = try model.Project.create(allocator);
    errdefer project.release();
    project.lp_version = .{
        parseUnsigned(major) orelse return error.InvalidFormat,
        parseUnsigned(minor) orelse return error.InvalidFormat,
    };
    const separator = lines.next() orelse return error.InvalidFormat;
    if (!std.mem.eql(u8, trim(separator), "-")) return error.InvalidFormat;
    while (lines.next()) |line| {
        const category = trim(line);
        if (std.mem.eql(u8, category, "-")) break;
        if (category.len != 0) try project.addCategory(category);
    } else return error.InvalidFormat;

    project.comment = try allocator.dupe(u8, takeBlock(&lines, true));
    var current: ?*model.Page = null;
    while (lines.next()) |line| {
        const header = trim(line);
        if (pageHeader(header)) |name| {
            current = try project.addPage(name);
        } else if (labelHeader(header)) |meta| {
            const page = current orelse return error.InvalidFormat;
            _ = try page.addLabel(false, meta.x, meta.y, meta.category, takeBlock(&lines, false));
        }
    }
    return project;
}

//======================================================================================================================
// Serialization
//======================================================================================================================
/// Round the exact binary value to four places, with ties going to the even digit.
/// Rounding a shortest decimal string twice would change coordinates near a midpoint.
fn writeCoordinate(out: *Writer, value: f64) Writer.Error!void {
    const repr: std.math.FloatRepr(f64) = @bitCast(value);
    if (repr.sign == .negative) try out.writeByte('-');
    const magnitude = @abs(value);
    if (magnitude < 0x1p-15) return out.writeAll("0.0000");

    const fraction_bits = std.math.floatFractionalBits(f64);
    const exponent = repr.exponent.unbias();
    if (exponent >= fraction_bits) {
        // Large binary64 values are integers. Emit every decimal digit even beyond u64.
        const big = std.math.big.int;
        var limbs: [big.calcLimbLen(std.math.floatMax(f64))]std.math.big.Limb = undefined;
        var integer = big.Mutable.init(&limbs, 0);
        _ = integer.setFloat(magnitude, .trunc);
        return out.print("{f}.0000", .{integer.toConst()});
    }

    const shift: u7 = @intCast(fraction_bits - exponent);
    const mantissa = (@as(u128, 1) << fraction_bits) | repr.mantissa;
    const scaled = mantissa * 10000;
    const half = @as(u128, 1) << (shift - 1);
    const rounded = (scaled + half - 1 + ((scaled >> shift) & 1)) >> shift;
    const whole: u64 = @intCast(rounded / 10000);
    const fraction: u16 = @intCast(rounded % 10000);
    try out.print("{d}.{d:0>4}", .{ whole, fraction });
}

//----------------------------------------------------------------------------------------------------------------------
fn writeBlock(out: *Writer, text: []const u8) Writer.Error!void {
    var rest = std.mem.trimEnd(u8, text, "\r\n");
    if (rest.len == 0) return;
    while (std.mem.cutScalar(u8, rest, '\r')) |pair| {
        try out.writeAll(pair[0]);
        try out.writeByte('\n');
        rest = std.mem.cutPrefix(u8, pair[1], "\n") orelse pair[1];
    }
    try out.writeAll(rest);
    try out.writeByte('\n');
}

//----------------------------------------------------------------------------------------------------------------------
fn writeProject(out: *Writer, project: *const model.Project, enhanced: bool) Writer.Error!void {
    try out.print("{d},{d}\n-\n", .{ project.lp_version[0], project.lp_version[1] });
    for (project.categories.items) |name| try out.print("{s}\n", .{name});
    try out.writeAll("-\n");
    try writeBlock(out, project.comment);
    try out.writeAll("\n\n");

    const proofread = enhanced and project.proofread_mode;
    for (project.pages.items) |page| {
        try out.print(">>>>>>>>[{s}]<<<<<<<<\n", .{page.name});
        const labels = if (proofread) page.proofread_labels.items else page.labels.items;
        var number: usize = 0;
        for (labels) |label| {
            if (proofread and label.deleted) continue;
            number += 1;
            try out.print("----------------[{d}]----------------[", .{number});
            try writeCoordinate(out, label.x);
            try out.writeByte(',');
            try writeCoordinate(out, label.y);
            try out.print(",{d}]\n", .{label.category_index +| 1});
            const text = if (enhanced) label.text else label.effectiveText();
            try writeBlock(out, text);
            try out.writeByte('\n');
        }
        try out.writeByte('\n');
    }
}

//----------------------------------------------------------------------------------------------------------------------
pub fn serialize(allocator: Allocator, project: *const model.Project, enhanced: bool) ![]u8 {
    var output = Writer.Allocating.init(allocator);
    defer output.deinit();
    writeProject(&output.writer, project, enhanced) catch return error.OutOfMemory;
    return output.toOwnedSlice();
}

//======================================================================================================================
// Compatibility tests
//======================================================================================================================
test "category normalization uses Unicode whitespace and collapses only CRLF pairs" {
    const name = try normalizeCategory(testing.allocator, "\u{85} 框\r\n内\t\r外　");
    defer testing.allocator.free(name);
    try testing.expectEqualStrings("框 内  外", name);
    try testing.expectEqualStrings("", trim("\u{b} \u{a0}\u{2029}"));
    try testing.expectEqualStrings("a\u{200b}", trim("\u{1680}a\u{200b}\u{205f}"));
}

//----------------------------------------------------------------------------------------------------------------------
fn roundTrip(allocator: Allocator) !void {
    const input = "\u{feff} +1, 2\r\n -\r　 框内 \r\n\t\r-\r\n注释\r\r\n" ++
        ">>>>>>>>[ 01.jpg ]<<<<<<<< \r\nignored\r" ++
        "----------------[+5]----------------[ .25, +5e-1,0,abc]\r\n译文\r\r第二行\r\n\r" ++
        "----------------[1]----------------[1,2]\r\n>>>>>>>>[empty]<<<<<<<<";
    const expected = "1,2\n-\n框内\n-\n注释\n\n\n>>>>>>>>[ 01.jpg ]<<<<<<<<\n" ++
        "----------------[1]----------------[0.2500,0.5000,1]\n译文\n\n第二行\n\n" ++
        "----------------[2]----------------[1.0000,2.0000,1]\n\n\n>>>>>>>>[empty]<<<<<<<<\n\n";

    const project = try parse(allocator, input);
    defer project.release();
    const bytes = try serialize(allocator, project, false);
    defer allocator.free(bytes);
    try testing.expectEqualStrings(expected, bytes);
    const restored = try parse(allocator, bytes);
    defer restored.release();
    const again = try serialize(allocator, restored, true);
    defer allocator.free(again);
    try testing.expectEqualStrings(expected, again);
}

//----------------------------------------------------------------------------------------------------------------------
test "LP text round trip and allocation failures" {
    try testing.checkAllAllocationFailures(testing.allocator, roundTrip, .{});
}

//----------------------------------------------------------------------------------------------------------------------
test "malformed metadata remains text while invalid document headers fail" {
    for ([_][]const u8{ "", "\xff", "1,0", "-0,0\n-\n-", "1,1_0\n-\n-", "1,0\n-\ncat", "1,0\n=\n-" }) |s| {
        try testing.expectError(error.InvalidFormat, parse(testing.allocator, s));
    }
    const comment = "----------------[1]----------------[0,1]";
    const text = "----------------[0]----------------[0xA,1]\n" ++
        "----------------[1]----------------[0,Inf]\n" ++
        "----------------[2]----------------[1_0,1]";
    const input = "1,0\n-\n-\n" ++ comment ++ "\n>>>>>>>>[]<<<<<<<<\n" ++ comment ++ "\n" ++ text;
    const project = try parse(testing.allocator, input);
    defer project.release();
    try testing.expectEqualStrings(comment, project.comment);
    try testing.expectEqualStrings(text, project.pages.items[0].labels.items[0].text);
}

//----------------------------------------------------------------------------------------------------------------------
test "LP coordinates round binary64 to nearest even and preserve signed zero and large integers" {
    var output = Writer.Allocating.init(testing.allocator);
    defer output.deinit();
    for ([_]f64{ 0.03125, -0.09375, 0.00015, 9.99995, -0.0, 1e23 }) |value| {
        try writeCoordinate(&output.writer, value);
        try output.writer.writeByte(' ');
    }
    try testing.expectEqualStrings(
        "0.0312 -0.0938 0.0001 10.0000 -0.0000 99999999999999991611392.0000 ",
        output.writer.buffered(),
    );
    output.writer.end = 0;
    try writeCoordinate(&output.writer, std.math.floatMax(f64));
    try testing.expectEqual(314, output.writer.buffered().len);
    try testing.expect(std.mem.endsWith(u8, output.writer.buffered(), "404026184124858368.0000"));
}

//----------------------------------------------------------------------------------------------------------------------
test "legacy confirmation and enhanced mode select different LP layers" {
    const allocator = testing.allocator;
    const project = try model.Project.create(allocator);
    defer project.release();
    const page = try project.addPage("page");
    const original = try page.addLabel(false, -0.0, 1, 0, "translation");
    original.proofread_text = try allocator.dupe(u8, "confirmed\r\nline\r");
    original.proofread_confirmed = true;
    const legacy = try serialize(allocator, project, false);
    defer allocator.free(legacy);
    try testing.expect(std.mem.endsWith(u8, legacy, "confirmed\nline\n\n\n"));

    const translation = try serialize(allocator, project, true);
    defer allocator.free(translation);
    try testing.expect(std.mem.endsWith(u8, translation, "translation\n\n\n"));
    try project.enableProofreading();
    page.proofread_labels.items[0].deleted = true;
    _ = try page.addLabel(true, 1, 2, std.math.maxInt(u32), "draft");
    const enhanced = try serialize(allocator, project, true);
    defer allocator.free(enhanced);
    const expected = "1,0\n-\n-\n\n\n>>>>>>>>[page]<<<<<<<<\n" ++
        "----------------[1]----------------[1.0000,2.0000,4294967295]\ndraft\n\n\n";
    try testing.expectEqualStrings(expected, enhanced);
}
