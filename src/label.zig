const std = @import("std");
const com = @import("com");
const abi = @import("abi.zig");
const model = @import("model.zig");
const common = @import("common.zig");

//----------------------------------------------------------------------------------------------------------------------
const HR = com.HRESULT;
const StringOut = common.StringOut;
const Slice = abi.StrSlice;

//======================================================================================================================
// Mutation checks run inside the same project lock as the edit
//======================================================================================================================
pub const Layer = enum {
    legacy,
    translation,
    proofread,

    pub fn Interface(comptime layer: Layer) type {
        return switch (layer) {
            .legacy => abi.ILpLabel,
            .translation => abi.ILpTranslationLabel,
            .proofread => abi.ILpProofreadLabel,
        };
    }

    pub fn editError(self: Layer, project: *const model.Project) ?HR {
        if (self == .translation and project.proofread_mode) return common.mode_active;
        if (self == .proofread and !project.proofread_mode) return common.mode_inactive;
        return null;
    }
};

//======================================================================================================================
// A handle keeps its project and the selected node alive independently
//======================================================================================================================
pub const Label = struct {
    project: *model.Project,
    data: *model.Label,
    layer: Layer,

    pub fn publish(
        comptime layer: Layer,
        project: *model.Project,
        data: *model.Label,
        out: abi.Out(layer.Interface()),
    ) HR {
        const dest = out orelse return com.E_POINTER;
        const Object = com.Implement(Label, layer.Interface());
        const obj = Object.create(project.allocator, .{
            .project = project,
            .data = data,
            .layer = layer,
        }) catch return com.E_OUTOFMEMORY;
        _ = project.retain();
        _ = data.retain();
        dest.* = obj.asInterface(layer.Interface()).raw;
        return com.S_OK;
    }

    pub fn deinit(self: *Label) void {
        self.data.release();
        self.project.release();
    }

    pub fn get_x(self: *Label) f64 {
        self.project.lock();
        defer self.project.unlock();
        return self.data.x;
    }

    pub fn get_y(self: *Label) f64 {
        self.project.lock();
        defer self.project.unlock();
        return self.data.y;
    }

    pub fn set_position(self: *Label, x: f64, y: f64) HR {
        self.project.lock();
        defer self.project.unlock();
        if (self.layer.editError(self.project)) |hr| return hr;
        if (!std.math.isFinite(x) or !std.math.isFinite(y)) return com.E_INVALIDARG;
        self.data.x = x;
        self.data.y = y;
        return com.S_OK;
    }

    pub fn get_category_index(self: *Label) u32 {
        self.project.lock();
        defer self.project.unlock();
        return self.data.category_index;
    }

    pub fn set_category_index(self: *Label, index: u32) HR {
        self.project.lock();
        defer self.project.unlock();
        if (self.layer.editError(self.project)) |hr| return hr;
        self.data.category_index = index;
        return com.S_OK;
    }

    pub const get_translation = get_text;
    pub const set_translation = set_text;

    pub fn get_text(self: *Label, out: StringOut) HR {
        self.project.lock();
        defer self.project.unlock();
        return common.String.copy(self.project.allocator, out, self.data.text);
    }

    pub fn set_text(self: *Label, text: Slice) HR {
        self.project.lock();
        defer self.project.unlock();
        if (self.layer.editError(self.project)) |hr| return hr;
        const bytes = text.bytes() catch |err| return common.status(err);
        model.replace(self.project.allocator, &self.data.text, bytes) catch return com.E_OUTOFMEMORY;
        return com.S_OK;
    }

    pub fn get_proofread_text(self: *Label, out: StringOut) HR {
        self.project.lock();
        defer self.project.unlock();
        return common.String.copy(self.project.allocator, out, self.data.proofread_text);
    }

    pub fn set_proofread_text(self: *Label, text: Slice) HR {
        const bytes = text.bytes() catch |err| return common.status(err);
        self.project.lock();
        defer self.project.unlock();
        model.replace(self.project.allocator, &self.data.proofread_text, bytes) catch return com.E_OUTOFMEMORY;
        return com.S_OK;
    }

    pub fn is_proofread_confirmed(self: *Label) bool {
        self.project.lock();
        defer self.project.unlock();
        return self.data.proofread_confirmed;
    }

    pub fn set_proofread_confirmed(self: *Label, value: bool) HR {
        self.project.lock();
        defer self.project.unlock();
        if (self.layer.editError(self.project)) |hr| return hr;
        self.data.proofread_confirmed = value;
        return com.S_OK;
    }

    pub fn get_effective_text(self: *Label, out: StringOut) HR {
        self.project.lock();
        defer self.project.unlock();
        return common.String.copy(self.project.allocator, out, self.data.effectiveText());
    }

    pub fn is_deleted(self: *Label) bool {
        self.project.lock();
        defer self.project.unlock();
        return self.data.deleted;
    }

    pub fn is_added(self: *Label) bool {
        return self.data.origin == null;
    }

    pub fn get_origin_translation_label(self: *Label, out: abi.Out(abi.ILpTranslationLabel)) HR {
        const dest = out orelse return com.E_POINTER;
        // The origin is immutable and retained for the entire lifetime of this label.
        const origin = self.data.origin orelse {
            dest.* = null;
            return common.not_found;
        };
        return publish(.translation, self.project, origin, dest);
    }
};
