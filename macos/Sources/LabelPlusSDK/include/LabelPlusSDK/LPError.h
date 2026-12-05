#import <Foundation/Foundation.h>

#ifndef NS_SWIFT_SENDABLE
#  if defined(__has_attribute) && __has_attribute(swift_attr)
#    define NS_SWIFT_SENDABLE __attribute__((swift_attr("@Sendable")))
#  else
#    define NS_SWIFT_SENDABLE
#  endif
#endif

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSErrorDomain const LPErrorDomain;
FOUNDATION_EXPORT NSErrorUserInfoKey const LPErrorHResultKey;

typedef NS_ERROR_ENUM(LPErrorDomain, LPErrorCode) {
    LPErrorUnknown = 1,
    LPErrorInvalidArgument = 2,
    LPErrorOutOfBounds = 3,
    LPErrorNotFound = 4,
    LPErrorFormat = 5,
    LPErrorIO NS_SWIFT_NAME(io) = 6,
    LPErrorNullPointer = 7,
    LPErrorFailed = 8,
    LPErrorProofreadModeActive = 9,
    LPErrorProofreadModeInactive = 10,
};

NS_ASSUME_NONNULL_END
