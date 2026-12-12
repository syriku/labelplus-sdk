const std = @import("std");
const com = @import("com");
const abi = @import("abi.zig");
const model = @import("model.zig");
const common = @import("common.zig");
const label = @import("label.zig");

//----------------------------------------------------------------------------------------------------------------------
const HR = com.HRESULT;
const Slice = abi.StrSlice;
const Layer = label.Layer;

//======================================================================================================================
// Page handles and the two page vtables
//======================================================================================================================
pub fn Interface(comptime enhanced: bool) type {
    return if (enhanced) abi.ILpProofreadPage else abi.ILpPage;
}

//----------------------------------------------------------------------------------------------------------------------
pub const Page = struct {
    project: *model.Project,
    data: *model.Page,

    pub fn publish(
        comptime enhanced: bool,
        project: *model.Project,
        data: *model.Page,
        out: abi.Out(Interface(enhanced)),
    ) HR {
        const dest = out orelse return com.E_POINTER;
        const Object = com.Implement(Page, Interface(enhanced));
        const obj = Object.create(project.allocator, .{ .project = project, .data = data }) catch
            return com.E_OUTOFMEMORY;
        _ = project.retain();
        _ = data.retain();
        dest.* = obj.asInterface(Interface(enhanced)).raw;
        return com.S_OK;
    }

    pub fn deinit(self: *Page) void {
        self.data.release();
        self.project.release();
    }

    pub fn get_name(self: *Page, out: common.StringOut) HR {
        self.project.lock();
        defer self.project.unlock();
        return common.String.copy(self.project.allocator, out, self.data.name);
    }

    pub fn set_name(self: *Page, name: Slice) HR {
        const bytes = common.pageName(name) catch |err| return common.status(err);
        self.project.lock();
        defer self.project.unlock();
        model.replace(self.project.allocator, &self.data.name, bytes) catch return com.E_OUTOFMEMORY;
        return com.S_OK;
    }

    pub fn is_proofread_mode(self: *Page) bool {
        self.project.lock();
        defer self.project.unlock();
        return self.project.proofread_mode;
    }

    pub const label_count = Operations(.legacy).count;
    pub const get_label = Operations(.legacy).get;
    pub const add_label = Operations(.legacy).add;
    pub const insert_label = Operations(.legacy).insert;
    pub const remove_label = Operations(.legacy).remove;
    pub const move_label = Operations(.legacy).move;
    pub const clear_labels = Operations(.legacy).clear;

    pub const translation_label_count = Operations(.translation).count;
    pub const get_translation_label = Operations(.translation).get;
    pub const add_translation_label = Operations(.translation).add;
    pub const insert_translation_label = Operations(.translation).insert;
    pub const remove_translation_label = Operations(.translation).remove;
    pub const move_translation_label = Operations(.translation).move;
    pub const clear_translation_labels = Operations(.translation).clear;

    pub const proofread_label_count = Operations(.proofread).count;
    pub const get_proofread_label = Operations(.proofread).get;
    pub const add_proofread_label = Operations(.proofread).add;
    pub const insert_proofread_label = Operations(.proofread).insert;
    pub const remove_proofread_label = Operations(.proofread).remove;
    pub const restore_proofread_label = Operations(.proofread).restore;
    pub const move_proofread_label = Operations(.proofread).move;
    pub const clear_proofread_labels = Operations(.proofread).clear;
};

//======================================================================================================================
// The public method signatures differ by label interface and share list operations
//======================================================================================================================
fn Operations(comptime layer: Layer) type {
    return struct {
        const Out = abi.Out(layer.Interface());

        fn labels(self: *Page) *std.ArrayList(*model.Label) {
            return if (layer == .proofread) &self.data.proofread_labels else &self.data.labels;
        }

        fn count(self: *Page) u32 {
            self.project.lock();
            defer self.project.unlock();
            return @intCast(labels(self).items.len);
        }

        fn get(self: *Page, index: u32, out: Out) HR {
            if (layer != .legacy and out == null) return com.E_POINTER;
            self.project.lock();
            defer self.project.unlock();
            const items = labels(self).items;
            if (index >= items.len) return common.bounds;
            return label.Label.publish(layer, self.project, items[index], out);
        }

        fn add(self: *Page, x: f64, y: f64, category: u32, text: Slice, out: Out) HR {
            return insertAt(self, null, x, y, category, text, out);
        }

        fn insert(self: *Page, index: u32, x: f64, y: f64, category: u32, text: Slice, out: Out) HR {
            return insertAt(self, index, x, y, category, text, out);
        }

        fn insertAt(
            self: *Page,
            index: ?u32,
            x: f64,
            y: f64,
            category: u32,
            text: Slice,
            out: Out,
        ) HR {
            self.project.lock();
            defer self.project.unlock();
            if (layer.editError(self.project)) |hr| return hr;
            if (!std.math.isFinite(x) or !std.math.isFinite(y)) return com.E_INVALIDARG;
            const bytes = text.bytes() catch |err| return common.status(err);
            const list = labels(self);
            const at = index orelse list.items.len;
            if (at > list.items.len) return common.bounds;
            const allocator = self.project.allocator;
            list.ensureUnusedCapacity(allocator, 1) catch return com.E_OUTOFMEMORY;
            const item = model.Label.create(allocator, x, y, category, bytes) catch return com.E_OUTOFMEMORY;
            if (out != null) {
                const hr = label.Label.publish(layer, self.project, item, out);
                if (com.failed(hr)) {
                    item.release();
                    return hr;
                }
            }
            list.insertAssumeCapacity(at, item);
            return com.S_OK;
        }

        fn remove(self: *Page, index: u32) HR {
            self.project.lock();
            defer self.project.unlock();
            if (layer.editError(self.project)) |hr| return hr;
            const list = labels(self);
            if (index >= list.items.len) return common.bounds;
            if (layer != .proofread) {
                self.data.removeTranslation(index);
            } else if (list.items[index].origin != null) {
                list.items[index].deleted = true;
            } else {
                list.orderedRemove(index).release();
            }
            return com.S_OK;
        }

        fn restore(self: *Page, index: u32) HR {
            self.project.lock();
            defer self.project.unlock();
            if (layer.editError(self.project)) |hr| return hr;
            const items = labels(self).items;
            if (index >= items.len) return common.bounds;
            if (items[index].origin == null) return com.E_INVALIDARG;
            items[index].deleted = false;
            return com.S_OK;
        }

        fn move(self: *Page, from: u32, to: u32) HR {
            self.project.lock();
            defer self.project.unlock();
            if (layer.editError(self.project)) |hr| return hr;
            return common.move(labels(self), from, to);
        }

        fn clear(self: *Page) HR {
            self.project.lock();
            defer self.project.unlock();
            if (layer.editError(self.project)) |hr| return hr;
            self.data.clearLayer(layer == .proofread);
            return com.S_OK;
        }
    };
}
