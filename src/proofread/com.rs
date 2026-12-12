use super::{format, interfaces::*, model::*};
use crate::error::*;
use crate::interfaces::{ILpLabelBase_Impl, ILpProjectBase_Impl};
use crate::model::ProjectData;
use crate::string::{ILpString, LpStrSlice, LpString};
use std::fs;
use std::path::Path;
use std::sync::Arc;
use std::sync::atomic::Ordering;
use windows_core::{HRESULT, implement};

#[derive(Clone, Copy)]
enum Layer {
    Translation,
    Proofread,
}

struct Handle<T> {
    project: Shared<ProofreadProjectData>,
    data: Shared<T>,
}
impl<T> Handle<T> {
    fn edit(&self, layer: Layer, change: impl FnOnce(&mut T) -> HRESULT) -> HRESULT {
        // Keep the mode check and mutation on the same side of the project snapshot.
        let project = read(&self.project);
        match (layer, project.proofread_mode.load(Ordering::Acquire)) {
            (Layer::Translation, true) => LP_E_PROOFREAD_MODE_ACTIVE,
            (Layer::Proofread, false) => LP_E_PROOFREAD_MODE_INACTIVE,
            _ => change(&mut write(&self.data)),
        }
    }
}

fn move_item<T>(items: &mut Vec<T>, from: u32, to: u32) -> HRESULT {
    let (from, to) = (from as usize, to as usize);
    if from >= items.len() || to >= items.len() {
        return E_BOUNDS;
    }
    if from != to {
        let item = items.remove(from);
        items.insert(to, item);
    }
    S_OK
}

#[implement(ILpTranslationLabel)]
struct LpTranslationLabel {
    handle: Handle<TranslationLabelData>,
}
impl LpTranslationLabel {
    fn from_arc(
        project: &Shared<ProofreadProjectData>,
        data: &Shared<TranslationLabelData>,
    ) -> ILpTranslationLabel {
        Self {
            handle: Handle {
                project: project.clone(),
                data: data.clone(),
            },
        }
        .into()
    }
}
impl ILpLabelBase_Impl for LpTranslationLabel_Impl {
    unsafe fn get_x(&self) -> f64 {
        read(&self.handle.data).x
    }
    unsafe fn get_y(&self) -> f64 {
        read(&self.handle.data).y
    }
    unsafe fn set_position(&self, x: f64, y: f64) -> HRESULT {
        self.handle.edit(Layer::Translation, |data| {
            if !x.is_finite() || !y.is_finite() {
                return E_INVALIDARG;
            }
            data.x = x;
            data.y = y;
            S_OK
        })
    }
    unsafe fn get_category_index(&self) -> u32 {
        read(&self.handle.data).category_index
    }
    unsafe fn set_category_index(&self, category_index: u32) -> HRESULT {
        self.handle.edit(Layer::Translation, |data| {
            data.category_index = category_index;
            S_OK
        })
    }
}
impl ILpTranslationLabel_Impl for LpTranslationLabel_Impl {
    unsafe fn get_text(&self, out: *mut Option<ILpString>) -> HRESULT {
        unsafe { write_out(out, LpString::new(read(&self.handle.data).text.clone())) }
    }
    unsafe fn set_text(&self, text: LpStrSlice) -> HRESULT {
        self.handle
            .edit(Layer::Translation, |data| match unsafe { text.as_str() } {
                Ok(text) => {
                    text.clone_into(&mut data.text);
                    S_OK
                }
                Err(hr) => hr,
            })
    }
}

#[implement(ILpProofreadLabel)]
struct LpProofreadLabel {
    handle: Handle<ProofreadLabelData>,
}
impl LpProofreadLabel {
    fn from_arc(
        project: &Shared<ProofreadProjectData>,
        data: &Shared<ProofreadLabelData>,
    ) -> ILpProofreadLabel {
        Self {
            handle: Handle {
                project: project.clone(),
                data: data.clone(),
            },
        }
        .into()
    }
}
impl ILpLabelBase_Impl for LpProofreadLabel_Impl {
    unsafe fn get_x(&self) -> f64 {
        read(&self.handle.data).label.x
    }
    unsafe fn get_y(&self) -> f64 {
        read(&self.handle.data).label.y
    }
    unsafe fn set_position(&self, x: f64, y: f64) -> HRESULT {
        self.handle.edit(Layer::Proofread, |data| {
            if !x.is_finite() || !y.is_finite() {
                return E_INVALIDARG;
            }
            data.label.x = x;
            data.label.y = y;
            S_OK
        })
    }
    unsafe fn get_category_index(&self) -> u32 {
        read(&self.handle.data).label.category_index
    }
    unsafe fn set_category_index(&self, category_index: u32) -> HRESULT {
        self.handle.edit(Layer::Proofread, |data| {
            data.label.category_index = category_index;
            S_OK
        })
    }
}
impl ILpProofreadLabel_Impl for LpProofreadLabel_Impl {
    unsafe fn get_text(&self, out: *mut Option<ILpString>) -> HRESULT {
        unsafe {
            write_out(
                out,
                LpString::new(read(&self.handle.data).label.text.clone()),
            )
        }
    }
    unsafe fn set_text(&self, text: LpStrSlice) -> HRESULT {
        self.handle
            .edit(Layer::Proofread, |data| match unsafe { text.as_str() } {
                Ok(text) => {
                    text.clone_into(&mut data.label.text);
                    S_OK
                }
                Err(hr) => hr,
            })
    }

