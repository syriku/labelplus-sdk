pub mod com;
pub mod error;
pub mod ffi;
pub mod format;
pub mod interfaces;
pub mod model;
pub mod proofread;
pub mod string;
#[cfg(not(windows))]
mod win_stubs;

pub use com::{create_project, import_lp_file, import_lp_text, load_json, load_json_file};
pub use error::{
    E_BOUNDS, E_FAIL, E_INVALIDARG, E_NOT_FOUND, E_POINTER, LP_E_FORMAT, LP_E_IO,
    LP_E_PROOFREAD_MODE_ACTIVE, LP_E_PROOFREAD_MODE_INACTIVE, S_OK,
};
pub use ffi::{
    lp_project_create, lp_project_import_lp_file, lp_project_import_lp_text, lp_project_load_json,
    lp_project_load_json_file, lp_string_create,
};
pub use format::LpFormatError;
pub use interfaces::{ILpLabel, ILpLabelBase, ILpPage, ILpProject, ILpProjectBase};
pub use string::{ILpString, LpStrSlice};

pub use proofread::ffi::*;
pub use proofread::{
    ILpProofreadLabel, ILpProofreadPage, ILpProofreadProject, ILpTranslationLabel,
    PROOFREAD_JSON_SCHEMA_VERSION, create_project as create_proofread_project,
    import_lp_file as import_proofread_lp_file, import_lp_text as import_proofread_lp_text,
    load_json as load_proofread_json, load_json_file as load_proofread_json_file,
};
