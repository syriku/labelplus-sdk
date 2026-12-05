use windows_core::{HRESULT, IUnknown, interface};

use crate::string::{ILpString, LpStrSlice};

#[interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72005")]
pub unsafe trait ILpLabelBase: IUnknown {
    pub fn get_x(&self) -> f64;
    pub fn get_y(&self) -> f64;
    pub fn set_position(&self, x: f64, y: f64) -> HRESULT;
    pub fn get_category_index(&self) -> u32;
    pub fn set_category_index(&self, category_index: u32) -> HRESULT;
}

#[interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72002")]
pub unsafe trait ILpLabel: ILpLabelBase {
    pub fn get_translation(&self, out_text: *mut Option<ILpString>) -> HRESULT;
    pub fn set_translation(&self, text: LpStrSlice) -> HRESULT;
    pub fn get_proofread_text(&self, out_text: *mut Option<ILpString>) -> HRESULT;
    pub fn set_proofread_text(&self, text: LpStrSlice) -> HRESULT;
    pub fn is_proofread_confirmed(&self) -> bool;
    pub fn set_proofread_confirmed(&self, confirmed: bool) -> HRESULT;
    pub fn get_effective_text(&self, out_text: *mut Option<ILpString>) -> HRESULT;
}

#[interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72003")]
pub unsafe trait ILpPage: IUnknown {
    pub fn get_name(&self, out_name: *mut Option<ILpString>) -> HRESULT;
    pub fn set_name(&self, name: LpStrSlice) -> HRESULT;
    pub fn label_count(&self) -> u32;
    pub fn get_label(&self, index: u32, out_label: *mut Option<ILpLabel>) -> HRESULT;
    pub fn add_label(
        &self,
        x: f64,
        y: f64,
        category_index: u32,
        translation: LpStrSlice,
        out_label: *mut Option<ILpLabel>,
    ) -> HRESULT;
    pub fn insert_label(
        &self,
        index: u32,
        x: f64,
        y: f64,
        category_index: u32,
        translation: LpStrSlice,
        out_label: *mut Option<ILpLabel>,
    ) -> HRESULT;
    pub fn remove_label(&self, index: u32) -> HRESULT;
    pub fn move_label(&self, from_index: u32, to_index: u32) -> HRESULT;
    pub fn clear_labels(&self) -> HRESULT;
}

#[interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72004")]
pub unsafe trait ILpProject: IUnknown {
    pub fn get_comment(&self, out_comment: *mut Option<ILpString>) -> HRESULT;
    pub fn set_comment(&self, comment: LpStrSlice) -> HRESULT;

    pub fn category_count(&self) -> u32;
    pub fn get_category(&self, index: u32, out_name: *mut Option<ILpString>) -> HRESULT;
    pub fn add_category(&self, name: LpStrSlice, out_index: *mut u32) -> HRESULT;
    pub fn rename_category(&self, index: u32, name: LpStrSlice) -> HRESULT;
    pub fn remove_category(&self, index: u32) -> HRESULT;
    pub fn clear_categories(&self) -> HRESULT;

    pub fn page_count(&self) -> u32;
    pub fn get_page(&self, index: u32, out_page: *mut Option<ILpPage>) -> HRESULT;
    pub fn find_page_by_name(&self, name: LpStrSlice, out_page: *mut Option<ILpPage>) -> HRESULT;
    pub fn add_page(&self, name: LpStrSlice, out_page: *mut Option<ILpPage>) -> HRESULT;
    pub fn insert_page(
        &self,
        index: u32,
        name: LpStrSlice,
        out_page: *mut Option<ILpPage>,
    ) -> HRESULT;
    pub fn rename_page(&self, index: u32, name: LpStrSlice) -> HRESULT;
    pub fn remove_page(&self, index: u32) -> HRESULT;
    pub fn move_page(&self, from_index: u32, to_index: u32) -> HRESULT;
    pub fn clear_pages(&self) -> HRESULT;

    pub fn export_lp_text(&self, out_text: *mut Option<ILpString>) -> HRESULT;
    pub fn export_lp_file(&self, path: LpStrSlice) -> HRESULT;

    pub fn export_json(&self, out_json: *mut Option<ILpString>) -> HRESULT;
    pub fn save_json_file(&self, path: LpStrSlice) -> HRESULT;
}

#[interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72006")]
pub unsafe trait ILpProjectBase: IUnknown {
    pub fn get_comment(&self, out_comment: *mut Option<ILpString>) -> HRESULT;
    pub fn set_comment(&self, comment: LpStrSlice) -> HRESULT;

    pub fn category_count(&self) -> u32;
    pub fn get_category(&self, index: u32, out_name: *mut Option<ILpString>) -> HRESULT;
    pub fn add_category(&self, name: LpStrSlice, out_index: *mut u32) -> HRESULT;
    pub fn rename_category(&self, index: u32, name: LpStrSlice) -> HRESULT;
    pub fn remove_category(&self, index: u32) -> HRESULT;
    pub fn clear_categories(&self) -> HRESULT;

    pub fn page_count(&self) -> u32;
    pub fn rename_page(&self, index: u32, name: LpStrSlice) -> HRESULT;
    pub fn remove_page(&self, index: u32) -> HRESULT;
    pub fn move_page(&self, from_index: u32, to_index: u32) -> HRESULT;
    pub fn clear_pages(&self) -> HRESULT;

    pub fn export_lp_text(&self, out_text: *mut Option<ILpString>) -> HRESULT;
    pub fn export_lp_file(&self, path: LpStrSlice) -> HRESULT;

    pub fn export_json(&self, out_json: *mut Option<ILpString>) -> HRESULT;
    pub fn save_json_file(&self, path: LpStrSlice) -> HRESULT;
}