    unsafe fn is_proofread_confirmed(&self) -> bool {
        read(&self.handle.data).proofread_confirmed
    }
    unsafe fn set_proofread_confirmed(&self, confirmed: bool) -> HRESULT {
        self.handle.edit(Layer::Proofread, |data| {
            data.proofread_confirmed = confirmed;
            S_OK
        })
    }
    unsafe fn is_deleted(&self) -> bool {
        read(&self.handle.data).deleted
    }
    unsafe fn is_added(&self) -> bool {
        read(&self.handle.data).origin.is_none()
    }
    unsafe fn get_origin_translation_label(
        &self,
        out: *mut Option<ILpTranslationLabel>,
    ) -> HRESULT {
        if out.is_null() {
            return E_POINTER;
        }
        let data = read(&self.handle.data);
        if let Some(origin) = &data.origin {
            unsafe {
                write_out(
                    out,
                    LpTranslationLabel::from_arc(&self.handle.project, origin),
                )
            }
        } else {
            unsafe { out.write(None) };
            E_NOT_FOUND
        }
    }
}

#[implement(ILpProofreadPage)]
struct LpProofreadPage {
    handle: Handle<ProofreadPageData>,
}
impl LpProofreadPage {
    fn from_arc(
        project: &Shared<ProofreadProjectData>,
        data: &Shared<ProofreadPageData>,
    ) -> ILpProofreadPage {
        Self {
            handle: Handle {
                project: project.clone(),
                data: data.clone(),
            },
        }
        .into()
    }
}
unsafe fn new_label(
    x: f64,
    y: f64,
    category_index: u32,
    text: LpStrSlice,
) -> Result<TranslationLabelData, HRESULT> {
    if !x.is_finite() || !y.is_finite() {
        return Err(E_INVALIDARG);
    }
    Ok(TranslationLabelData {
        x,
        y,
        category_index,
        text: unsafe { text.as_str()? }.to_owned(),
    })
}
impl LpProofreadPage_Impl {
    unsafe fn insert_translation(
        &self,
        index: Option<u32>,
        x: f64,
        y: f64,
        category_index: u32,
        text: LpStrSlice,
        out: *mut Option<ILpTranslationLabel>,
    ) -> HRESULT {
        self.handle.edit(Layer::Translation, |page| {
            let label = match unsafe { new_label(x, y, category_index, text) } {
                Ok(label) => label,
                Err(hr) => return hr,
            };
            let labels = &mut page.translation_labels;
            let index = index.map_or(labels.len(), |i| i as usize);
            if index > labels.len() {
                return E_BOUNDS;
            }
            let label = shared(label);
            labels.insert(index, label.clone());
            unsafe {
                write_optional_out(
                    out,
                    LpTranslationLabel::from_arc(&self.handle.project, &label),
                )
            }
        })
    }
    unsafe fn insert_proofread(
        &self,
        index: Option<u32>,
        x: f64,
        y: f64,
        category_index: u32,
        text: LpStrSlice,
        out: *mut Option<ILpProofreadLabel>,
    ) -> HRESULT {
        self.handle.edit(Layer::Proofread, |page| {
            let label = match unsafe { new_label(x, y, category_index, text) } {
                Ok(label) => label,
                Err(hr) => return hr,
            };
            let labels = &mut page.proofread_labels;
            let index = index.map_or(labels.len(), |i| i as usize);
            if index > labels.len() {
                return E_BOUNDS;
            }
            let label = shared(ProofreadLabelData::new(label, None));
            labels.insert(index, label.clone());
            unsafe {
                write_optional_out(
                    out,
                    LpProofreadLabel::from_arc(&self.handle.project, &label),
                )
            }
        })
    }
}
impl ILpProofreadPage_Impl for LpProofreadPage_Impl {
    unsafe fn get_name(&self, out: *mut Option<ILpString>) -> HRESULT {
        unsafe { write_out(out, LpString::new(read(&self.handle.data).name.clone())) }
    }
    unsafe fn set_name(&self, name: LpStrSlice) -> HRESULT {
        let name = match unsafe { name.as_str() } {
            Ok(s) if !s.trim().is_empty() => s,
            Ok(_) => return E_INVALIDARG,
            Err(hr) => return hr,
        };
        let _project = read(&self.handle.project);
        name.clone_into(&mut write(&self.handle.data).name);
        S_OK
    }
    unsafe fn is_proofread_mode(&self) -> bool {
        read(&self.handle.project)
            .proofread_mode
            .load(Ordering::Acquire)
    }

