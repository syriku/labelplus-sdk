const std = @import("std");
const com = @import("com");

//----------------------------------------------------------------------------------------------------------------------
const HResult = com.HRESULT;

//======================================================================================================================
// UTF-8 slices, interface outputs and import modes from labelplus_sdk.h
//======================================================================================================================
pub const StrSlice = extern struct {
    ptr: ?[*]const u8,
    len: usize,

    pub fn bytes(self: StrSlice) error{ NullPointer, InvalidArgument }![]const u8 {
        if (self.len == 0) return "";
        const data = (self.ptr orelse return error.NullPointer)[0..self.len];
        if (!std.unicode.utf8ValidateSlice(data)) return error.InvalidArgument;
        return data;
    }

    pub fn path(self: StrSlice) ![]const u8 {
        const data = try self.bytes();
        if (data.len == 0) return error.InvalidArgument;
        if (std.mem.findScalar(u8, data, 0) != null) return error.Io;
        return data;
    }
};

//----------------------------------------------------------------------------------------------------------------------
pub fn Out(comptime Interface: type) type {
    return ?*?*Interface.Raw;
}

//----------------------------------------------------------------------------------------------------------------------
pub const PageImportMode = enum(u32) {
    strict = 0,
    translation_only = 1,
    flatten_proofread = 2,
    _,
};

//======================================================================================================================
// Interface identifiers, inheritance and slot order form the public ABI
//======================================================================================================================
pub const ILpString = com.Interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72001", com.IUnknown, .{
    .byte_len = fn () usize,
    .as_ptr = fn () [*]const u8,
    .as_bytes = fn (?*?[*]const u8, ?*usize) HResult,
});

//----------------------------------------------------------------------------------------------------------------------
pub const ILpLabelBase = com.Interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72005", com.IUnknown, .{
    .get_x = fn () f64,
    .get_y = fn () f64,
    .set_position = fn (f64, f64) HResult,
    .get_category_index = fn () u32,
    .set_category_index = fn (u32) HResult,
});

//----------------------------------------------------------------------------------------------------------------------
pub const ILpLabel = com.Interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72002", ILpLabelBase, .{
    .get_translation = fn (Out(ILpString)) HResult,
    .set_translation = fn (StrSlice) HResult,
    .get_proofread_text = fn (Out(ILpString)) HResult,
    .set_proofread_text = fn (StrSlice) HResult,
    .is_proofread_confirmed = fn () bool,
    .set_proofread_confirmed = fn (bool) HResult,
    .get_effective_text = fn (Out(ILpString)) HResult,
});

//----------------------------------------------------------------------------------------------------------------------
pub const ILpPage = com.Interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72003", com.IUnknown, .{
    .get_name = fn (Out(ILpString)) HResult,
    .set_name = fn (StrSlice) HResult,
    .label_count = fn () u32,
    .get_label = fn (u32, Out(ILpLabel)) HResult,
    .add_label = fn (f64, f64, u32, StrSlice, Out(ILpLabel)) HResult,
    .insert_label = fn (u32, f64, f64, u32, StrSlice, Out(ILpLabel)) HResult,
    .remove_label = fn (u32) HResult,
    .move_label = fn (u32, u32) HResult,
    .clear_labels = fn () HResult,
});

//----------------------------------------------------------------------------------------------------------------------
pub const ILpProject = com.Interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72004", com.IUnknown, .{
    .get_comment = fn (Out(ILpString)) HResult,
    .set_comment = fn (StrSlice) HResult,
    .category_count = fn () u32,
    .get_category = fn (u32, Out(ILpString)) HResult,
    .add_category = fn (StrSlice, ?*u32) HResult,
    .rename_category = fn (u32, StrSlice) HResult,
    .remove_category = fn (u32) HResult,
    .clear_categories = fn () HResult,
    .page_count = fn () u32,
    .get_page = fn (u32, Out(ILpPage)) HResult,
    .find_page_by_name = fn (StrSlice, Out(ILpPage)) HResult,
    .add_page = fn (StrSlice, Out(ILpPage)) HResult,
    .insert_page = fn (u32, StrSlice, Out(ILpPage)) HResult,
    .rename_page = fn (u32, StrSlice) HResult,
    .remove_page = fn (u32) HResult,
    .move_page = fn (u32, u32) HResult,
    .clear_pages = fn () HResult,
    .export_lp_text = fn (Out(ILpString)) HResult,
    .export_lp_file = fn (StrSlice) HResult,
    .export_json = fn (Out(ILpString)) HResult,
    .save_json_file = fn (StrSlice) HResult,
});

