use std::fs;
use std::path::Path;
use std::sync::{Arc, RwLock};

use windows_core::{HRESULT, implement};

use crate::error::{
    E_BOUNDS, E_INVALIDARG, E_NOT_FOUND, LP_E_FORMAT, LP_E_IO, S_OK, write_optional_out, write_out,
};
use crate::format::{LpFormatError, json, lp_text};
use crate::interfaces::{
    ILpLabel, ILpLabel_Impl, ILpLabelBase_Impl, ILpPage, ILpPage_Impl, ILpProject, ILpProject_Impl,
    ILpProjectBase, ILpProjectBase_Impl,
};
use crate::model::{LabelData, PageData, ProjectData};
use crate::string::{ILpString, LpStrSlice, LpString};

#[implement(ILpLabel)]
pub(crate) struct LpLabel {
    data: Arc<RwLock<LabelData>>,
}

impl LpLabel {
    #[inline]
    pub(crate) fn from_arc(data: Arc<RwLock<LabelData>>) -> ILpLabel {
        Self { data }.into()
    }
}

impl ILpLabelBase_Impl for LpLabel_Impl {
    unsafe fn get_x(&self) -> f64 {
        self.data.read().unwrap_or_else(|e| e.into_inner()).x
    }

    unsafe fn get_y(&self) -> f64 {
        self.data.read().unwrap_or_else(|e| e.into_inner()).y
    }

    unsafe fn set_position(&self, x: f64, y: f64) -> HRESULT {
        if !x.is_finite() || !y.is_finite() {
            return E_INVALIDARG;
        }
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        data.x = x;
        data.y = y;
        S_OK
    }

    unsafe fn get_category_index(&self) -> u32 {
        self.data
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .category_index
    }

    unsafe fn set_category_index(&self, category_index: u32) -> HRESULT {
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        data.category_index = category_index;
        S_OK
    }
}

impl ILpLabel_Impl for LpLabel_Impl {
    unsafe fn get_translation(&self, out_text: *mut Option<ILpString>) -> HRESULT {
        let text = self
            .data
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .translation
            .clone();
        unsafe { write_out(out_text, LpString::new(text)) }
    }

    unsafe fn set_translation(&self, text: LpStrSlice) -> HRESULT {
        let s = match unsafe { text.as_str() } {
            Ok(s) => s,
            Err(hr) => return hr,
        };
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        data.translation.clear();
        data.translation.push_str(s);
        S_OK
    }

    unsafe fn get_proofread_text(&self, out_text: *mut Option<ILpString>) -> HRESULT {
        let text = self
            .data
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .proofread_text
            .clone();
        unsafe { write_out(out_text, LpString::new(text)) }
    }

    unsafe fn set_proofread_text(&self, text: LpStrSlice) -> HRESULT {
        let s = match unsafe { text.as_str() } {
            Ok(s) => s,
            Err(hr) => return hr,
        };
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        data.proofread_text.clear();
        data.proofread_text.push_str(s);
        S_OK
    }

    unsafe fn is_proofread_confirmed(&self) -> bool {
        self.data
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .proofread_confirmed
    }

    unsafe fn set_proofread_confirmed(&self, confirmed: bool) -> HRESULT {
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        data.proofread_confirmed = confirmed;
        S_OK
    }

    unsafe fn get_effective_text(&self, out_text: *mut Option<ILpString>) -> HRESULT {
        let text = self
            .data
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .effective_text()
            .to_string();
        unsafe { write_out(out_text, LpString::new(text)) }
    }
}

#[implement(ILpPage)]
pub(crate) struct LpPage {
    data: Arc<RwLock<PageData>>,
}

impl LpPage {
    #[inline]
    pub(crate) fn from_arc(data: Arc<RwLock<PageData>>) -> ILpPage {
        Self { data }.into()
    }
}

impl ILpPage_Impl for LpPage_Impl {
    unsafe fn get_name(&self, out_name: *mut Option<ILpString>) -> HRESULT {
        let name = self
            .data
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .name
            .clone();
        unsafe { write_out(out_name, LpString::new(name)) }
    }

