#import <LabelPlusSDK/LPProofreadProject.h>
#import "LPInternal.h"

@implementation LPProofreadProject {
    lp_detail::ComPtr<ILpProofreadProject> _raw;
}

- (instancetype)init {
    self = [super init];
    if (self == nil) {
        return nil;
    }
    HRESULT hr = lp_proofread_project_create(_raw.put());
    if (FAILED(hr) || !_raw) {
        return nil;
    }
    return self;
}

- (nullable instancetype)initWithLPText:(NSString *)text
                                  error:(NSError * _Nullable * _Nullable)error {
    self = [super init];
    if (self == nil) {
        return nil;
    }
    lp_detail::ScopedUtf8Slice utf8(text);
    if (!utf8.valid) {
        LPCheckHResult(E_INVALIDARG, error);
        return nil;
    }
    if (!LPCheckHResult(lp_proofread_project_import_lp_text(utf8.slice, _raw.put()), error)) {
        return nil;
    }
    return self;
}

- (nullable instancetype)initWithLPFileAtPath:(NSString *)path
                                        error:(NSError * _Nullable * _Nullable)error {
    self = [super init];
    if (self == nil) {
        return nil;
    }
    lp_detail::ScopedUtf8Slice utf8(path);
    if (!utf8.valid) {
        LPCheckHResult(E_INVALIDARG, error);
        return nil;
    }
    if (!LPCheckHResult(lp_proofread_project_import_lp_file(utf8.slice, _raw.put()), error)) {
        return nil;
    }
    return self;
}

- (nullable instancetype)initWithJSON:(NSString *)jsonText
                                error:(NSError * _Nullable * _Nullable)error {
    self = [super init];
    if (self == nil) {
        return nil;
    }
    lp_detail::ScopedUtf8Slice utf8(jsonText);
    if (!utf8.valid) {
        LPCheckHResult(E_INVALIDARG, error);
        return nil;
    }
    if (!LPCheckHResult(lp_proofread_project_load_json(utf8.slice, _raw.put()), error)) {
        return nil;
    }
    return self;
}

- (nullable instancetype)initWithJSONFileAtPath:(NSString *)path
                                          error:(NSError * _Nullable * _Nullable)error {
    self = [super init];
    if (self == nil) {
        return nil;
    }
    lp_detail::ScopedUtf8Slice utf8(path);
    if (!utf8.valid) {
        LPCheckHResult(E_INVALIDARG, error);
        return nil;
    }
    if (!LPCheckHResult(lp_proofread_project_load_json_file(utf8.slice, _raw.put()), error)) {
        return nil;
    }
    return self;
}

- (BOOL)isProofreadMode {
    return _raw->is_proofread_mode() ? YES : NO;
}

- (BOOL)enableProofreadModeAndReturnError:(NSError * _Nullable * _Nullable)error {
    return LPCheckHResult(_raw->enable_proofread_mode(), error);
}

- (NSString *)name {
    lp_detail::ComPtr<ILpString> name;
    if (FAILED(_raw->get_name(name.put()))) {
        return @"";
    }
    return lp_detail::NSStringFromLpString(name.get());
}

- (NSString *)comment {
    lp_detail::ComPtr<ILpString> comment;
    if (FAILED(_raw->get_comment(comment.put()))) {
        return @"";
    }
    return lp_detail::NSStringFromLpString(comment.get());
}

- (uint32_t)categoryCount {
    return _raw->category_count();
}

- (uint32_t)pageCount {
    return _raw->page_count();
}

- (BOOL)setName:(NSString *)name error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ScopedUtf8Slice utf8(name);
    if (!utf8.valid) {
        return LPCheckHResult(E_INVALIDARG, error);
    }
    return LPCheckHResult(_raw->set_name(utf8.slice), error);
}

- (BOOL)setComment:(NSString *)comment error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ScopedUtf8Slice utf8(comment);
    if (!utf8.valid) {
        return LPCheckHResult(E_INVALIDARG, error);
    }
    return LPCheckHResult(_raw->set_comment(utf8.slice), error);
}

- (nullable NSString *)categoryAtIndex:(uint32_t)index error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ComPtr<ILpString> name;
    if (!LPCheckHResult(_raw->get_category(index, name.put()), error)) {
        return nil;
    }
    return lp_detail::NSStringFromLpString(name.get());
}

- (nullable NSNumber *)addCategoryWithName:(NSString *)name
                                     error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ScopedUtf8Slice utf8(name);
    if (!utf8.valid) {
        LPCheckHResult(E_INVALIDARG, error);
        return nil;
    }
    uint32_t index = 0;
    if (!LPCheckHResult(_raw->add_category(utf8.slice, &index), error)) {
        return nil;
    }
    return @(index);
}

