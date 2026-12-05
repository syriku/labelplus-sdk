#ifndef LP_INTERNAL_H
#define LP_INTERNAL_H

#import <Foundation/Foundation.h>
#import <LabelPlusSDK/LPError.h>
#import <LabelPlusSDK/LPLabel.h>
#import <LabelPlusSDK/LPPage.h>
#import <LabelPlusSDK/LPTranslationLabel.h>
#import <LabelPlusSDK/LPProofreadLabel.h>
#import <LabelPlusSDK/LPProofreadPage.h>

#include <labelplus_sdk.h>

NS_ASSUME_NONNULL_BEGIN

namespace lp_detail {

template <typename T>
class ComPtr {
public:
    ComPtr() noexcept : ptr_(nullptr) {}
    explicit ComPtr(T * _Nullable ptr) noexcept : ptr_(ptr) {}
    ~ComPtr() { reset(); }

    ComPtr(const ComPtr &other) noexcept : ptr_(other.ptr_) {
        if (ptr_ != nullptr) {
            ptr_->AddRef();
        }
    }

    ComPtr &operator=(const ComPtr &other) noexcept {
        if (this != &other) {
            reset();
            ptr_ = other.ptr_;
            if (ptr_ != nullptr) {
                ptr_->AddRef();
            }
        }
        return *this;
    }

    ComPtr(ComPtr &&other) noexcept : ptr_(other.ptr_) {
        other.ptr_ = nullptr;
    }

    ComPtr &operator=(ComPtr &&other) noexcept {
        if (this != &other) {
            reset();
            ptr_ = other.ptr_;
            other.ptr_ = nullptr;
        }
        return *this;
    }

    void reset() noexcept {
        if (ptr_ != nullptr) {
            ptr_->Release();
            ptr_ = nullptr;
        }
    }

    T * _Nullable get() const noexcept { return ptr_; }
    T * _Nullable operator->() const noexcept { return ptr_; }
    explicit operator bool() const noexcept { return ptr_ != nullptr; }

    T * _Nullable * _Nonnull put() noexcept {
        reset();
        return &ptr_;
    }

    T * _Nullable detach() noexcept {
        T *raw = ptr_;
        ptr_ = nullptr;
        return raw;
    }

private:
    T * _Nullable ptr_;
};

struct ScopedUtf8Slice {
    NSData * _Nullable data;
    LpStrSlice slice;
    bool valid;

    explicit ScopedUtf8Slice(NSString * _Nullable string)
        : data(nil), slice{nullptr, 0}, valid(true) {
        if (string == nil || string.length == 0) {
            return;
        }
        data = [string dataUsingEncoding:NSUTF8StringEncoding];
        if (data == nil) {
            valid = false;
            return;
        }
        if (data.length > 0) {
            slice = LpStrSlice{
                static_cast<const uint8_t *>(data.bytes),
                static_cast<size_t>(data.length),
            };
        }
    }

    ScopedUtf8Slice(const ScopedUtf8Slice &) = delete;
    ScopedUtf8Slice &operator=(const ScopedUtf8Slice &) = delete;
};

inline NSString *NSStringFromLpString(ILpString * _Nullable raw) {
    if (raw == nullptr) {
        return @"";
    }
    const uint8_t *ptr = nullptr;
    size_t len = 0;
    if (FAILED(raw->as_bytes(&ptr, &len)) || ptr == nullptr || len == 0) {
        return @"";
    }
    NSString *result = [[NSString alloc] initWithBytes:ptr
                                                length:static_cast<NSUInteger>(len)
                                              encoding:NSUTF8StringEncoding];
    return result != nil ? result : @"";
}

}

NSError *LPErrorFromHResult(HRESULT hr);

static inline BOOL LPCheckHResult(HRESULT hr, NSError * _Nullable * _Nullable outError) {
    if (SUCCEEDED(hr)) {
        return YES;
    }
    if (outError != nullptr) {
        *outError = LPErrorFromHResult(hr);
    }
    return NO;
}

@interface LPLabel (LPInternal)
- (instancetype)initWithRawLabel:(ILpLabel *)raw;
@end

@interface LPPage (LPInternal)
- (instancetype)initWithRawPage:(ILpPage *)raw;
@end

@interface LPTranslationLabel (LPInternal)
- (instancetype)initWithRawTranslationLabel:(ILpTranslationLabel *)raw;
@end

@interface LPProofreadLabel (LPInternal)
- (instancetype)initWithRawProofreadLabel:(ILpProofreadLabel *)raw;
@end

@interface LPProofreadPage (LPInternal)
- (instancetype)initWithRawProofreadPage:(ILpProofreadPage *)raw;
@end

NS_ASSUME_NONNULL_END

#endif
