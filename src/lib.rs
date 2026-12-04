pub mod com;
pub mod error;
pub mod ffi;
pub mod format;
pub mod interfaces;
pub mod model;
pub mod string;
#[cfg(not(windows))]
mod win_stubs;

pub use com::{create_project, import_lp_file, import_lp_text, load_json, load_json_file};
pub use error::{E_BOUNDS, E_FAIL, E_INVALIDARG, E_NOT_FOUND, E_POINTER, LP_E_FORMAT, LP_E_IO, S_OK};
pub use ffi::{
    lp_project_create, lp_project_import_lp_file, lp_project_import_lp_text, lp_project_load_json,
    lp_project_load_json_file, lp_string_create,
};
pub use format::LpFormatError;
pub use interfaces::{ILpLabel, ILpPage, ILpProject};
pub use string::{ILpString, LpStrSlice};