    unsafe fn set_name(&self, name: LpStrSlice) -> HRESULT {
        let s = match unsafe { name.as_str() } {
            Ok(s) => s,
            Err(hr) => return hr,
        };
        if s.trim().is_empty() {
            return E_INVALIDARG;
        }
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        data.name.clear();
        data.name.push_str(s);
        S_OK
    }

    unsafe fn label_count(&self) -> u32 {
        self.data
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .labels
            .len() as u32
    }

    unsafe fn get_label(&self, index: u32, out_label: *mut Option<ILpLabel>) -> HRESULT {
        let data = self.data.read().unwrap_or_else(|e| e.into_inner());
        let Some(label_arc) = data.labels.get(index as usize) else {
            return E_BOUNDS;
        };
        let label = LpLabel::from_arc(Arc::clone(label_arc));
        unsafe { write_out(out_label, label) }
    }

    unsafe fn add_label(
        &self,
        x: f64,
        y: f64,
        category_index: u32,
        translation: LpStrSlice,
        out_label: *mut Option<ILpLabel>,
    ) -> HRESULT {
        if !x.is_finite() || !y.is_finite() {
            return E_INVALIDARG;
        }
        let text = match unsafe { translation.as_str() } {
            Ok(s) => s,
            Err(hr) => return hr,
        };
        let label_arc = Arc::new(RwLock::new(LabelData::new(x, y, category_index, text)));
        {
            let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
            data.labels.push(Arc::clone(&label_arc));
        }
        unsafe { write_optional_out(out_label, LpLabel::from_arc(label_arc)) }
    }

    unsafe fn insert_label(
        &self,
        index: u32,
        x: f64,
        y: f64,
        category_index: u32,
        translation: LpStrSlice,
        out_label: *mut Option<ILpLabel>,
    ) -> HRESULT {
        if !x.is_finite() || !y.is_finite() {
            return E_INVALIDARG;
        }
        let text = match unsafe { translation.as_str() } {
            Ok(s) => s,
            Err(hr) => return hr,
        };
        let label_arc = Arc::new(RwLock::new(LabelData::new(x, y, category_index, text)));
        {
            let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
            let idx = index as usize;
            if idx > data.labels.len() {
                return E_BOUNDS;
            }
            data.labels.insert(idx, Arc::clone(&label_arc));
        }
        unsafe { write_optional_out(out_label, LpLabel::from_arc(label_arc)) }
    }

    unsafe fn remove_label(&self, index: u32) -> HRESULT {
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        let idx = index as usize;
        if idx >= data.labels.len() {
            return E_BOUNDS;
        }
        data.labels.remove(idx);
        S_OK
    }

    unsafe fn move_label(&self, from_index: u32, to_index: u32) -> HRESULT {
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        let from = from_index as usize;
        let to = to_index as usize;
        if from >= data.labels.len() || to >= data.labels.len() {
            return E_BOUNDS;
        }
        if from != to {
            let item = data.labels.remove(from);
            data.labels.insert(to, item);
        }
        S_OK
    }

    unsafe fn clear_labels(&self) -> HRESULT {
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        data.labels.clear();
        S_OK
    }
}

#[implement(ILpProject, ILpProjectBase)]
pub(crate) struct LpProject {
    data: Arc<RwLock<ProjectData>>,
}

impl LpProject {
    #[inline]
    pub(crate) fn from_data(data: ProjectData) -> ILpProject {
        Self {
            data: Arc::new(RwLock::new(data)),
        }
        .into()
    }
}

impl ILpProject_Impl for LpProject_Impl {
    unsafe fn get_comment(&self, out_comment: *mut Option<ILpString>) -> HRESULT {
        let comment = self
            .data
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .comment
            .clone();
        unsafe { write_out(out_comment, LpString::new(comment)) }
    }

    unsafe fn set_comment(&self, comment: LpStrSlice) -> HRESULT {
        let s = match unsafe { comment.as_str() } {
            Ok(s) => s,
            Err(hr) => return hr,
        };
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        data.comment.clear();
        data.comment.push_str(s);
        S_OK
    }

    unsafe fn category_count(&self) -> u32 {
        self.data
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .categories
            .len() as u32
    }

