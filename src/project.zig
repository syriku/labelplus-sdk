const std = @import("std");
const com = @import("com");
const abi = @import("abi.zig");
const common = @import("common.zig");
const files = @import("files.zig");
const model = @import("model.zig");
const page = @import("page.zig");
const page_import = @import("page_import.zig");
const lp = @import("lp_text.zig");
const json = @import("json.zig");

//----------------------------------------------------------------------------------------------------------------------
const HR = com.HRESULT;
const StringOut = common.StringOut;
const Slice = abi.StrSlice;

//======================================================================================================================
// The legacy project exposes ILpProjectBase as a second independent vtable.
// ILpProofreadProject inherits it directly.
//======================================================================================================================
pub fn Interface(comptime enhanced: bool) type {
    return if (enhanced) abi.ILpProofreadProject else abi.ILpProject;
}

//----------------------------------------------------------------------------------------------------------------------
pub fn Handle(comptime enhanced: bool) type {
    return struct {
        const Self = @This();
        const PageOut = abi.Out(page.Interface(enhanced));
        const Project = Interface(enhanced);

        data: *model.Project,

        /// Transfers the caller's initial project reference into a new COM object.
        pub fn take(data: *model.Project, out: abi.Out(Project)) HR {
            const dest = out orelse {
                data.release();
                return com.E_POINTER;
            };
            const Object = com.Implement(Self, if (enhanced) .{Project} else .{ Project, abi.ILpProjectBase });
            const obj = Object.create(data.allocator, .{ .data = data }) catch {
                data.release();
                return com.E_OUTOFMEMORY;
            };
            dest.* = obj.asInterface(Project).raw;
            return com.S_OK;
        }

        pub fn deinit(self: *Self) void {
            self.data.release();
        }

        pub fn is_proofread_mode(self: *Self) bool {
            self.data.lock();
            defer self.data.unlock();
            return self.data.proofread_mode;
        }

        pub fn enable_proofread_mode(self: *Self) HR {
            self.data.lock();
            defer self.data.unlock();
            self.data.enableProofreading() catch return com.E_OUTOFMEMORY;
            return com.S_OK;
        }

        pub fn get_name(self: *Self, out: StringOut) HR {
            self.data.lock();
            defer self.data.unlock();
            return common.String.copy(self.data.allocator, out, self.data.name);
        }

        pub fn set_name(self: *Self, name: Slice) HR {
            const bytes = name.bytes() catch |err| return common.status(err);
            self.data.lock();
            defer self.data.unlock();
            model.replace(self.data.allocator, &self.data.name, bytes) catch return com.E_OUTOFMEMORY;
            return com.S_OK;
        }

        pub fn get_comment(self: *Self, out: StringOut) HR {
            self.data.lock();
            defer self.data.unlock();
            return common.String.copy(self.data.allocator, out, self.data.comment);
        }

        pub fn set_comment(self: *Self, comment: Slice) HR {
            const bytes = comment.bytes() catch |err| return common.status(err);
            self.data.lock();
            defer self.data.unlock();
            model.replace(self.data.allocator, &self.data.comment, bytes) catch return com.E_OUTOFMEMORY;
            return com.S_OK;
        }

        pub fn category_count(self: *Self) u32 {
            self.data.lock();
            defer self.data.unlock();
            return @intCast(self.data.categories.items.len);
        }

        pub fn get_category(self: *Self, index: u32, out: StringOut) HR {
            if (enhanced and out == null) return com.E_POINTER;
            self.data.lock();
            defer self.data.unlock();
            const categories = self.data.categories.items;
            if (index >= categories.len) return common.bounds;
            return common.String.copy(self.data.allocator, out, categories[index]);
        }

        fn categoryName(self: *Self, name: Slice) ![]u8 {
            const bytes = try lp.normalizeCategory(self.data.allocator, try name.bytes());
            if (bytes.len == 0) return error.InvalidArgument;
            return bytes;
        }

        pub fn add_category(self: *Self, name: Slice, out: ?*u32) HR {
            const bytes = self.categoryName(name) catch |err| return common.status(err);
            self.data.lock();
            defer self.data.unlock();
            const categories = &self.data.categories;
            categories.append(self.data.allocator, bytes) catch {
                self.data.allocator.free(bytes);
                return com.E_OUTOFMEMORY;
            };
            if (out) |index| index.* = @intCast(categories.items.len - 1);
            return com.S_OK;
        }

        pub fn rename_category(self: *Self, index: u32, name: Slice) HR {
            const bytes = self.categoryName(name) catch |err| return common.status(err);
            self.data.lock();
            defer self.data.unlock();
            const categories = self.data.categories.items;
            if (index >= categories.len) {
                self.data.allocator.free(bytes);
                return common.bounds;
            }
            self.data.allocator.free(categories[index]);
            categories[index] = bytes;
            return com.S_OK;
        }

        pub fn remove_category(self: *Self, index: u32) HR {
            self.data.lock();
            defer self.data.unlock();
            if (index >= self.data.categories.items.len) return common.bounds;
            self.data.allocator.free(self.data.categories.orderedRemove(index));
            self.data.remapCategories(index);
            return com.S_OK;
        }

        pub fn clear_categories(self: *Self) HR {
            self.data.lock();
            defer self.data.unlock();
            self.data.clearCategories();
            self.data.remapCategories(null);
            return com.S_OK;
        }

        pub fn page_count(self: *Self) u32 {
            self.data.lock();
            defer self.data.unlock();
            return @intCast(self.data.pages.items.len);
        }

        pub fn get_page(self: *Self, index: u32, out: PageOut) HR {
            if (enhanced and out == null) return com.E_POINTER;
            self.data.lock();
            defer self.data.unlock();
            const pages = self.data.pages.items;
            if (index >= pages.len) return common.bounds;
            return page.Page.publish(enhanced, self.data, pages[index], out);
        }

        pub fn find_page_by_name(self: *Self, name: Slice, out: PageOut) HR {
            if (enhanced and out == null) return com.E_POINTER;
            const bytes = name.bytes() catch |err| return common.status(err);
            self.data.lock();
            defer self.data.unlock();
            const item = self.findPage(bytes) orelse return common.not_found;
            return page.Page.publish(enhanced, self.data, item, out);
        }

        fn findPage(self: *Self, bytes: []const u8) ?*model.Page {
            var fallback: ?*model.Page = null;
            for (self.data.pages.items) |item| {
                if (std.mem.eql(u8, item.name, bytes)) return item;
                if (fallback == null and std.ascii.eqlIgnoreCase(item.name, bytes)) fallback = item;
            }
            return fallback;
        }

        pub fn add_page(self: *Self, name: Slice, out: PageOut) HR {
            return self.insertPage(null, name, out);
        }

        pub fn insert_page(self: *Self, index: u32, name: Slice, out: PageOut) HR {
            return self.insertPage(index, name, out);
        }

        fn insertPage(self: *Self, index: ?u32, name: Slice, out: PageOut) HR {
            const bytes = common.pageName(name) catch |err| return common.status(err);
            self.data.lock();
            defer self.data.unlock();
            const at = index orelse self.data.pages.items.len;
            if (at > self.data.pages.items.len) return common.bounds;
            const item = model.Page.create(self.data.allocator, bytes) catch return com.E_OUTOFMEMORY;
            defer item.release();
            item.proofread_initialized = self.data.proofread_mode;
            return self.insertPrepared(at, item, out);
        }

        pub fn import_page(
            self: *Self,
            source_page: ?*abi.ILpProofreadPage.Raw,
            index: u32,
            mode: abi.PageImportMode,
            category_map: ?[*]const u32,
            category_map_len: usize,
            out: PageOut,
        ) HR {
            if (out) |dest| dest.* = null;
            const source = abi.ILpProofreadPage.fromRawTyped(source_page orelse return com.E_POINTER);
            const mapping: []const u32 = if (category_map_len == 0)
                &.{}
            else
                (category_map orelse return com.E_POINTER)[0..category_map_len];
            switch (mode) {
                .strict, .translation_only, .flatten_proofread => {},
                _ => return com.E_INVALIDARG,
            }

            // No source calls (including Release) while the target is locked. Its mode can change only once.
            while (true) {
                const proofread = blk: {
                    self.data.lock();
                    defer self.data.unlock();
                    if (index > self.data.pages.items.len) return common.bounds;
                    break :blk self.data.proofread_mode;
                };
                var item: *model.Page = undefined;
                const hr = page_import.snapshot(self.data.allocator, source, proofread, mode, &item);
                if (com.failed(hr)) return hr;
                defer item.release();
                item.applyCategoryMap(mapping);

                self.data.lock();
                defer self.data.unlock();
                if (proofread != self.data.proofread_mode) continue;
                if (index > self.data.pages.items.len) return common.bounds;
                if (self.findPage(item.name) != null) return common.already_exists;
                return self.insertPrepared(index, item, out);
            }
        }

        fn insertPrepared(self: *Self, at: usize, item: *model.Page, out: PageOut) HR {
            const pages = &self.data.pages;
            pages.ensureUnusedCapacity(self.data.allocator, 1) catch return com.E_OUTOFMEMORY;
            if (out != null) {
                const hr = page.Page.publish(enhanced, self.data, item, out);
                if (com.failed(hr)) return hr;
            }
            pages.insertAssumeCapacity(at, item.retain());
            return com.S_OK;
        }

        pub fn rename_page(self: *Self, index: u32, name: Slice) HR {
            const bytes = common.pageName(name) catch |err| return common.status(err);
            self.data.lock();
            defer self.data.unlock();
            const pages = self.data.pages.items;
            if (index >= pages.len) return common.bounds;
            model.replace(self.data.allocator, &pages[index].name, bytes) catch return com.E_OUTOFMEMORY;
            return com.S_OK;
        }

        pub fn remove_page(self: *Self, index: u32) HR {
            self.data.lock();
            defer self.data.unlock();
            if (index >= self.data.pages.items.len) return common.bounds;
            self.data.pages.orderedRemove(index).release();
            return com.S_OK;
        }

        pub fn move_page(self: *Self, from: u32, to: u32) HR {
            self.data.lock();
            defer self.data.unlock();
            return common.move(&self.data.pages, from, to);
        }

        pub fn clear_pages(self: *Self) HR {
            self.data.lock();
            defer self.data.unlock();
            model.clearNodes(&self.data.pages);
            return com.S_OK;
        }

        fn snapshot(self: *Self, comptime format: type) ![]u8 {
            self.data.lock();
            defer self.data.unlock();
            return format.serialize(self.data.allocator, self.data, enhanced);
        }

        fn toString(self: *Self, comptime format: type, out: StringOut) HR {
            const bytes = self.snapshot(format) catch |err| return common.status(err);
            return common.String.take(self.data.allocator, out, bytes);
        }

        fn toFile(self: *Self, comptime format: type, path: Slice) HR {
            const filename = path.path() catch |err| return common.status(err);
            const bytes = self.snapshot(format) catch |err| return common.status(err);
            defer self.data.allocator.free(bytes);
            files.write(self.data.allocator, filename, bytes) catch return common.io_error;
            return com.S_OK;
        }

        pub fn export_lp_text(self: *Self, out: StringOut) HR {
            return self.toString(lp, out);
        }

        pub fn export_lp_file(self: *Self, path: Slice) HR {
            return self.toFile(lp, path);
        }

        pub fn export_json(self: *Self, out: StringOut) HR {
            return self.toString(json, out);
        }

        pub fn save_json_file(self: *Self, path: Slice) HR {
            return self.toFile(json, path);
        }
    };
}