- (BOOL)renameCategoryAtIndex:(uint32_t)index
                       toName:(NSString *)name
                        error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ScopedUtf8Slice utf8(name);
    if (!utf8.valid) {
        return LPCheckHResult(E_INVALIDARG, error);
    }
    return LPCheckHResult(_raw->rename_category(index, utf8.slice), error);
}

- (BOOL)removeCategoryAtIndex:(uint32_t)index error:(NSError * _Nullable * _Nullable)error {
    return LPCheckHResult(_raw->remove_category(index), error);
}

- (BOOL)clearCategoriesAndReturnError:(NSError * _Nullable * _Nullable)error {
    return LPCheckHResult(_raw->clear_categories(), error);
}

- (nullable LPProofreadPage *)pageAtIndex:(uint32_t)index error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ComPtr<ILpProofreadPage> page;
    if (!LPCheckHResult(_raw->get_page(index, page.put()), error)) {
        return nil;
    }
    return [[LPProofreadPage alloc] initWithRawProofreadPage:page.detach()];
}

- (nullable LPProofreadPage *)findPageWithName:(NSString *)name
                                         error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ScopedUtf8Slice utf8(name);
    if (!utf8.valid) {
        LPCheckHResult(E_INVALIDARG, error);
        return nil;
    }
    lp_detail::ComPtr<ILpProofreadPage> page;
    if (!LPCheckHResult(_raw->find_page_by_name(utf8.slice, page.put()), error)) {
        return nil;
    }
    return [[LPProofreadPage alloc] initWithRawProofreadPage:page.detach()];
}

- (nullable LPProofreadPage *)addPageWithName:(NSString *)name
                                        error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ScopedUtf8Slice utf8(name);
    if (!utf8.valid) {
        LPCheckHResult(E_INVALIDARG, error);
        return nil;
    }
    lp_detail::ComPtr<ILpProofreadPage> page;
    if (!LPCheckHResult(_raw->add_page(utf8.slice, page.put()), error)) {
        return nil;
    }
    return [[LPProofreadPage alloc] initWithRawProofreadPage:page.detach()];
}

- (nullable LPProofreadPage *)insertPageAtIndex:(uint32_t)index
                                           name:(NSString *)name
                                          error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ScopedUtf8Slice utf8(name);
    if (!utf8.valid) {
        LPCheckHResult(E_INVALIDARG, error);
        return nil;
    }
    lp_detail::ComPtr<ILpProofreadPage> page;
    if (!LPCheckHResult(_raw->insert_page(index, utf8.slice, page.put()), error)) {
        return nil;
    }
    return [[LPProofreadPage alloc] initWithRawProofreadPage:page.detach()];
}

- (BOOL)renamePageAtIndex:(uint32_t)index
                   toName:(NSString *)name
                    error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ScopedUtf8Slice utf8(name);
    if (!utf8.valid) {
        return LPCheckHResult(E_INVALIDARG, error);
    }
    return LPCheckHResult(_raw->rename_page(index, utf8.slice), error);
}

- (BOOL)removePageAtIndex:(uint32_t)index error:(NSError * _Nullable * _Nullable)error {
    return LPCheckHResult(_raw->remove_page(index), error);
}

- (BOOL)movePageFromIndex:(uint32_t)fromIndex
                  toIndex:(uint32_t)toIndex
                    error:(NSError * _Nullable * _Nullable)error {
    return LPCheckHResult(_raw->move_page(fromIndex, toIndex), error);
}

- (BOOL)clearPagesAndReturnError:(NSError * _Nullable * _Nullable)error {
    return LPCheckHResult(_raw->clear_pages(), error);
}

- (nullable NSString *)exportLPTextAndReturnError:(NSError * _Nullable * _Nullable)error {
    lp_detail::ComPtr<ILpString> text;
    if (!LPCheckHResult(_raw->export_lp_text(text.put()), error)) {
        return nil;
    }
    return lp_detail::NSStringFromLpString(text.get());
}

- (BOOL)exportLPFileAtPath:(NSString *)path error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ScopedUtf8Slice utf8(path);
    if (!utf8.valid) {
        return LPCheckHResult(E_INVALIDARG, error);
    }
    return LPCheckHResult(_raw->export_lp_file(utf8.slice), error);
}

- (nullable NSString *)exportJSONAndReturnError:(NSError * _Nullable * _Nullable)error {
    lp_detail::ComPtr<ILpString> json;
    if (!LPCheckHResult(_raw->export_json(json.put()), error)) {
        return nil;
    }
    return lp_detail::NSStringFromLpString(json.get());
}

- (BOOL)saveJSONFileAtPath:(NSString *)path error:(NSError * _Nullable * _Nullable)error {
    lp_detail::ScopedUtf8Slice utf8(path);
    if (!utf8.valid) {
        return LPCheckHResult(E_INVALIDARG, error);
    }
    return LPCheckHResult(_raw->save_json_file(utf8.slice), error);
}

@end