    unsafe fn get_category(&self, index: u32, out_name: *mut Option<ILpString>) -> HRESULT {
        let data = self.data.read().unwrap_or_else(|e| e.into_inner());
        let Some(name) = data.categories.get(index as usize) else {
            return E_BOUNDS;
        };
        unsafe { write_out(out_name, LpString::new(name.clone())) }
    }

    unsafe fn add_category(&self, name: LpStrSlice, out_index: *mut u32) -> HRESULT {
        let raw = match unsafe { name.as_str() } {
            Ok(s) => s,
            Err(hr) => return hr,
        };
        let normalized = ProjectData::normalize_category_name(raw);
        if normalized.is_empty() {
            return E_INVALIDARG;
        }
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        let new_idx = data.categories.len() as u32;
        data.categories.push(normalized);
        if !out_index.is_null() {
            unsafe {
                out_index.write(new_idx);
            }
        }
        S_OK
    }

    unsafe fn rename_category(&self, index: u32, name: LpStrSlice) -> HRESULT {
        let raw = match unsafe { name.as_str() } {
            Ok(s) => s,
            Err(hr) => return hr,
        };
        let normalized = ProjectData::normalize_category_name(raw);
        if normalized.is_empty() {
            return E_INVALIDARG;
        }
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        let Some(slot) = data.categories.get_mut(index as usize) else {
            return E_BOUNDS;
        };
        *slot = normalized;
        S_OK
    }

    unsafe fn remove_category(&self, index: u32) -> HRESULT {
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        let idx = index as usize;
        if idx >= data.categories.len() {
            return E_BOUNDS;
        }
        data.categories.remove(idx);

        for page_lock in &data.pages {
            let page = page_lock.read().unwrap_or_else(|e| e.into_inner());
            for label_lock in &page.labels {
                let mut label = label_lock.write().unwrap_or_else(|e| e.into_inner());
                if label.category_index == index {
                    label.category_index = 0;
                } else if label.category_index > index {
                    label.category_index -= 1;
                }
            }
        }
        S_OK
    }

    unsafe fn clear_categories(&self) -> HRESULT {
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        data.categories.clear();
        for page_lock in &data.pages {
            let page = page_lock.read().unwrap_or_else(|e| e.into_inner());
            for label_lock in &page.labels {
                let mut label = label_lock.write().unwrap_or_else(|e| e.into_inner());
                label.category_index = 0;
            }
        }
        S_OK
    }

    unsafe fn page_count(&self) -> u32 {
        self.data
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .pages
            .len() as u32
    }

    unsafe fn get_page(&self, index: u32, out_page: *mut Option<ILpPage>) -> HRESULT {
        let data = self.data.read().unwrap_or_else(|e| e.into_inner());
        let Some(page_arc) = data.pages.get(index as usize) else {
            return E_BOUNDS;
        };
        unsafe { write_out(out_page, LpPage::from_arc(Arc::clone(page_arc))) }
    }

    unsafe fn find_page_by_name(
        &self,
        name: LpStrSlice,
        out_page: *mut Option<ILpPage>,
    ) -> HRESULT {
        let target = match unsafe { name.as_str() } {
            Ok(s) => s,
            Err(hr) => return hr,
        };
        let data = self.data.read().unwrap_or_else(|e| e.into_inner());

        for page_arc in &data.pages {
            let page = page_arc.read().unwrap_or_else(|e| e.into_inner());
            if page.name == target {
                drop(page);
                return unsafe { write_out(out_page, LpPage::from_arc(Arc::clone(page_arc))) };
            }
        }
        for page_arc in &data.pages {
            let page = page_arc.read().unwrap_or_else(|e| e.into_inner());
            if page.name.eq_ignore_ascii_case(target) {
                drop(page);
                return unsafe { write_out(out_page, LpPage::from_arc(Arc::clone(page_arc))) };
            }
        }

        E_NOT_FOUND
    }