    unsafe fn translation_label_count(&self) -> u32 {
        let _project = read(&self.handle.project);
        read(&self.handle.data).translation_labels.len() as u32
    }
    unsafe fn get_translation_label(
        &self,
        index: u32,
        out: *mut Option<ILpTranslationLabel>,
    ) -> HRESULT {
        if out.is_null() {
            return E_POINTER;
        }
        let _project = read(&self.handle.project);
        let page = read(&self.handle.data);
        let Some(label) = page.translation_labels.get(index as usize) else {
            return E_BOUNDS;
        };
        unsafe {
            write_out(
                out,
                LpTranslationLabel::from_arc(&self.handle.project, label),
            )
        }
    }
    unsafe fn add_translation_label(
        &self,
        x: f64,
        y: f64,
        category_index: u32,
        text: LpStrSlice,
        out: *mut Option<ILpTranslationLabel>,
    ) -> HRESULT {
        unsafe { self.insert_translation(None, x, y, category_index, text, out) }
    }
    unsafe fn insert_translation_label(
        &self,
        index: u32,
        x: f64,
        y: f64,
        category_index: u32,
        text: LpStrSlice,
        out: *mut Option<ILpTranslationLabel>,
    ) -> HRESULT {
        unsafe { self.insert_translation(Some(index), x, y, category_index, text, out) }
    }
    unsafe fn move_translation_label(&self, from: u32, to: u32) -> HRESULT {
        self.handle.edit(Layer::Translation, |page| {
            move_item(&mut page.translation_labels, from, to)
        })
    }

    unsafe fn proofread_label_count(&self) -> u32 {
        let _project = read(&self.handle.project);
        read(&self.handle.data).proofread_labels.len() as u32
    }
    unsafe fn get_proofread_label(
        &self,
        index: u32,
        out: *mut Option<ILpProofreadLabel>,
    ) -> HRESULT {
        if out.is_null() {
            return E_POINTER;
        }
        let _project = read(&self.handle.project);
        let page = read(&self.handle.data);
        let Some(label) = page.proofread_labels.get(index as usize) else {
            return E_BOUNDS;
        };
        unsafe { write_out(out, LpProofreadLabel::from_arc(&self.handle.project, label)) }
    }
    unsafe fn add_proofread_label(
        &self,
        x: f64,
        y: f64,
        category_index: u32,
        text: LpStrSlice,
        out: *mut Option<ILpProofreadLabel>,
    ) -> HRESULT {
        unsafe { self.insert_proofread(None, x, y, category_index, text, out) }
    }
    unsafe fn insert_proofread_label(
        &self,
        index: u32,
        x: f64,
        y: f64,
        category_index: u32,
        text: LpStrSlice,
        out: *mut Option<ILpProofreadLabel>,
    ) -> HRESULT {
        unsafe { self.insert_proofread(Some(index), x, y, category_index, text, out) }
    }
    unsafe fn move_proofread_label(&self, from: u32, to: u32) -> HRESULT {
        self.handle.edit(Layer::Proofread, |page| {
            move_item(&mut page.proofread_labels, from, to)
        })
    }

