//! Compatibility symbols required when linking the SDK on non-Windows targets.
use windows_core::GUID;

/// SDK operations return their HRESULT directly. A request for Win32 thread
/// error state therefore reports ERROR_CALL_NOT_IMPLEMENTED.
#[unsafe(no_mangle)]
pub extern "system" fn GetLastError() -> u32 {
    120
}

#[unsafe(no_mangle)]
pub unsafe extern "system" fn UuidCreate(uuid: *mut GUID) -> i32 {
    if uuid.is_null() {
        return 87; // ERROR_INVALID_PARAMETER
    }
    let mut bytes = [0; 16];
    if getrandom::fill(&mut bytes).is_err() {
        return 1726; // RPC_S_CALL_FAILED
    }
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    unsafe { uuid.write(GUID::from_u128(u128::from_be_bytes(bytes))) };
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn creates_version_four_guids_through_windows_core() {
        let first = GUID::new().unwrap();
        assert_ne!(first, GUID::new().unwrap());
        assert_eq!(first.data3 >> 12, 4);
        assert_eq!(first.data4[0] >> 6, 2);
        assert_ne!(unsafe { UuidCreate(core::ptr::null_mut()) }, 0);
    }

    #[test]
    fn unsupported_thread_error_is_a_failure() {
        assert_eq!(windows_core::WIN32_ERROR::from_thread().0, 120);
    }
}
