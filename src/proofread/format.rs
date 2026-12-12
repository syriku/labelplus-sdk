use super::model::*;
use crate::format::{LpFormatError, lp_text};
use crate::model::{DEFAULT_LP_VERSION, LabelData, PageData, ProjectData};
use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::sync::{
    Arc,
    atomic::{AtomicBool, Ordering},
};

pub const PROOFREAD_JSON_SCHEMA_VERSION: u32 = 2;

#[derive(Deserialize)]
struct Version {
    schema_version: u32,
}

#[derive(Serialize, Deserialize)]
struct JsonProject {
    schema_version: u32,
    #[serde(default)]
    name: String,
    #[serde(default = "default_lp_version")]
    lp_version: (u32, u32),
    #[serde(default)]
    categories: Vec<String>,
    #[serde(default)]
    comment: String,
    #[serde(default)]
    proofread_mode: bool,
    #[serde(default)]
    pages: Vec<JsonPage>,
}
fn default_lp_version() -> (u32, u32) {
    DEFAULT_LP_VERSION
}

#[derive(Serialize, Deserialize)]
struct JsonPage {
    name: String,
    #[serde(default)]
    proofread_initialized: bool,
    #[serde(default)]
    translation_labels: Vec<TranslationLabelData>,
    #[serde(default)]
    proofread_labels: Vec<JsonProofreadLabel>,
}
#[derive(Serialize, Deserialize)]
struct JsonProofreadLabel {
    #[serde(flatten)]
    label: TranslationLabelData,
    #[serde(default)]
    proofread_confirmed: bool,
    #[serde(default)]
    deleted: bool,
    origin_translation_index: Option<usize>,
}

fn validate(label: &TranslationLabelData) -> Result<(), LpFormatError> {
    if label.x.is_finite() && label.y.is_finite() {
        Ok(())
    } else {
        Err(LpFormatError::InvalidBody(
            "non-finite label position".into(),
        ))
    }
}

pub fn from_json_str(input: &str) -> Result<ProofreadProjectData, LpFormatError> {
    let input = input.strip_prefix('\u{feff}').unwrap_or(input);
    let version: Version = serde_json::from_str(input)?;
    if version.schema_version != PROOFREAD_JSON_SCHEMA_VERSION {
        return Err(LpFormatError::UnsupportedSchemaVersion(
            version.schema_version,
        ));
    }
    let doc: JsonProject =
        serde_json::from_str(input).map_err(|e| LpFormatError::InvalidBody(e.to_string()))?;
    let mut pages = Vec::with_capacity(doc.pages.len());
    for entry in doc.pages {
        for label in &entry.translation_labels {
            validate(label)?;
        }
        let mut page = ProofreadPageData {
            name: entry.name,
            proofread_initialized: entry.proofread_initialized,
            translation_labels: entry.translation_labels.into_iter().map(shared).collect(),
            proofread_labels: Vec::with_capacity(entry.proofread_labels.len()),
        };
        let mut used = HashSet::new();
        for item in entry.proofread_labels {
            validate(&item.label)?;
            let origin = match item.origin_translation_index {
                Some(i) if i < page.translation_labels.len() && used.insert(i) => {
                    Some(page.translation_labels[i].clone())
                }
                Some(_) => {
                    return Err(LpFormatError::InvalidBody(
                        "invalid or duplicate translation origin".into(),
                    ));
                }
                None if item.deleted => {
                    return Err(LpFormatError::InvalidBody(
                        "added label cannot be soft-deleted".into(),
                    ));
                }
                None => None,
            };
            page.proofread_labels.push(shared(ProofreadLabelData {
                label: item.label,
                proofread_confirmed: item.proofread_confirmed,
                deleted: item.deleted,
                origin,
            }));
        }
        if doc.proofread_mode && page.proofread_labels.is_empty() {
            page.initialize();
        }
        pages.push(shared(page));
    }
    Ok(ProofreadProjectData {
        name: doc.name,
        lp_version: doc.lp_version,
        categories: doc.categories,
        comment: doc.comment,
        proofread_mode: Arc::new(AtomicBool::new(doc.proofread_mode)),
        pages,
    })
}

pub fn to_json_string(project: &ProofreadProjectData) -> Result<String, LpFormatError> {
    let mut pages = Vec::with_capacity(project.pages.len());
    for page in &project.pages {
        let page = read(page);
        let mut labels = Vec::with_capacity(page.proofread_labels.len());
        for label in &page.proofread_labels {
            let label = read(label);
            let index = label
                .origin
                .as_ref()
                .map(|origin| {
                    page.translation_labels
                        .iter()
                        .position(|translation| Arc::ptr_eq(translation, origin))
                        .ok_or_else(|| {
                            LpFormatError::InvalidBody(
                                "translation origin missing from page".into(),
                            )
                        })
                })
                .transpose()?;
            labels.push(JsonProofreadLabel {
                label: label.label.clone(),
                proofread_confirmed: label.proofread_confirmed,
                deleted: label.deleted,
                origin_translation_index: index,
            });
        }
        pages.push(JsonPage {
            name: page.name.clone(),
            proofread_initialized: page.proofread_initialized,
            translation_labels: page
                .translation_labels
                .iter()
                .map(|item| read(item).clone())
                .collect(),
            proofread_labels: labels,
        });
    }
    Ok(serde_json::to_string_pretty(&JsonProject {
        schema_version: PROOFREAD_JSON_SCHEMA_VERSION,
        name: project.name.clone(),
        lp_version: project.lp_version,
        categories: project.categories.clone(),
        comment: project.comment.clone(),
        proofread_mode: project.proofread_mode.load(Ordering::Acquire),
        pages,
    })?)
}

pub fn parse_lp_text(input: &str) -> Result<ProofreadProjectData, LpFormatError> {
    let legacy = lp_text::parse_lp_text(input)?;
    let pages = legacy
        .pages
        .iter()
        .map(|page| {
            let page = read(page);
            let translation_labels = page
                .labels
                .iter()
                .map(|label| {
                    let label = read(label);
                    shared(TranslationLabelData {
                        x: label.x,
                        y: label.y,
                        category_index: label.category_index,
                        text: label.translation.clone(),
                    })
                })
                .collect();
            shared(ProofreadPageData {
                name: page.name.clone(),
                translation_labels,
                ..Default::default()
            })
        })
        .collect();
    Ok(ProofreadProjectData {
        name: String::new(),
        lp_version: legacy.lp_version,
        categories: legacy.categories,
        comment: legacy.comment,
        pages,
        proofread_mode: Arc::default(),
    })
}

pub fn export_lp_text(project: &ProofreadProjectData) -> String {
    let proofread = project.proofread_mode.load(Ordering::Acquire);
    let legacy_label = |label: &TranslationLabelData| {
        shared(LabelData::new(
            label.x,
            label.y,
            label.category_index,
            &label.text,
        ))
    };
    let pages = project
        .pages
        .iter()
        .map(|page| {
            let page = read(page);
            let labels = if proofread {
                page.proofread_labels
                    .iter()
                    .filter_map(|label| {
                        let label = read(label);
                        (!label.deleted).then(|| legacy_label(&label.label))
                    })
                    .collect()
            } else {
                page.translation_labels
                    .iter()
                    .map(|label| legacy_label(&read(label)))
                    .collect()
            };
            shared(PageData {
                name: page.name.clone(),
                labels,
            })
        })
        .collect();
    lp_text::export_lp_text(&ProjectData {
        lp_version: project.lp_version,
        categories: project.categories.clone(),
        comment: project.comment.clone(),
        pages,
    })
}