    unsafe fn remove_translation_label(&self, index: u32) -> HRESULT {
        self.handle.edit(Layer::Translation, |page| {
            if index as usize >= page.translation_labels.len() {
                return E_BOUNDS;
            }
            let removed = page.translation_labels.remove(index as usize);
            page.proofread_labels.retain(|label| {
                !read(label)
                    .origin
                    .as_ref()
                    .is_some_and(|origin| Arc::ptr_eq(origin, &removed))
            });
            S_OK
        })
    }
    unsafe fn clear_translation_labels(&self) -> HRESULT {
        self.handle.edit(Layer::Translation, |page| {
            page.translation_labels.clear();
            page.proofread_labels
                .retain(|label| read(label).origin.is_none());
            S_OK
        })
    }
    unsafe fn remove_proofread_label(&self, index: u32) -> HRESULT {
        self.handle.edit(Layer::Proofread, |page| {
            let index = index as usize;
            let Some(label) = page.proofread_labels.get(index) else {
                return E_BOUNDS;
            };
            let mut label = write(label);
            if label.origin.is_some() {
                label.deleted = true;
            } else {
                drop(label);
                page.proofread_labels.remove(index);
            }
            S_OK
        })
    }
    unsafe fn restore_proofread_label(&self, index: u32) -> HRESULT {
        self.handle.edit(Layer::Proofread, |page| {
            let Some(label) = page.proofread_labels.get(index as usize) else {
                return E_BOUNDS;
            };
            let mut label = write(label);
            if label.origin.is_none() {
                return E_INVALIDARG;
            }
            label.deleted = false;
            S_OK
        })
    }
    unsafe fn clear_proofread_labels(&self) -> HRESULT {
        self.handle.edit(Layer::Proofread, |page| {
            page.proofread_labels.retain(|label| {
                let mut label = write(label);
                let derived = label.origin.is_some();
                if derived {
                    label.deleted = true;
                }
                derived
            });
            S_OK
        })
    }
}

#[implement(ILpProofreadProject)]
pub(super) struct LpProofreadProject {
    data: Shared<ProofreadProjectData>,
}
impl LpProofreadProject {
    pub(super) fn from_data(data: ProofreadProjectData) -> ILpProofreadProject {
        Self { data: shared(data) }.into()
    }
}
impl ILpProjectBase_Impl for LpProofreadProject_Impl {
    unsafe fn get_comment(&self, out_comment: *mut Option<ILpString>) -> HRESULT {
        let comment = read(&self.data).comment.clone();
        unsafe { write_out(out_comment, LpString::new(comment)) }
    }

    unsafe fn set_comment(&self, comment: LpStrSlice) -> HRESULT {
        let s = match unsafe { comment.as_str() } {
            Ok(s) => s,
            Err(hr) => return hr,
        };
        let mut data = write(&self.data);
        data.comment.clear();
        data.comment.push_str(s);
        S_OK
    }

    unsafe fn category_count(&self) -> u32 {
        read(&self.data).categories.len() as u32
    }

    unsafe fn get_category(&self, index: u32, out_name: *mut Option<ILpString>) -> HRESULT {
        if out_name.is_null() {
            return E_POINTER;
        }
        let data = read(&self.data);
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
        let mut data = write(&self.data);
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
        let mut data = write(&self.data);
        let Some(slot) = data.categories.get_mut(index as usize) else {
            return E_BOUNDS;
        };
        *slot = normalized;
        S_OK
    }

    unsafe fn remove_category(&self, index: u32) -> HRESULT {
        let mut data = write(&self.data);
        let idx = index as usize;
        if idx >= data.categories.len() {
            return E_BOUNDS;
        }
        data.categories.remove(idx);

        for page in &data.pages {
            read(page).remap_categories(|category| {
                if category == index {
                    0
                } else if category > index {
                    category - 1
                } else {
                    category
                }
            });
        }
        S_OK
    }

    unsafe fn clear_categories(&self) -> HRESULT {
        let mut data = write(&self.data);
        data.categories.clear();
        for page in &data.pages {
            read(page).remap_categories(|_| 0);
        }
        S_OK
    }

    unsafe fn page_count(&self) -> u32 {
        read(&self.data).pages.len() as u32
    }

    unsafe fn rename_page(&self, index: u32, name: LpStrSlice) -> HRESULT {
        let s = match unsafe { name.as_str() } {
            Ok(s) => s,
            Err(hr) => return hr,
        };
        if s.trim().is_empty() {
            return E_INVALIDARG;
        }
        let data = read(&self.data);
        let Some(page_arc) = data.pages.get(index as usize) else {
            return E_BOUNDS;
        };
        let mut page = write(page_arc);
        page.name.clear();
        page.name.push_str(s);
        S_OK
    }

    unsafe fn remove_page(&self, index: u32) -> HRESULT {
        let mut data = write(&self.data);
        let idx = index as usize;
        if idx >= data.pages.len() {
            return E_BOUNDS;
        }
        data.pages.remove(idx);
        S_OK
    }

