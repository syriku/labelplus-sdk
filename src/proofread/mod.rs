mod com;
pub mod ffi;
pub mod format;
pub mod interfaces;
pub mod model;

use crate::format::LpFormatError;
use com::LpProofreadProject;
pub use format::PROOFREAD_JSON_SCHEMA_VERSION;
pub use interfaces::{
    ILpProofreadLabel, ILpProofreadPage, ILpProofreadProject, ILpTranslationLabel,
};
use model::ProofreadProjectData;
use std::{fs, path::Path};
pub fn create_project() -> ILpProofreadProject {
    LpProofreadProject::from_data(ProofreadProjectData::default())
}

pub fn import_lp_text(input: &str) -> Result<ILpProofreadProject, LpFormatError> {
    let data = format::parse_lp_text(input)?;
    Ok(LpProofreadProject::from_data(data))
}

pub fn import_lp_file(path: impl AsRef<Path>) -> Result<ILpProofreadProject, std::io::Error> {
    let content = fs::read_to_string(path)?;
    format::parse_lp_text(&content)
        .map(LpProofreadProject::from_data)
        .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))
}

pub fn load_json(input: &str) -> Result<ILpProofreadProject, LpFormatError> {
    let data = format::from_json_str(input)?;
    Ok(LpProofreadProject::from_data(data))
}

pub fn load_json_file(path: impl AsRef<Path>) -> Result<ILpProofreadProject, std::io::Error> {
    let content = fs::read_to_string(path)?;
    format::from_json_str(&content)
        .map(LpProofreadProject::from_data)
        .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))
}
