#import "LPInternal.h"

NSErrorDomain const LPErrorDomain = @"com.labelplusplus.sdk.error";
NSErrorUserInfoKey const LPErrorHResultKey = @"LPErrorHResult";

NSError *LPErrorFromHResult(HRESULT hr) {
    LPErrorCode code = LPErrorUnknown;
    NSString *description = @"Unknown LabelPlus SDK error.";
    switch (hr) {
        case E_INVALIDARG:
            code = LPErrorInvalidArgument;
            description = @"Invalid argument.";
            break;
        case E_BOUNDS:
            code = LPErrorOutOfBounds;
            description = @"Index out of bounds.";
            break;
        case E_NOT_FOUND:
            code = LPErrorNotFound;
            description = @"Requested item was not found.";
            break;
        case LP_E_FORMAT:
            code = LPErrorFormat;
            description = @"Invalid LabelPlus or JSON format.";
            break;
        case LP_E_IO:
            code = LPErrorIO;
            description = @"I/O error while reading or writing file.";
            break;
        case E_POINTER:
            code = LPErrorNullPointer;
            description = @"Unexpected null pointer.";
            break;
        case E_FAIL:
            code = LPErrorFailed;
            description = @"Operation failed.";
            break;
        case LP_E_PROOFREAD_MODE_ACTIVE:
            code = LPErrorProofreadModeActive;
            description = @"Translation edits are locked in proofread mode.";
            break;
        case LP_E_PROOFREAD_MODE_INACTIVE:
            code = LPErrorProofreadModeInactive;
            description = @"Enable proofread mode before editing proofread labels.";
            break;
        default:
            break;
    }

    return [NSError errorWithDomain:LPErrorDomain
                               code:code
                           userInfo:@{
                               NSLocalizedDescriptionKey: description,
                               LPErrorHResultKey: @(static_cast<int32_t>(hr)),
                           }];
}