    unsafe fn move_page(&self, from_index: u32, to_index: u32) -> HRESULT {
        move_item(&mut write(&self.data).pages, from_index, to_index)
    }

    unsafe fn clear_pages(&self) -> HRESULT {
        let mut data = write(&self.data);
        data.pages.clear();
        S_OK
    }

    unsafe fn export_lp_text(&self, out_text: *mut Option<ILpString>) -> HRESULT {
        let text = {
            let data = write(&self.data);
            format::export_lp_text(&data)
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
            let data = write(&self.data);
            format::export_lp_text(&data)
        };
        match fs::write(Path::new(path_str), text.as_bytes()) {
            Ok(()) => S_OK,
            Err(_) => LP_E_IO,
        }
    }

    unsafe fn export_json(&self, out_json: *mut Option<ILpString>) -> HRESULT {
        let json_res = {
            let data = write(&self.data);
            format::to_json_string(&data)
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
            let data = write(&self.data);
            format::to_json_string(&data)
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

impl LpProofreadProject_Impl {
    unsafe fn insert(
        &self,
        index: Option<u32>,
        name: LpStrSlice,
        out: *mut Option<ILpProofreadPage>,
    ) -> HRESULT {
        let name = match unsafe { name.as_str() } {
            Ok(s) if !s.trim().is_empty() => s,
            Ok(_) => return E_INVALIDARG,
            Err(hr) => return hr,
        };
        let mut project = write(&self.data);
        let index = index.map_or(project.pages.len(), |i| i as usize);
        if index > project.pages.len() {
            return E_BOUNDS;
        }
        let page = shared(ProofreadPageData {
            name: name.into(),
            proofread_initialized: project.proofread_mode.load(Ordering::Acquire),
            ..Default::default()
        });
        project.pages.insert(index, page.clone());
        unsafe { write_optional_out(out, LpProofreadPage::from_arc(&self.data, &page)) }
    }
}
impl ILpProofreadProject_Impl for LpProofreadProject_Impl {
    unsafe fn is_proofread_mode(&self) -> bool {
        read(&self.data).proofread_mode.load(Ordering::Acquire)
    }
    unsafe fn enable_proofread_mode(&self) -> HRESULT {
        let project = write(&self.data);
        if !project.proofread_mode.load(Ordering::Acquire) {
            for page in &project.pages {
                write(page).initialize();
            }
            project.proofread_mode.store(true, Ordering::Release);
        }
        S_OK
    }
    unsafe fn get_page(&self, index: u32, out: *mut Option<ILpProofreadPage>) -> HRESULT {
        if out.is_null() {
            return E_POINTER;
        }
        let project = read(&self.data);
        let Some(page) = project.pages.get(index as usize) else {
            return E_BOUNDS;
        };
        unsafe { write_out(out, LpProofreadPage::from_arc(&self.data, page)) }
    }
    unsafe fn find_page_by_name(
        &self,
        name: LpStrSlice,
        out: *mut Option<ILpProofreadPage>,
    ) -> HRESULT {
        if out.is_null() {
            return E_POINTER;
        }
        let name = match unsafe { name.as_str() } {
            Ok(s) => s,
            Err(hr) => return hr,
        };
        let project = read(&self.data);
        let mut fallback = None;
        for page in &project.pages {
            let data = read(page);
            if data.name == name {
                return unsafe { write_out(out, LpProofreadPage::from_arc(&self.data, page)) };
            }
            if fallback.is_none() && data.name.eq_ignore_ascii_case(name) {
                fallback = Some(page);
            }
        }
        match fallback {
            Some(page) => unsafe { write_out(out, LpProofreadPage::from_arc(&self.data, page)) },
            None => E_NOT_FOUND,
        }
    }
    unsafe fn add_page(&self, name: LpStrSlice, out: *mut Option<ILpProofreadPage>) -> HRESULT {
        unsafe { self.insert(None, name, out) }
    }
    unsafe fn insert_page(
        &self,
        index: u32,
        name: LpStrSlice,
        out: *mut Option<ILpProofreadPage>,
    ) -> HRESULT {
        unsafe { self.insert(Some(index), name, out) }
    }

    unsafe fn get_name(&self, out_name: *mut Option<ILpString>) -> HRESULT {
        let name = read(&self.data).name.clone();
        unsafe { write_out(out_name, LpString::new(name)) }
    }

    unsafe fn set_name(&self, name: LpStrSlice) -> HRESULT {
        let name = match unsafe { name.as_str() } {
            Ok(s) => s,
            Err(hr) => return hr,
        };
        name.clone_into(&mut write(&self.data).name);
        S_OK
    }
}
