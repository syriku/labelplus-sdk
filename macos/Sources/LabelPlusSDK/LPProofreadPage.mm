#import "LPInternal.h"

@implementation LPProofreadPage {
    lp_detail::ComPtr<ILpProofreadPage> _raw;
}

- (instancetype)initWithRawProofreadPage:(ILpProofreadPage *)raw {
    self = [super init];
    if (self == nil) {
        if (raw != nullptr) {
            raw->Release();
        }
        return nil;
    }
    _raw = lp_detail::ComPtr<ILpProofreadPage>(raw);
    return self;
}

- (NSString *)name {
    lp_detail::ComPtr<ILpString> name;
    if (FAILED(_raw->get_name(name.put()))) {
        return @"";
    }
    return lp_detail::NSStringFromLpString(name.get());
}

- (BOOL)isProofreadMode {
    return _raw->is_proofread_mode() ? YES : NO;
}

- (uint32_t)translationLabelCount {
    return _raw->translation_label_count();
}

- (uint32_t)proofreadLabelCount {
    return _raw->proofread_label_count();
}

- (BOOL)setName:(NSString *)name error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ScopedUtf8Slice utf8(name);
    if (!utf8.valid) {
        return LPCheckHResult(E_INVALIDARG, error);
    }
    return LPCheckHResult(_raw->set_name(utf8.slice), error);
}

- (nullable LPTranslationLabel *)translationLabelAtIndex:(uint32_t)index error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ComPtr<ILpTranslationLabel> label;
    if (!LPCheckHResult(_raw->get_translation_label(index, label.put()), error)) {
        return nil;
    }
    return [[LPTranslationLabel alloc] initWithRawTranslationLabel:label.detach()];
}

- (nullable LPTranslationLabel *)addTranslationLabelWithX:(double)x
                                                        y:(double)y
                                            categoryIndex:(uint32_t)categoryIndex
                                                     text:(NSString *)text
                                                    error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ScopedUtf8Slice utf8(text);
    if (!utf8.valid) {
        LPCheckHResult(E_INVALIDARG, error);
        return nil;
    }
    lp_detail::ComPtr<ILpTranslationLabel> label;
    if (!LPCheckHResult(_raw->add_translation_label(x, y, categoryIndex, utf8.slice, label.put()), error)) {
        return nil;
    }
    return [[LPTranslationLabel alloc] initWithRawTranslationLabel:label.detach()];
}

- (nullable LPTranslationLabel *)insertTranslationLabelAtIndex:(uint32_t)index
                                                             x:(double)x
                                                             y:(double)y
                                                 categoryIndex:(uint32_t)categoryIndex
                                                          text:(NSString *)text
                                                         error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ScopedUtf8Slice utf8(text);
    if (!utf8.valid) {
        LPCheckHResult(E_INVALIDARG, error);
        return nil;
    }
    lp_detail::ComPtr<ILpTranslationLabel> label;
    if (!LPCheckHResult(
            _raw->insert_translation_label(index, x, y, categoryIndex, utf8.slice, label.put()),
            error)) {
        return nil;
    }
    return [[LPTranslationLabel alloc] initWithRawTranslationLabel:label.detach()];
}

- (BOOL)removeTranslationLabelAtIndex:(uint32_t)index error:(NSError * _Nullable * _Nullable)error {
    return LPCheckHResult(_raw->remove_translation_label(index), error);
}

- (BOOL)moveTranslationLabelFromIndex:(uint32_t)fromIndex
                              toIndex:(uint32_t)toIndex
                                error:(NSError * _Nullable * _Nullable)error {
    return LPCheckHResult(_raw->move_translation_label(fromIndex, toIndex), error);
}

- (BOOL)clearTranslationLabelsAndReturnError:(NSError * _Nullable * _Nullable)error {
    return LPCheckHResult(_raw->clear_translation_labels(), error);
}

- (nullable LPProofreadLabel *)proofreadLabelAtIndex:(uint32_t)index error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ComPtr<ILpProofreadLabel> label;
    if (!LPCheckHResult(_raw->get_proofread_label(index, label.put()), error)) {
        return nil;
    }
    return [[LPProofreadLabel alloc] initWithRawProofreadLabel:label.detach()];
}

- (nullable LPProofreadLabel *)addProofreadLabelWithX:(double)x
                                                    y:(double)y
                                        categoryIndex:(uint32_t)categoryIndex
                                                 text:(NSString *)text
                                                error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ScopedUtf8Slice utf8(text);
    if (!utf8.valid) {
        LPCheckHResult(E_INVALIDARG, error);
        return nil;
    }
    lp_detail::ComPtr<ILpProofreadLabel> label;
    if (!LPCheckHResult(_raw->add_proofread_label(x, y, categoryIndex, utf8.slice, label.put()), error)) {
        return nil;
    }
    return [[LPProofreadLabel alloc] initWithRawProofreadLabel:label.detach()];
}

- (nullable LPProofreadLabel *)insertProofreadLabelAtIndex:(uint32_t)index
                                                         x:(double)x
                                                         y:(double)y
                                             categoryIndex:(uint32_t)categoryIndex
                                                      text:(NSString *)text
                                                     error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ScopedUtf8Slice utf8(text);
    if (!utf8.valid) {
        LPCheckHResult(E_INVALIDARG, error);
        return nil;
    }
    lp_detail::ComPtr<ILpProofreadLabel> label;
    if (!LPCheckHResult(
            _raw->insert_proofread_label(index, x, y, categoryIndex, utf8.slice, label.put()),
            error)) {
        return nil;
    }
    return [[LPProofreadLabel alloc] initWithRawProofreadLabel:label.detach()];
}

- (BOOL)removeProofreadLabelAtIndex:(uint32_t)index error:(NSError * _Nullable * _Nullable)error {
    return LPCheckHResult(_raw->remove_proofread_label(index), error);
}

- (BOOL)restoreProofreadLabelAtIndex:(uint32_t)index error:(NSError * _Nullable * _Nullable)error {
    return LPCheckHResult(_raw->restore_proofread_label(index), error);
}

- (BOOL)moveProofreadLabelFromIndex:(uint32_t)fromIndex
                            toIndex:(uint32_t)toIndex
                              error:(NSError * _Nullable * _Nullable)error {
    return LPCheckHResult(_raw->move_proofread_label(fromIndex, toIndex), error);
}

- (BOOL)clearProofreadLabelsAndReturnError:(NSError * _Nullable * _Nullable)error {
    return LPCheckHResult(_raw->clear_proofread_labels(), error);
}

@end