    unsafe fn add_page(&self, name: LpStrSlice, out_page: *mut Option<ILpPage>) -> HRESULT {
        let s = match unsafe { name.as_str() } {
            Ok(s) => s,
            Err(hr) => return hr,
        };
        if s.trim().is_empty() {
            return E_INVALIDARG;
        }
        let page_arc = Arc::new(RwLock::new(PageData::new(s)));
        {
            let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
            data.pages.push(Arc::clone(&page_arc));
        }
        unsafe { write_optional_out(out_page, LpPage::from_arc(page_arc)) }
    }

    unsafe fn insert_page(
        &self,
        index: u32,
        name: LpStrSlice,
        out_page: *mut Option<ILpPage>,
    ) -> HRESULT {
        let s = match unsafe { name.as_str() } {
            Ok(s) => s,
            Err(hr) => return hr,
        };
        if s.trim().is_empty() {
            return E_INVALIDARG;
        }
        let page_arc = Arc::new(RwLock::new(PageData::new(s)));
        {
            let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
            let idx = index as usize;
            if idx > data.pages.len() {
                return E_BOUNDS;
            }
            data.pages.insert(idx, Arc::clone(&page_arc));
        }
        unsafe { write_optional_out(out_page, LpPage::from_arc(page_arc)) }
    }

    unsafe fn rename_page(&self, index: u32, name: LpStrSlice) -> HRESULT {
        let s = match unsafe { name.as_str() } {
            Ok(s) => s,
            Err(hr) => return hr,
        };
        if s.trim().is_empty() {
            return E_INVALIDARG;
        }
        let data = self.data.read().unwrap_or_else(|e| e.into_inner());
        let Some(page_arc) = data.pages.get(index as usize) else {
            return E_BOUNDS;
        };
        let mut page = page_arc.write().unwrap_or_else(|e| e.into_inner());
        page.name.clear();
        page.name.push_str(s);
        S_OK
    }

    unsafe fn remove_page(&self, index: u32) -> HRESULT {
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        let idx = index as usize;
        if idx >= data.pages.len() {
            return E_BOUNDS;
        }
        data.pages.remove(idx);
        S_OK
    }

    unsafe fn move_page(&self, from_index: u32, to_index: u32) -> HRESULT {
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        let from = from_index as usize;
        let to = to_index as usize;
        if from >= data.pages.len() || to >= data.pages.len() {
            return E_BOUNDS;
        }
        if from != to {
            let item = data.pages.remove(from);
            data.pages.insert(to, item);
        }
        S_OK
    }

    unsafe fn clear_pages(&self) -> HRESULT {
        let mut data = self.data.write().unwrap_or_else(|e| e.into_inner());
        data.pages.clear();
        S_OK
    }

    unsafe fn export_lp_text(&self, out_text: *mut Option<ILpString>) -> HRESULT {
        let text = {
            let data = self.data.read().unwrap_or_else(|e| e.into_inner());
            lp_text::export_lp_text(&data)
        };
        unsafe { write_out(out_text, LpString::new(text)) }
    }

    unsafe fn export_lp_file(&self, path: LpStrSlice) -> HRESULT {
        let path_str = match unsafe { path.as_str() } {
            Ok(s) if !s.is_empty() => s,
            Ok(_) => return E_INVALIDARG,
            Err(hr) => return hr,
        };
        let text = {
            let data = self.data.read().unwrap_or_else(|e| e.into_inner());
            lp_text::export_lp_text(&data)
        };
        match fs::write(Path::new(path_str), text.as_bytes()) {
            Ok(()) => S_OK,
            Err(_) => LP_E_IO,
        }
    }

    unsafe fn export_json(&self, out_json: *mut Option<ILpString>) -> HRESULT {
        let json_res = {
            let data = self.data.read().unwrap_or_else(|e| e.into_inner());
            json::to_json_string(&data)
        };
        match json_res {
            Ok(s) => unsafe { write_out(out_json, LpString::new(s)) },
            Err(_) => LP_E_FORMAT,
        }
    }

    unsafe fn save_json_file(&self, path: LpStrSlice) -> HRESULT {
        let path_str = match unsafe { path.as_str() } {
            Ok(s) if !s.is_empty() => s,
            Ok(_) => return E_INVALIDARG,
            Err(hr) => return hr,
        };
        let json_res = {
            let data = self.data.read().unwrap_or_else(|e| e.into_inner());
            json::to_json_string(&data)
        };
        let content = match json_res {
            Ok(s) => s,
            Err(_) => return LP_E_FORMAT,
        };
        match fs::write(Path::new(path_str), content.as_bytes()) {
            Ok(()) => S_OK,
            Err(_) => LP_E_IO,
        }
    }
}

