use windows_core::HRESULT;

pub const S_OK: HRESULT = HRESULT(0x0000_0000_u32 as i32);
pub const E_FAIL: HRESULT = HRESULT(0x8000_4005_u32 as i32);
pub const E_POINTER: HRESULT = HRESULT(0x8000_4003_u32 as i32);
pub const E_INVALIDARG: HRESULT = HRESULT(0x8007_0057_u32 as i32);
pub const E_BOUNDS: HRESULT = HRESULT(0x8000_000B_u32 as i32);
pub const E_NOT_FOUND: HRESULT = HRESULT(0x8007_0490_u32 as i32);
pub const LP_E_FORMAT: HRESULT = HRESULT(0x8004_1001_u32 as i32);
pub const LP_E_IO: HRESULT = HRESULT(0x8004_1002_u32 as i32);

pub const LP_E_PROOFREAD_MODE_ACTIVE: HRESULT = HRESULT(0x8004_1003_u32 as i32);
pub const LP_E_PROOFREAD_MODE_INACTIVE: HRESULT = HRESULT(0x8004_1004_u32 as i32);

#[inline]
pub(crate) unsafe fn write_out<T>(out: *mut Option<T>, value: T) -> HRESULT {
    if out.is_null() {
        return E_POINTER;
    }
    // 避免对未初始化的 COM 输出指针执行 Drop
    unsafe {
        out.write(Some(value));
    }
    S_OK
}

#[inline]
pub(crate) unsafe fn write_optional_out<T>(out: *mut Option<T>, value: T) -> HRESULT {
    if !out.is_null() {
        unsafe {
            out.write(Some(value));
        }
    }
    S_OK
}
