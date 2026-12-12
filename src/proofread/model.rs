use crate::model::ProjectData;
use serde::{Deserialize, Serialize};
use std::sync::{Arc, RwLock, RwLockReadGuard, RwLockWriteGuard, atomic::AtomicBool};

pub type Shared<T> = Arc<RwLock<T>>;

pub(super) fn shared<T>(value: T) -> Shared<T> {
    Arc::new(RwLock::new(value))
}
pub(super) fn read<T>(data: &RwLock<T>) -> RwLockReadGuard<'_, T> {
    data.read().unwrap_or_else(|e| e.into_inner())
}
pub(super) fn write<T>(data: &RwLock<T>) -> RwLockWriteGuard<'_, T> {
    data.write().unwrap_or_else(|e| e.into_inner())
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TranslationLabelData {
    pub x: f64,
    pub y: f64,
    pub category_index: u32,
    pub text: String,
}

#[derive(Debug)]
pub struct ProofreadLabelData {
    pub label: TranslationLabelData,
    pub proofread_confirmed: bool,
    pub deleted: bool,
    pub origin: Option<Shared<TranslationLabelData>>,
}
impl ProofreadLabelData {
    pub(super) fn new(
        label: TranslationLabelData,
        origin: Option<Shared<TranslationLabelData>>,
    ) -> Self {
        Self {
            label,
            origin,
            proofread_confirmed: false,
            deleted: false,
        }
    }
}

#[derive(Debug, Default)]
pub struct ProofreadPageData {
    pub name: String,
    pub translation_labels: Vec<Shared<TranslationLabelData>>,
    pub proofread_labels: Vec<Shared<ProofreadLabelData>>,
    pub proofread_initialized: bool,
}

impl ProofreadPageData {
    pub(super) fn initialize(&mut self) {
        if self.proofread_initialized {
            return;
        }
        self.proofread_labels = self
            .translation_labels
            .iter()
            .map(|origin| {
                shared(ProofreadLabelData::new(
                    read(origin).clone(),
                    Some(origin.clone()),
                ))
            })
            .collect();
        self.proofread_initialized = true;
    }
    pub(super) fn remap_categories(&self, remap: impl Fn(u32) -> u32) {
        for label in &self.translation_labels {
            let mut label = write(label);
            label.category_index = remap(label.category_index);
        }
        for label in &self.proofread_labels {
            let mut label = write(label);
            label.label.category_index = remap(label.label.category_index);
        }
    }
}

#[derive(Debug)]
pub struct ProofreadProjectData {
    pub name: String,
    pub lp_version: (u32, u32),
    pub categories: Vec<String>,
    pub comment: String,
    pub pages: Vec<Shared<ProofreadPageData>>,
    pub proofread_mode: Arc<AtomicBool>,
}
impl Default for ProofreadProjectData {
    fn default() -> Self {
        let legacy = ProjectData::new();
        Self {
            name: String::new(),
            lp_version: legacy.lp_version,
            categories: legacy.categories,
            comment: legacy.comment,
            pages: Vec::new(),
            proofread_mode: Arc::default(),
        }
    }
}