impl ILpProjectBase_Impl for LpProject_Impl {
    unsafe fn get_comment(&self, out_comment: *mut Option<ILpString>) -> HRESULT {
        unsafe { ILpProject_Impl::get_comment(self, out_comment) }
    }

    unsafe fn set_comment(&self, comment: LpStrSlice) -> HRESULT {
        unsafe { ILpProject_Impl::set_comment(self, comment) }
    }

    unsafe fn category_count(&self) -> u32 {
        unsafe { ILpProject_Impl::category_count(self) }
    }

    unsafe fn get_category(&self, index: u32, out_name: *mut Option<ILpString>) -> HRESULT {
        unsafe { ILpProject_Impl::get_category(self, index, out_name) }
    }

    unsafe fn add_category(&self, name: LpStrSlice, out_index: *mut u32) -> HRESULT {
        unsafe { ILpProject_Impl::add_category(self, name, out_index) }
    }

    unsafe fn rename_category(&self, index: u32, name: LpStrSlice) -> HRESULT {
        unsafe { ILpProject_Impl::rename_category(self, index, name) }
    }

    unsafe fn remove_category(&self, index: u32) -> HRESULT {
        unsafe { ILpProject_Impl::remove_category(self, index) }
    }

    unsafe fn clear_categories(&self) -> HRESULT {
        unsafe { ILpProject_Impl::clear_categories(self) }
    }

    unsafe fn page_count(&self) -> u32 {
        unsafe { ILpProject_Impl::page_count(self) }
    }

    unsafe fn rename_page(&self, index: u32, name: LpStrSlice) -> HRESULT {
        unsafe { ILpProject_Impl::rename_page(self, index, name) }
    }

    unsafe fn remove_page(&self, index: u32) -> HRESULT {
        unsafe { ILpProject_Impl::remove_page(self, index) }
    }

    unsafe fn move_page(&self, from_index: u32, to_index: u32) -> HRESULT {
        unsafe { ILpProject_Impl::move_page(self, from_index, to_index) }
    }

    unsafe fn clear_pages(&self) -> HRESULT {
        unsafe { ILpProject_Impl::clear_pages(self) }
    }

    unsafe fn export_lp_text(&self, out_text: *mut Option<ILpString>) -> HRESULT {
        unsafe { ILpProject_Impl::export_lp_text(self, out_text) }
    }

    unsafe fn export_lp_file(&self, path: LpStrSlice) -> HRESULT {
        unsafe { ILpProject_Impl::export_lp_file(self, path) }
    }

    unsafe fn export_json(&self, out_json: *mut Option<ILpString>) -> HRESULT {
        unsafe { ILpProject_Impl::export_json(self, out_json) }
    }

    unsafe fn save_json_file(&self, path: LpStrSlice) -> HRESULT {
        unsafe { ILpProject_Impl::save_json_file(self, path) }
    }
}

pub fn create_project() -> ILpProject {
    LpProject::from_data(ProjectData::new())
}

pub fn import_lp_text(input: &str) -> Result<ILpProject, LpFormatError> {
    let data = lp_text::parse_lp_text(input)?;
    Ok(LpProject::from_data(data))
}

pub fn import_lp_file(path: impl AsRef<Path>) -> Result<ILpProject, std::io::Error> {
    let content = fs::read_to_string(path)?;
    lp_text::parse_lp_text(&content)
        .map(LpProject::from_data)
        .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))
}

pub fn load_json(input: &str) -> Result<ILpProject, LpFormatError> {
    let data = json::from_json_str(input)?;
    Ok(LpProject::from_data(data))
}

pub fn load_json_file(path: impl AsRef<Path>) -> Result<ILpProject, std::io::Error> {
    let content = fs::read_to_string(path)?;
    json::from_json_str(&content)
        .map(LpProject::from_data)
        .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))
}
