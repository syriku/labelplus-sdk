#import "LPInternal.h"

@implementation LPProofreadLabel {
    lp_detail::ComPtr<ILpProofreadLabel> _raw;
}

- (instancetype)initWithRawProofreadLabel:(ILpProofreadLabel *)raw {
    self = [super init];
    if (self == nil) {
        if (raw != nullptr) {
            raw->Release();
        }
        return nil;
    }
    _raw = lp_detail::ComPtr<ILpProofreadLabel>(raw);
    return self;
}

- (double)x {
    return _raw->get_x();
}

- (double)y {
    return _raw->get_y();
}

- (uint32_t)categoryIndex {
    return _raw->get_category_index();
}

- (NSString *)text {
    lp_detail::ComPtr<ILpString> text;
    if (FAILED(_raw->get_text(text.put()))) {
        return @"";
    }
    return lp_detail::NSStringFromLpString(text.get());
}

- (BOOL)isProofreadConfirmed {
    return _raw->is_proofread_confirmed() ? YES : NO;
}

- (BOOL)setPositionWithX:(double)x y:(double)y error:(NSError * _Nullable * _Nullable)error {
    return LPCheckHResult(_raw->set_position(x, y), error);
}

- (BOOL)setCategoryIndex:(uint32_t)categoryIndex error:(NSError * _Nullable * _Nullable)error {
    return LPCheckHResult(_raw->set_category_index(categoryIndex), error);
}

- (BOOL)setText:(NSString *)text error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ScopedUtf8Slice utf8(text);
    if (!utf8.valid) {
        return LPCheckHResult(E_INVALIDARG, error);
    }
    return LPCheckHResult(_raw->set_text(utf8.slice), error);
}

- (BOOL)setProofreadConfirmed:(BOOL)confirmed error:(NSError * _Nullable * _Nullable)error {
    return LPCheckHResult(_raw->set_proofread_confirmed(confirmed ? true : false), error);
}

- (BOOL)isDeleted {
    return _raw->is_deleted() ? YES : NO;
}

- (BOOL)isAdded {
    return _raw->is_added() ? YES : NO;
}

- (nullable LPTranslationLabel *)originTranslationLabelAndReturnError:(NSError * _Nullable * _Nullable)error {
    lp_detail::ComPtr<ILpTranslationLabel> origin;
    if (!LPCheckHResult(_raw->get_origin_translation_label(origin.put()), error)) {
        return nil;
    }
    return [[LPTranslationLabel alloc] initWithRawTranslationLabel:origin.detach()];
}

@end
