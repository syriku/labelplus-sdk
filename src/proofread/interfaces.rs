use crate::interfaces::{ILpLabelBase, ILpLabelBase_Impl, ILpProjectBase, ILpProjectBase_Impl};
use crate::string::{ILpString, LpStrSlice};
use windows_core::{HRESULT, IUnknown, interface};

#[interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72007")]
pub unsafe trait ILpTranslationLabel: ILpLabelBase {
    pub fn get_text(&self, out_text: *mut Option<ILpString>) -> HRESULT;
    pub fn set_text(&self, text: LpStrSlice) -> HRESULT;
}

#[interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72008")]
pub unsafe trait ILpProofreadLabel: ILpLabelBase {
    pub fn get_text(&self, out_text: *mut Option<ILpString>) -> HRESULT;
    pub fn set_text(&self, text: LpStrSlice) -> HRESULT;
    pub fn is_proofread_confirmed(&self) -> bool;
    pub fn set_proofread_confirmed(&self, confirmed: bool) -> HRESULT;
    pub fn is_deleted(&self) -> bool;
    pub fn is_added(&self) -> bool;
    pub fn get_origin_translation_label(
        &self,
        out_label: *mut Option<ILpTranslationLabel>,
    ) -> HRESULT;
}

#[interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c72009")]
pub unsafe trait ILpProofreadPage: IUnknown {
    pub fn get_name(&self, out_name: *mut Option<ILpString>) -> HRESULT;
    pub fn set_name(&self, name: LpStrSlice) -> HRESULT;
    pub fn is_proofread_mode(&self) -> bool;

    pub fn translation_label_count(&self) -> u32;
    pub fn get_translation_label(
        &self,
        index: u32,
        out_label: *mut Option<ILpTranslationLabel>,
    ) -> HRESULT;
    pub fn add_translation_label(
        &self,
        x: f64,
        y: f64,
        category_index: u32,
        text: LpStrSlice,
        out_label: *mut Option<ILpTranslationLabel>,
    ) -> HRESULT;
    pub fn insert_translation_label(
        &self,
        index: u32,
        x: f64,
        y: f64,
        category_index: u32,
        text: LpStrSlice,
        out_label: *mut Option<ILpTranslationLabel>,
    ) -> HRESULT;
    pub fn remove_translation_label(&self, index: u32) -> HRESULT;
    pub fn move_translation_label(&self, from_index: u32, to_index: u32) -> HRESULT;
    pub fn clear_translation_labels(&self) -> HRESULT;

    pub fn proofread_label_count(&self) -> u32;
    pub fn get_proofread_label(
        &self,
        index: u32,
        out_label: *mut Option<ILpProofreadLabel>,
    ) -> HRESULT;
    pub fn add_proofread_label(
        &self,
        x: f64,
        y: f64,
        category_index: u32,
        text: LpStrSlice,
        out_label: *mut Option<ILpProofreadLabel>,
    ) -> HRESULT;
    pub fn insert_proofread_label(
        &self,
        index: u32,
        x: f64,
        y: f64,
        category_index: u32,
        text: LpStrSlice,
        out_label: *mut Option<ILpProofreadLabel>,
    ) -> HRESULT;
    pub fn remove_proofread_label(&self, index: u32) -> HRESULT;
    pub fn restore_proofread_label(&self, index: u32) -> HRESULT;
    pub fn move_proofread_label(&self, from_index: u32, to_index: u32) -> HRESULT;
    pub fn clear_proofread_labels(&self) -> HRESULT;
}

#[interface("8a6d3c14-9e7b-4f21-b4a2-6d91e3c7200a")]
pub unsafe trait ILpProofreadProject: ILpProjectBase {
    pub fn is_proofread_mode(&self) -> bool;
    pub fn enable_proofread_mode(&self) -> HRESULT;

    pub fn get_page(&self, index: u32, out_page: *mut Option<ILpProofreadPage>) -> HRESULT;
    pub fn find_page_by_name(
        &self,
        name: LpStrSlice,
        out_page: *mut Option<ILpProofreadPage>,
    ) -> HRESULT;
    pub fn add_page(&self, name: LpStrSlice, out_page: *mut Option<ILpProofreadPage>) -> HRESULT;
    pub fn insert_page(
        &self,
        index: u32,
        name: LpStrSlice,
        out_page: *mut Option<ILpProofreadPage>,
    ) -> HRESULT;

    pub fn get_name(&self, out_name: *mut Option<ILpString>) -> HRESULT;
    pub fn set_name(&self, name: LpStrSlice) -> HRESULT;
}
