#import "LPInternal.h"

@implementation LPTranslationLabel {
    lp_detail::ComPtr<ILpTranslationLabel> _raw;
}

- (instancetype)initWithRawTranslationLabel:(ILpTranslationLabel *)raw {
    self = [super init];
    if (self == nil) {
        if (raw != nullptr) {
            raw->Release();
        }
        return nil;
    }
    _raw = lp_detail::ComPtr<ILpTranslationLabel>(raw);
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

@end