//----------------------------------------------------------------------------------------------------------------------
pub const ILpProjectBase = com.Interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72006", com.IUnknown, .{
    .get_comment = fn (Out(ILpString)) HResult,
    .set_comment = fn (StrSlice) HResult,
    .category_count = fn () u32,
    .get_category = fn (u32, Out(ILpString)) HResult,
    .add_category = fn (StrSlice, ?*u32) HResult,
    .rename_category = fn (u32, StrSlice) HResult,
    .remove_category = fn (u32) HResult,
    .clear_categories = fn () HResult,
    .page_count = fn () u32,
    .rename_page = fn (u32, StrSlice) HResult,
    .remove_page = fn (u32) HResult,
    .move_page = fn (u32, u32) HResult,
    .clear_pages = fn () HResult,
    .export_lp_text = fn (Out(ILpString)) HResult,
    .export_lp_file = fn (StrSlice) HResult,
    .export_json = fn (Out(ILpString)) HResult,
    .save_json_file = fn (StrSlice) HResult,
});

//----------------------------------------------------------------------------------------------------------------------
pub const ILpTranslationLabel = com.Interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72007", ILpLabelBase, .{
    .get_text = fn (Out(ILpString)) HResult,
    .set_text = fn (StrSlice) HResult,
});

//----------------------------------------------------------------------------------------------------------------------
pub const ILpProofreadLabel = com.Interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72008", ILpLabelBase, .{
    .get_text = fn (Out(ILpString)) HResult,
    .set_text = fn (StrSlice) HResult,
    .is_proofread_confirmed = fn () bool,
    .set_proofread_confirmed = fn (bool) HResult,
    .is_deleted = fn () bool,
    .is_added = fn () bool,
    .get_origin_translation_label = fn (Out(ILpTranslationLabel)) HResult,
});

//----------------------------------------------------------------------------------------------------------------------
pub const ILpProofreadPage = com.Interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72009", com.IUnknown, .{
    .get_name = fn (Out(ILpString)) HResult,
    .set_name = fn (StrSlice) HResult,
    .is_proofread_mode = fn () bool,
    .translation_label_count = fn () u32,
    .get_translation_label = fn (u32, Out(ILpTranslationLabel)) HResult,
    .add_translation_label = fn (f64, f64, u32, StrSlice, Out(ILpTranslationLabel)) HResult,
    .insert_translation_label = fn (u32, f64, f64, u32, StrSlice, Out(ILpTranslationLabel)) HResult,
    .remove_translation_label = fn (u32) HResult,
    .move_translation_label = fn (u32, u32) HResult,
    .clear_translation_labels = fn () HResult,
    .proofread_label_count = fn () u32,
    .get_proofread_label = fn (u32, Out(ILpProofreadLabel)) HResult,
    .add_proofread_label = fn (f64, f64, u32, StrSlice, Out(ILpProofreadLabel)) HResult,
    .insert_proofread_label = fn (u32, f64, f64, u32, StrSlice, Out(ILpProofreadLabel)) HResult,
    .remove_proofread_label = fn (u32) HResult,
    .restore_proofread_label = fn (u32) HResult,
    .move_proofread_label = fn (u32, u32) HResult,
    .clear_proofread_labels = fn () HResult,
});

//----------------------------------------------------------------------------------------------------------------------
pub const ILpProofreadProject = com.Interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c7200a", ILpProjectBase, .{
    .is_proofread_mode = fn () bool,
    .enable_proofread_mode = fn () HResult,
    .get_page = fn (u32, Out(ILpProofreadPage)) HResult,
    .find_page_by_name = fn (StrSlice, Out(ILpProofreadPage)) HResult,
    .add_page = fn (StrSlice, Out(ILpProofreadPage)) HResult,
    .insert_page = fn (u32, StrSlice, Out(ILpProofreadPage)) HResult,
    .get_name = fn (Out(ILpString)) HResult,
    .set_name = fn (StrSlice) HResult,
    .import_page = fn (
        ?*ILpProofreadPage.Raw,
        u32,
        PageImportMode,
        ?[*]const u32,
        usize,
        Out(ILpProofreadPage),
    ) HResult,
});
