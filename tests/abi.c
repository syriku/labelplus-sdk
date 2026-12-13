#include "labelplus_sdk.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

//======================================================================================================================
// Use the published C vtables, including all inherited slots. Keep checks enabled in release builds.
//======================================================================================================================
#define CHECK(condition) do { \
    if (!(condition)) { \
        fprintf(stderr, "%s(%d) failed %s\n", __FILE__, __LINE__, #condition); \
        exit(EXIT_FAILURE); \
    } \
} while (0)

//----------------------------------------------------------------------------------------------------------------------
#define HR(call, expected) do { \
    HRESULT result_ = (call); \
    if (result_ != (expected)) { \
        fprintf(stderr, "%s(%d) %s returned 0x%08x, expected %s\n", \
                __FILE__, __LINE__, #call, (unsigned)result_, #expected); \
        exit(EXIT_FAILURE); \
    } \
} while (0)

//----------------------------------------------------------------------------------------------------------------------
#define OK(call) HR(call, S_OK)

//----------------------------------------------------------------------------------------------------------------------
#define STR(literal) ((LpStrSlice){ (const uint8_t *)(literal), sizeof(literal) - 1 })

//----------------------------------------------------------------------------------------------------------------------
static LpStrSlice bytes(ILpString *value) {
    LpStrSlice view = { NULL, 0 };
    CHECK(value != NULL);
    OK(ILpString_as_bytes(value, &view.ptr, &view.len));
    CHECK(view.ptr == ILpString_as_ptr(value));
    CHECK(view.len == ILpString_byte_len(value));
    return view;
}

//----------------------------------------------------------------------------------------------------------------------
static void check_and_release(ILpString *value, LpStrSlice expected) {
    LpStrSlice view = bytes(value);
    CHECK(view.len == expected.len);
    CHECK(!view.len || memcmp(view.ptr, expected.ptr, view.len) == 0);
    CHECK(ILpString_Release(value) == 0);
}

//----------------------------------------------------------------------------------------------------------------------
static void check_file(LpStrSlice path, LpStrSlice expected) {
    FILE *file = fopen((const char *)path.ptr, "rb");
    CHECK(file != NULL);
    for (size_t i = 0; i < expected.len; ++i) {
        CHECK(fgetc(file) == expected.ptr[i]);
    }
    CHECK(fgetc(file) == EOF && feof(file));
    CHECK(fclose(file) == 0);
}

//======================================================================================================================
// Strings, error codes and output parameters
//======================================================================================================================
static void string_test(void) {
    ILpString *value = NULL;
    const LpStrSlice empty = { NULL, 0 };
    const LpStrSlice invalid = { NULL, 1 };
    HR(lp_string_create(empty, NULL), E_POINTER);
    HR(lp_string_create(invalid, &value), E_POINTER);
    HR(lp_string_create(STR("\xff"), &value), E_INVALIDARG);
    OK(lp_string_create(empty, &value));
    check_and_release(value, empty);

    char input[] = "中文\0🐧";
    OK(lp_string_create(STR(input), &value));
    input[0] = 'x';
    CHECK(ILpString_AddRef(value) == 2);
    CHECK(ILpString_Release(value) == 1);
    void *raw = NULL;
    OK(ILpString_QueryInterface(value, &IID_ILpString, &raw));
    CHECK(raw == value);
    CHECK(ILpString_Release(value) == 1);
    HR(ILpString_QueryInterface(value, &IID_ILpPage, &raw), E_NOINTERFACE);
    CHECK(raw == NULL);
    HR(ILpString_QueryInterface(value, NULL, &raw), E_POINTER);
    HR(ILpString_QueryInterface(value, &IID_ILpString, NULL), E_POINTER);
    const uint8_t *ptr;
    size_t len;
    HR(ILpString_as_bytes(value, NULL, &len), E_POINTER);
    HR(ILpString_as_bytes(value, &ptr, NULL), E_POINTER);
    check_and_release(value, STR("中文\0🐧"));
}

//----------------------------------------------------------------------------------------------------------------------
static void factory_errors(LpStrSlice missing) {
    ILpProject *p = NULL;
    ILpProofreadProject *q = NULL;
    HR(lp_project_create(NULL), E_POINTER);
    HR(lp_proofread_project_create(NULL), E_POINTER);
    HR(lp_project_import_lp_text(STR("1,0\n-\n-\n"), NULL), E_POINTER);
    HR(lp_proofread_project_load_json(STR("{\"schema_version\":2}"), NULL), E_POINTER);
    HR(lp_project_load_json(STR("{\"schema_version\":2}"), &p), LP_E_FORMAT);
    HR(lp_proofread_project_load_json(STR("{\"schema_version\":1}"), &q), LP_E_FORMAT);
    HR(lp_project_import_lp_text(STR("invalid"), &p), LP_E_FORMAT);
    HR(lp_proofread_project_import_lp_text(STR("invalid"), &q), LP_E_FORMAT);
    HR(lp_project_import_lp_text(STR("\xff"), &p), E_INVALIDARG);
    HR(lp_proofread_project_load_json(STR("\xff"), &q), E_INVALIDARG);
    HR(lp_project_load_json_file(STR(""), &p), E_INVALIDARG);
    HR(lp_proofread_project_import_lp_file(STR(""), &q), E_INVALIDARG);
    HR(lp_project_load_json_file(missing, &p), LP_E_IO);
    HR(lp_proofread_project_import_lp_file(missing, &q), LP_E_IO);
}

//======================================================================================================================
// Project v1, including the independent ILpProjectBase vtable
//======================================================================================================================
static void legacy_base(ILpProject *project, LpStrSlice path) {
    CHECK(sizeof(ILpProjectVtbl) == 24 * sizeof(project->lpVtbl->Release));
    CHECK(sizeof(ILpProjectBaseVtbl) == 20 * sizeof(project->lpVtbl->Release));
    void *raw = NULL;
    OK(ILpProject_QueryInterface(project, &IID_ILpProjectBase, &raw));
    ILpProjectBase *base = raw;
    CHECK(ILpProjectBase_AddRef(base) == 3);
    CHECK(ILpProject_Release(project) == 2);
    CHECK(ILpProject_AddRef(project) == 3);
    CHECK(ILpProjectBase_Release(base) == 2);
    OK(ILpProjectBase_QueryInterface(base, &IID_ILpProject, &raw));
    CHECK(raw == project);
    CHECK(ILpProject_Release(project) == 2);

    OK(ILpProject_QueryInterface(project, &LP_IID_IUnknown, &raw));
    IUnknown *id = raw;
    OK(ILpProjectBase_QueryInterface(base, &LP_IID_IUnknown, &raw));
    CHECK(raw == id);
    CHECK(id->lpVtbl->Release(id) == 3);
    CHECK(id->lpVtbl->Release(id) == 2);
    HR(ILpProjectBase_QueryInterface(base, &IID_ILpProofreadProject, &raw), E_NOINTERFACE);
    CHECK(raw == NULL);

    ILpString *s;
    OK(ILpProjectBase_set_comment(base, STR("old")));
    OK(ILpProjectBase_get_comment(base, &s));
    check_and_release(s, STR("old"));
    CHECK(ILpProjectBase_category_count(base) == 2);
    OK(ILpProjectBase_get_category(base, 0, &s));
    check_and_release(s, STR("框内"));
    OK(ILpProjectBase_add_category(base, STR("discard"), NULL));
    OK(ILpProjectBase_rename_category(base, 2, STR("renamed")));
    OK(ILpProjectBase_remove_category(base, 2));
    OK(ILpProjectBase_clear_categories(base));
    CHECK(ILpProject_category_count(project) == 0);
    OK(ILpProject_add_page(project, STR("draft"), NULL));
    CHECK(ILpProjectBase_page_count(base) == 1);
    OK(ILpProjectBase_rename_page(base, 0, STR("renamed")));
    OK(ILpProjectBase_move_page(base, 0, 0));
    OK(ILpProjectBase_remove_page(base, 0));
    OK(ILpProjectBase_clear_pages(base));
    OK(ILpProjectBase_export_lp_text(base, &s));
    OK(ILpProjectBase_export_lp_file(base, path));
    check_file(path, bytes(s));
    check_and_release(s, STR("1,0\n-\n-\nold\n\n\n"));
    OK(ILpProjectBase_export_json(base, &s));
    OK(ILpProjectBase_save_json_file(base, path));
    check_file(path, bytes(s));
    ILpString_Release(s);
    CHECK(ILpProjectBase_Release(base) == 1);
}

//----------------------------------------------------------------------------------------------------------------------
static void legacy_roundtrip(ILpProject *project, LpStrSlice path) {
    const LpStrSlice expected = STR(
        "1,0\n-\nA\nB\n-\ncomment\n\n\n>>>>>>>>[page]<<<<<<<<\n"
        "----------------[1]----------------[0.2500,0.5000,2]\nfinal\nline\n\n\n");
    ILpProject *copy;
    ILpString *lp, *json, *s;
    OK(ILpProject_export_lp_text(project, &lp));
    OK(ILpProject_export_lp_file(project, path));
    check_file(path, expected);
    OK(lp_project_import_lp_text(bytes(lp), &copy));
    check_and_release(lp, expected);
    OK(ILpProject_export_lp_text(copy, &s));
    check_and_release(s, expected);
    ILpProject_Release(copy);
    OK(lp_project_import_lp_file(path, &copy));
    ILpPage *page;
    ILpLabel *label;
    OK(ILpProject_get_page(copy, 0, &page));
    OK(ILpPage_get_label(page, 0, &label));
    CHECK(!ILpLabel_is_proofread_confirmed(label));
    OK(ILpLabel_get_translation(label, &s));
    check_and_release(s, STR("final\nline"));
    ILpLabel_Release(label);
    ILpPage_Release(page);
    ILpProject_Release(copy);
    HR(lp_project_load_json_file(path, &copy), LP_E_FORMAT);

    OK(ILpProject_export_json(project, &json));
    OK(ILpProject_save_json_file(project, path));
    check_file(path, bytes(json));
    OK(lp_project_load_json(bytes(json), &copy));
    ILpString_Release(json);
    OK(ILpProject_export_lp_text(copy, &s));
    check_and_release(s, expected);
    ILpProject_Release(copy);
    OK(lp_project_load_json_file(path, &copy));
    OK(ILpProject_get_page(copy, 0, &page));
    OK(ILpPage_get_label(page, 0, &label));
    ILpPage_Release(page);
    ILpProject_Release(copy);
    CHECK(ILpLabel_is_proofread_confirmed(label));
    OK(ILpLabel_get_translation(label, &s));
    check_and_release(s, STR("source"));
    OK(ILpLabel_get_proofread_text(label, &s));
    check_and_release(s, STR("final\r\nline"));
    ILpLabel_Release(label);
}

//----------------------------------------------------------------------------------------------------------------------
static void legacy_test(LpStrSlice path) {
    ILpProject *project;
    OK(lp_project_create(&project));
    legacy_base(project, path);
    ILpString *s;
    OK(ILpProject_set_comment(project, STR("comment")));
    OK(ILpProject_get_comment(project, &s));
    check_and_release(s, STR("comment"));
    uint32_t index;
    HR(ILpProject_add_category(project, STR("\t "), NULL), E_INVALIDARG);
    OK(ILpProject_add_category(project, STR(" A "), &index));
    CHECK(index == 0);
    OK(ILpProject_add_category(project, STR("discard"), NULL));
    OK(ILpProject_add_category(project, STR(" a\r\nb\tc "), &index));
    CHECK(index == 2);
    OK(ILpProject_get_category(project, 2, &s));
    check_and_release(s, STR("a b c"));
    OK(ILpProject_rename_category(project, 2, STR("B")));
    HR(ILpProject_get_category(project, 3, NULL), E_BOUNDS);
    HR(ILpProject_get_category(project, 0, NULL), E_POINTER);

    ILpPage *page, *other;
    HR(ILpProject_add_page(project, STR(" "), NULL), E_INVALIDARG);
    HR(ILpProject_insert_page(project, 1, STR("out"), NULL), E_BOUNDS);
    HR(ILpProject_get_page(project, 0, NULL), E_BOUNDS);
    OK(ILpProject_add_page(project, STR("page"), &page));
    void *raw;
    OK(ILpPage_QueryInterface(page, &IID_ILpPage, &raw));
    CHECK(raw == page);
    CHECK(ILpPage_AddRef(page) == 3);
    ILpPage_Release(page);
    ILpPage_Release(page);
    OK(ILpProject_insert_page(project, 0, STR("PAGE"), NULL));
    CHECK(ILpProject_page_count(project) == 2);
    OK(ILpProject_find_page_by_name(project, STR("page"), &other));
    OK(ILpPage_set_name(other, STR("renamed")));
    ILpPage_Release(other);
    OK(ILpPage_get_name(page, &s));
    check_and_release(s, STR("renamed"));
    OK(ILpProject_rename_page(project, 1, STR("page")));
    OK(ILpProject_move_page(project, 1, 0));
    OK(ILpProject_remove_page(project, 1));
    HR(ILpProject_find_page_by_name(project, STR("missing"), &other), E_NOT_FOUND);
    HR(ILpPage_get_label(page, 0, NULL), E_BOUNDS);
    HR(ILpPage_insert_label(page, 1, 0, 0, 0, STR("out"), NULL), E_BOUNDS);
    HR(ILpPage_add_label(page, NAN, 0, 0, STR("nan"), NULL), E_INVALIDARG);

    ILpLabel *label, *alias;
    OK(ILpPage_add_label(page, 0, 0, 0, STR("draft"), &label));
    OK(ILpPage_insert_label(page, 0, 0, 0, 0, STR("other"), NULL));
    OK(ILpPage_move_label(page, 1, 0));
    OK(ILpPage_remove_label(page, 1));
    CHECK(ILpPage_label_count(page) == 1);
    OK(ILpPage_get_label(page, 0, &alias));
    OK(ILpLabel_get_translation(label, &s));
    OK(ILpLabel_set_translation(alias, STR("source")));
    ILpLabel_Release(alias);
    check_and_release(s, STR("draft"));
    OK(ILpLabel_get_effective_text(label, &s));
    check_and_release(s, STR("source"));

    OK(ILpLabel_QueryInterface(label, &IID_ILpLabelBase, &raw));
    ILpLabelBase *position = raw;
    OK(ILpLabelBase_QueryInterface(position, &IID_ILpLabel, &raw));
    CHECK(raw == label);
    CHECK(ILpLabel_AddRef(label) == 4);
    CHECK(ILpLabelBase_AddRef(position) == 5);
    ILpLabel_Release(label);
    ILpLabel_Release(label);
    ILpLabelBase_Release(position);
    OK(ILpLabelBase_set_position(position, 0.25, 0.5));
    CHECK(ILpLabelBase_get_x(position) == 0.25 && ILpLabelBase_get_y(position) == 0.5);
    OK(ILpLabelBase_set_category_index(position, 2));
    OK(ILpProject_remove_category(project, 1));
    CHECK(ILpLabelBase_get_category_index(position) == 1);
    ILpLabelBase_Release(position);
    HR(ILpLabel_set_position(label, INFINITY, 1), E_INVALIDARG);
    CHECK(ILpLabel_get_x(label) == 0.25 && ILpLabel_get_y(label) == 0.5);
    OK(ILpLabel_set_proofread_text(label, STR("final\r\nline")));
    OK(ILpLabel_set_proofread_confirmed(label, true));
    legacy_roundtrip(project, path);

    OK(ILpProject_clear_categories(project));
    CHECK(ILpLabel_get_category_index(label) == 0);
    OK(ILpProject_clear_pages(project));
    CHECK(ILpProject_Release(project) == 0);
    OK(ILpPage_clear_labels(page));
    CHECK(ILpPage_Release(page) == 0);
    OK(ILpLabel_set_category_index(label, UINT32_MAX));
    CHECK(ILpLabel_get_category_index(label) == UINT32_MAX);
    CHECK(ILpLabel_Release(label) == 0);
}

//======================================================================================================================
// Project v2, proofread mode and retained handles
//======================================================================================================================
static void proofread_roundtrip(ILpProofreadProject *project, LpStrSlice path) {
    const LpStrSlice expected = STR(
        "1,0\n-\n框内\nB\n-\nnote\n\n\n>>>>>>>>[page]<<<<<<<<\n"
        "----------------[1]----------------[0.7500,1.0000,2]\nedited\n\n"
        "----------------[2]----------------[0.2500,0.5000,1]\nextra\n\n\n");
    ILpProofreadProject *copy;
    ILpString *lp, *json, *s;
    OK(ILpProofreadProject_export_lp_text(project, &lp));
    OK(ILpProofreadProject_export_lp_file(project, path));
    check_file(path, expected);
    OK(lp_proofread_project_import_lp_text(bytes(lp), &copy));
    check_and_release(lp, expected);
    CHECK(!ILpProofreadProject_is_proofread_mode(copy));
    OK(ILpProofreadProject_get_name(copy, &s));
    check_and_release(s, STR(""));
    OK(ILpProofreadProject_export_lp_text(copy, &s));
    check_and_release(s, expected);
    ILpProofreadProject_Release(copy);
    OK(lp_proofread_project_import_lp_file(path, &copy));
    OK(ILpProofreadProject_export_lp_text(copy, &s));
    check_and_release(s, expected);
    ILpProofreadProject_Release(copy);

    OK(ILpProofreadProject_export_json(project, &json));
    OK(ILpProofreadProject_save_json_file(project, path));
    check_file(path, bytes(json));
    OK(lp_proofread_project_load_json(bytes(json), &copy));
    ILpString_Release(json);
    OK(ILpProofreadProject_get_name(copy, &s));
    check_and_release(s, STR(" 项目\0一 "));
    OK(ILpProofreadProject_export_lp_text(copy, &s));
    check_and_release(s, expected);
    ILpProofreadProject_Release(copy);
    OK(lp_proofread_project_load_json_file(path, &copy));
    CHECK(ILpProofreadProject_is_proofread_mode(copy));
    OK(ILpProofreadProject_get_name(copy, &s));
    check_and_release(s, STR(" 项目\0一 "));
    OK(ILpProofreadProject_set_name(copy, STR("")));
    OK(ILpProofreadProject_get_name(copy, &s));
    check_and_release(s, STR(""));
    ILpProofreadPage *page;
    ILpProofreadLabel *label;
    ILpTranslationLabel *origin;
    OK(ILpProofreadProject_get_page(copy, 0, &page));
    CHECK(ILpProofreadPage_proofread_label_count(page) == 3);
    OK(ILpProofreadPage_get_proofread_label(page, 0, &label));
    CHECK(!ILpProofreadLabel_is_proofread_confirmed(label));
    OK(ILpProofreadLabel_get_origin_translation_label(label, &origin));
    OK(ILpTranslationLabel_get_text(origin, &s));
    check_and_release(s, STR("second"));
    ILpTranslationLabel_Release(origin);
    ILpProofreadLabel_Release(label);
    OK(ILpProofreadPage_get_proofread_label(page, 1, &label));
    CHECK(ILpProofreadLabel_is_deleted(label));
    CHECK(ILpProofreadLabel_is_proofread_confirmed(label));
    ILpProofreadLabel_Release(label);
    OK(ILpProofreadPage_get_proofread_label(page, 2, &label));
    CHECK(ILpProofreadLabel_is_added(label));
    ILpProofreadLabel_Release(label);
    ILpProofreadPage_Release(page);
    ILpProofreadProject_Release(copy);
}

//----------------------------------------------------------------------------------------------------------------------
static void proofread_test(LpStrSlice path) {
    ILpProofreadProject *project;
    OK(lp_proofread_project_create(&project));
    CHECK(ILpProofreadProject_AddRef(project) == 2);
    CHECK(ILpProofreadProject_Release(project) == 1);
    void *raw;
    OK(ILpProofreadProject_QueryInterface(project, &IID_ILpProjectBase, &raw));
    ILpProjectBase *base = raw;
    CHECK(ILpProjectBase_category_count(base) == 2);
    OK(ILpProjectBase_QueryInterface(base, &IID_ILpProofreadProject, &raw));
    CHECK(raw == project);
    ILpProofreadProject_Release(project);
    ILpProjectBase_Release(base);
    HR(ILpProofreadProject_get_page(project, 0, NULL), E_POINTER);
    HR(ILpProofreadProject_get_category(project, 2, NULL), E_POINTER);
    HR(ILpProofreadProject_find_page_by_name(project, STR("missing"), NULL), E_POINTER);
    ILpString *s;
    HR(ILpProofreadProject_get_name(project, NULL), E_POINTER);
    OK(ILpProofreadProject_get_name(project, &s));
    check_and_release(s, STR(""));
    OK(ILpProofreadProject_set_name(project, STR(" 项目\0一 ")));
    HR(ILpProofreadProject_set_name(project, STR("\xff")), E_INVALIDARG);
    OK(ILpProofreadProject_set_comment(project, STR("note")));
    OK(ILpProofreadProject_add_category(project, STR("C"), NULL));
    CHECK(ILpProofreadProject_category_count(project) == 3);
    OK(ILpProofreadProject_rename_category(project, 2, STR("B")));
    ILpProofreadPage *page, *other;
    OK(ILpProofreadProject_get_comment(project, &s));
    check_and_release(s, STR("note"));
    OK(ILpProofreadProject_add_page(project, STR("draft"), &page));
    CHECK(ILpProofreadPage_AddRef(page) == 2);
    CHECK(ILpProofreadPage_Release(page) == 1);
    HR(ILpProofreadPage_QueryInterface(page, &IID_ILpPage, &raw), E_NOINTERFACE);
    OK(ILpProofreadProject_insert_page(project, 0, STR("other"), NULL));
    CHECK(ILpProofreadProject_page_count(project) == 2);
    OK(ILpProofreadProject_move_page(project, 0, 1));
    OK(ILpProofreadProject_remove_page(project, 1));
    OK(ILpProofreadProject_rename_page(project, 0, STR("name")));
    OK(ILpProofreadProject_find_page_by_name(project, STR("NAME"), &other));
    OK(ILpProofreadPage_set_name(other, STR("page")));
    ILpProofreadPage_Release(other);
    OK(ILpProofreadPage_get_name(page, &s));
    check_and_release(s, STR("page"));

    const LpStrSlice draft = STR("draft");
    const HRESULT inactive = LP_E_PROOFREAD_MODE_INACTIVE;
    CHECK(!ILpProofreadPage_is_proofread_mode(page));
    HR(ILpProofreadPage_add_proofread_label(page, NAN, 0, 0, draft, NULL), inactive);
    HR(ILpProofreadPage_insert_proofread_label(page, 1, 0, 0, 0, draft, NULL), inactive);
    HR(ILpProofreadPage_move_proofread_label(page, 0, 1), inactive);
    HR(ILpProofreadPage_remove_proofread_label(page, 0), inactive);
    HR(ILpProofreadPage_restore_proofread_label(page, 0), inactive);
    HR(ILpProofreadPage_clear_proofread_labels(page), inactive);
    HR(ILpProofreadPage_get_proofread_label(page, 0, NULL), E_POINTER);
    HR(ILpProofreadPage_get_translation_label(page, 0, NULL), E_POINTER);

    ILpTranslationLabel *source, *origin;
    OK(ILpProofreadPage_add_translation_label(page, 0, 0, 0, draft, &source));
    OK(ILpProofreadPage_insert_translation_label(page, 0, 0, 0, 0, STR("first"), NULL));
    OK(ILpProofreadPage_move_translation_label(page, 0, 1));
    OK(ILpProofreadPage_move_translation_label(page, 1, 0));
    OK(ILpProofreadPage_get_translation_label(page, 1, &origin));
    OK(ILpTranslationLabel_set_text(origin, STR("second")));
    ILpTranslationLabel_Release(origin);
    OK(ILpTranslationLabel_QueryInterface(source, &IID_ILpLabelBase, &raw));
    ILpLabelBase *position = raw;
    CHECK(ILpTranslationLabel_AddRef(source) == 3);
    CHECK(ILpTranslationLabel_Release(source) == 2);
    OK(ILpLabelBase_set_position(position, 0.125, 0.25));
    ILpLabelBase_Release(position);
    OK(ILpTranslationLabel_set_category_index(source, 2));
    CHECK(ILpProofreadPage_translation_label_count(page) == 2);
    CHECK(ILpProofreadPage_proofread_label_count(page) == 0);

    OK(ILpProofreadProject_enable_proofread_mode(project));
    const HRESULT active = LP_E_PROOFREAD_MODE_ACTIVE;
    CHECK(ILpProofreadPage_is_proofread_mode(page));
    CHECK(ILpProofreadPage_proofread_label_count(page) == 2);
    HR(ILpTranslationLabel_set_text(source, STR("\xff")), active);
    HR(ILpTranslationLabel_set_position(source, NAN, 1), active);
    HR(ILpTranslationLabel_set_category_index(source, 0), active);
    HR(ILpProofreadPage_add_translation_label(page, 0, 0, 0, draft, NULL), active);
    HR(ILpProofreadPage_insert_translation_label(page, 0, 0, 0, 0, draft, NULL), active);
    HR(ILpProofreadPage_move_translation_label(page, 0, 1), active);
    HR(ILpProofreadPage_remove_translation_label(page, 0), active);
    HR(ILpProofreadPage_clear_translation_labels(page), active);

    ILpProofreadLabel *first, *edited, *added;
    OK(ILpProofreadPage_get_proofread_label(page, 0, &first));
    OK(ILpProofreadLabel_set_proofread_confirmed(first, true));
    OK(ILpProofreadLabel_set_category_index(first, 2));
    OK(ILpProofreadPage_remove_proofread_label(page, 0));
    CHECK(ILpProofreadLabel_is_deleted(first));
    OK(ILpProofreadPage_restore_proofread_label(page, 0));
    CHECK(!ILpProofreadLabel_is_deleted(first));
    OK(ILpProofreadPage_remove_proofread_label(page, 0));
    OK(ILpProofreadPage_move_proofread_label(page, 1, 0));
    OK(ILpProofreadPage_get_proofread_label(page, 0, &edited));
    CHECK(!ILpProofreadLabel_is_added(edited));
    CHECK(ILpProofreadLabel_get_x(edited) == 0.125 && ILpProofreadLabel_get_y(edited) == 0.25);
    OK(ILpProofreadLabel_QueryInterface(edited, &IID_ILpLabelBase, &raw));
    position = raw;
    CHECK(ILpProofreadLabel_AddRef(edited) == 3);
    CHECK(ILpProofreadLabel_Release(edited) == 2);
    CHECK(ILpLabelBase_get_category_index(position) == 2);
    ILpLabelBase_Release(position);
    OK(ILpProofreadLabel_set_position(edited, 0.75, 1));
    OK(ILpProofreadLabel_set_text(edited, STR("edited")));
    OK(ILpProofreadProject_remove_category(project, 1));
    CHECK(ILpTranslationLabel_get_category_index(source) == 1);
    CHECK(ILpProofreadLabel_get_category_index(first) == 1);
    CHECK(ILpProofreadLabel_get_category_index(edited) == 1);
    ILpProofreadLabel_Release(first);

    OK(ILpProofreadPage_insert_proofread_label(page, 0, 0, 0, 0, draft, &added));
    CHECK(ILpProofreadLabel_is_added(added));
    HR(ILpProofreadLabel_get_origin_translation_label(added, NULL), E_POINTER);
    origin = source;
    HR(ILpProofreadLabel_get_origin_translation_label(added, &origin), E_NOT_FOUND);
    CHECK(origin == NULL);
    HR(ILpProofreadPage_restore_proofread_label(page, 0), E_INVALIDARG);
    OK(ILpProofreadPage_remove_proofread_label(page, 0));
    CHECK(ILpProofreadPage_proofread_label_count(page) == 2);
    OK(ILpProofreadLabel_get_text(added, &s));
    check_and_release(s, draft);
    ILpProofreadLabel_Release(added);
    OK(ILpProofreadPage_add_proofread_label(page, 0.25, 0.5, 0, STR("extra"), NULL));
    OK(ILpProofreadProject_enable_proofread_mode(project));
    proofread_roundtrip(project, path);

    OK(ILpProofreadProject_clear_categories(project));
    CHECK(ILpTranslationLabel_get_category_index(source) == 0);
    ILpTranslationLabel_Release(source);
    OK(ILpProofreadProject_clear_pages(project));
    CHECK(ILpProofreadProject_Release(project) == 0);
    OK(ILpProofreadPage_clear_proofread_labels(page));
    CHECK(ILpProofreadPage_proofread_label_count(page) == 2);
    CHECK(ILpProofreadPage_Release(page) == 0);
    CHECK(ILpProofreadLabel_is_deleted(edited));
    OK(ILpProofreadLabel_get_origin_translation_label(edited, &origin));
    CHECK(ILpProofreadLabel_Release(edited) == 0);
    CHECK(ILpTranslationLabel_get_x(origin) == 0.125 && ILpTranslationLabel_get_y(origin) == 0.25);
    OK(ILpTranslationLabel_get_text(origin, &s));
    check_and_release(s, STR("second"));
    CHECK(ILpTranslationLabel_Release(origin) == 0);
}

//----------------------------------------------------------------------------------------------------------------------
static void inactive_labels(void) {
    const LpStrSlice doc = STR(
        "\xef\xbb\xbf{\"schema_version\":2,\"pages\":[{\"name\":\"page\",\"proofread_initialized\":true,"
        "\"translation_labels\":[{\"x\":0,\"y\":1,\"category_index\":0,\"text\":\"source\"}],"
        "\"proofread_labels\":[{\"x\":0,\"y\":1,\"category_index\":0,\"text\":\"draft\","
        "\"origin_translation_index\":0},"
        "{\"x\":0,\"y\":1,\"category_index\":0,\"text\":\"extra\"}]}]}");
    ILpProofreadProject *project;
    ILpProofreadPage *page;
    ILpProofreadLabel *derived;
    ILpTranslationLabel *origin;
    OK(lp_proofread_project_load_json(doc, &project));
    ILpString *name;
    OK(ILpProofreadProject_get_name(project, &name));
    check_and_release(name, STR(""));
    OK(ILpProofreadProject_get_page(project, 0, &page));
    OK(ILpProofreadPage_get_proofread_label(page, 0, &derived));
    HR(ILpProofreadLabel_set_position(derived, 1, 0), LP_E_PROOFREAD_MODE_INACTIVE);
    HR(ILpProofreadLabel_set_category_index(derived, 1), LP_E_PROOFREAD_MODE_INACTIVE);
    HR(ILpProofreadLabel_set_text(derived, STR("new")), LP_E_PROOFREAD_MODE_INACTIVE);
    HR(ILpProofreadLabel_set_proofread_confirmed(derived, true), LP_E_PROOFREAD_MODE_INACTIVE);
    OK(ILpProofreadPage_remove_translation_label(page, 0));
    CHECK(ILpProofreadPage_proofread_label_count(page) == 1);
    OK(ILpProofreadPage_clear_translation_labels(page));
    CHECK(ILpProofreadPage_proofread_label_count(page) == 1);
    ILpProofreadProject_Release(project);
    ILpProofreadPage_Release(page);
    OK(ILpProofreadLabel_get_origin_translation_label(derived, &origin));
    ILpProofreadLabel_Release(derived);
    OK(ILpTranslationLabel_set_position(origin, 0.125, 1));
    ILpTranslationLabel_Release(origin);
}

//======================================================================================================================
// Read-only COM source. Both translations have identical values. The origin has its own interface pointer.
//======================================================================================================================
typedef struct ForeignTranslation {
    ILpTranslationLabel label;
    lp_ulong_t refs;
    struct ForeignTranslation *identity;
} ForeignTranslation;

//----------------------------------------------------------------------------------------------------------------------
typedef struct {
    ILpProofreadLabel label;
    lp_ulong_t refs;
    ILpTranslationLabel *origin;
} ForeignProof;

//----------------------------------------------------------------------------------------------------------------------
typedef struct {
    ILpProofreadPage page;
    lp_ulong_t refs;
    ForeignTranslation translations[2];
    ForeignProof proof;
    ILpProofreadProject *enable_on_read;
    ILpProofreadPage *delegate;
} ForeignPage;

//----------------------------------------------------------------------------------------------------------------------
#define FOREIGN_UNKNOWN(prefix, type, base, owner) \
    static lp_ulong_t LP_CALL prefix##_retain(type *self) { return ++(owner)->refs; } \
    static lp_ulong_t LP_CALL prefix##_release(type *self) { \
        CHECK((owner)->refs > 1); \
        return --(owner)->refs; \
    } \
    static HRESULT LP_CALL prefix##_query(type *self, LP_REFIID iid, void **out) { \
        *out = NULL; \
        if (memcmp(iid, &LP_IID_IUnknown, sizeof *iid) == 0) *out = (owner); \
        if (memcmp(iid, &IID_##type, sizeof *iid) == 0 || memcmp(iid, &IID_##base, sizeof *iid) == 0) *out = self; \
        if (!*out) return E_NOINTERFACE; \
        prefix##_retain(self); \
        return S_OK; \
    }

//----------------------------------------------------------------------------------------------------------------------
#define FOREIGN_LABEL(prefix, type, owner, category) \
    FOREIGN_UNKNOWN(prefix, type, ILpLabelBase, owner) \
    static double LP_CALL prefix##_coord(type *self) { (void)self; return 0.25; } \
    static uint32_t LP_CALL prefix##_category(type *self) { (void)self; return category; } \
    static HRESULT LP_CALL prefix##_text(type *self, ILpString **out) { \
        CHECK((owner)->refs > 1); \
        return lp_string_create(STR("a\0b"), out); \
    }

//----------------------------------------------------------------------------------------------------------------------
FOREIGN_LABEL(translation, ILpTranslationLabel, ((ForeignTranslation *)self)->identity, 1)
FOREIGN_LABEL(proof, ILpProofreadLabel, (ForeignProof *)self, 0)
FOREIGN_UNKNOWN(page, ILpProofreadPage, ILpProofreadPage, (ForeignPage *)self)
#undef FOREIGN_LABEL
#undef FOREIGN_UNKNOWN

//----------------------------------------------------------------------------------------------------------------------
static HRESULT LP_CALL proof_origin(ILpProofreadLabel *self, ILpTranslationLabel **out) {
    *out = ((ForeignProof *)self)->origin;
    if (!*out) return E_FAIL;
    ILpTranslationLabel_AddRef(*out);
    return S_OK;
}

//----------------------------------------------------------------------------------------------------------------------
static bool LP_CALL proof_false(ILpProofreadLabel *self) { (void)self; return false; }

//----------------------------------------------------------------------------------------------------------------------
static HRESULT LP_CALL page_name(ILpProofreadPage *self, ILpString **out) {
    ForeignPage *source = (ForeignPage *)self;
    if (source->enable_on_read) {
        OK(ILpProofreadProject_enable_proofread_mode(source->enable_on_read));
        source->enable_on_read = NULL;
    }
    return lp_string_create(STR("foreign"), out);
}

//----------------------------------------------------------------------------------------------------------------------
static bool LP_CALL page_mode(ILpProofreadPage *self) { (void)self; return true; }

//----------------------------------------------------------------------------------------------------------------------
static uint32_t LP_CALL page_translations(ILpProofreadPage *self) { (void)self; return 2; }

//----------------------------------------------------------------------------------------------------------------------
static uint32_t LP_CALL page_proofs(ILpProofreadPage *self) { (void)self; return 1; }

//----------------------------------------------------------------------------------------------------------------------
static HRESULT LP_CALL page_translation(ILpProofreadPage *self, uint32_t i, ILpTranslationLabel **out) {
    CHECK(i < 2);
    ForeignPage *source = (ForeignPage *)self;
    if (source->delegate) return ILpProofreadPage_get_translation_label(source->delegate, i, out);
    *out = &source->translations[i].label;
    ILpTranslationLabel_AddRef(*out);
    return S_OK;
}

//----------------------------------------------------------------------------------------------------------------------
static HRESULT LP_CALL page_proof(ILpProofreadPage *self, uint32_t i, ILpProofreadLabel **out) {
    CHECK(i == 0);
    ForeignPage *source = (ForeignPage *)self;
    if (source->delegate) return ILpProofreadPage_get_proofread_label(source->delegate, i, out);
    *out = &source->proof.label;
    ILpProofreadLabel_AddRef(*out);
    return S_OK;
}

//----------------------------------------------------------------------------------------------------------------------
static void foreign_import_test(void) {
    const ILpTranslationLabelVtbl translation_vtbl = {
        .QueryInterface = translation_query, .AddRef = translation_retain, .Release = translation_release,
        .get_x = translation_coord, .get_y = translation_coord, .get_category_index = translation_category,
        .get_text = translation_text,
    };
    const ILpProofreadLabelVtbl proof_vtbl = {
        .QueryInterface = proof_query, .AddRef = proof_retain, .Release = proof_release,
        .get_x = proof_coord, .get_y = proof_coord, .get_category_index = proof_category, .get_text = proof_text,
        .is_proofread_confirmed = proof_false, .is_deleted = proof_false, .is_added = proof_false,
        .get_origin_translation_label = proof_origin,
    };
    const ILpProofreadPageVtbl page_vtbl = {
        .QueryInterface = page_query, .AddRef = page_retain, .Release = page_release,
        .get_name = page_name, .is_proofread_mode = page_mode,
        .translation_label_count = page_translations, .get_translation_label = page_translation,
        .proofread_label_count = page_proofs, .get_proofread_label = page_proof,
    };
    ForeignPage src = {
        .page = { &page_vtbl }, .refs = 1,
        .translations = {
            { { &translation_vtbl }, 1, &src.translations[0] },
            { { &translation_vtbl }, 1, &src.translations[1] },
        },
        .proof = { { &proof_vtbl }, 1, NULL },
    };
    ForeignTranslation outsider = { { &translation_vtbl }, 1, &outsider };
    ForeignTranslation alias = { { &translation_vtbl }, 1, &src.translations[1] };
    const uint32_t map[] = { 1, 0 };
    ILpProofreadProject *target;
    ILpProofreadPage *copy = NULL;
    ILpTranslationLabel *translation;
    ILpProofreadLabel *proof;
    OK(lp_proofread_project_create(&target));
    CHECK(sizeof(LpPageImportMode) == sizeof(uint32_t));
    CHECK(offsetof(ILpProofreadProjectVtbl, import_page) == 28 * sizeof(target->lpVtbl->Release));
    HR(ILpProofreadProject_import_page(target, &src.page, 0, (LpPageImportMode)3, NULL, 0, &copy), E_INVALIDARG);
    copy = &src.page;
    HR(ILpProofreadProject_import_page(target, &src.page, 0, LP_PAGE_IMPORT_TRANSLATION_ONLY, NULL, 2, &copy),
       E_POINTER);
    CHECK(copy == NULL && ILpProofreadProject_page_count(target) == 0);

    // Neither downgrade needs to query the broken origin.
    OK(ILpProofreadProject_import_page(target, &src.page, 0, LP_PAGE_IMPORT_TRANSLATION_ONLY, map, 1, &copy));
    CHECK(ILpProofreadPage_translation_label_count(copy) == 2 && ILpProofreadPage_proofread_label_count(copy) == 0);
    OK(ILpProofreadPage_get_translation_label(copy, 0, &translation));
    CHECK(ILpTranslationLabel_get_category_index(translation) == 1); // Outside the supplied map.
    ILpTranslationLabel_Release(translation);
    ILpProofreadPage_Release(copy);
    OK(ILpProofreadProject_clear_pages(target));
    OK(ILpProofreadProject_import_page(target, &src.page, 0, LP_PAGE_IMPORT_FLATTEN_PROOFREAD, map, 2, &copy));
    CHECK(ILpProofreadPage_translation_label_count(copy) == 1 && ILpProofreadPage_proofread_label_count(copy) == 0);
    OK(ILpProofreadPage_get_translation_label(copy, 0, &translation));
    CHECK(ILpTranslationLabel_get_category_index(translation) == 1);
    ILpTranslationLabel_Release(translation);
    ILpProofreadPage_Release(copy);
    OK(ILpProofreadProject_clear_pages(target));

    // A callback may enable proofreading on the destination. It must never receive a flattened page.
    src.enable_on_read = target;
    HR(ILpProofreadProject_import_page(target, &src.page, 0, LP_PAGE_IMPORT_FLATTEN_PROOFREAD, NULL, 0, &copy),
       E_FAIL);
    CHECK(copy == NULL && ILpProofreadProject_is_proofread_mode(target));
    HR(ILpProofreadProject_import_page(target, &src.page, 0, LP_PAGE_IMPORT_STRICT, NULL, 0, &copy), E_FAIL);
    src.proof.origin = &outsider.label;
    HR(ILpProofreadProject_import_page(target, &src.page, 0, LP_PAGE_IMPORT_STRICT, NULL, 0, &copy), LP_E_FORMAT);
    CHECK(copy == NULL && ILpProofreadProject_page_count(target) == 0);
    CHECK(outsider.refs == 1);

    src.proof.origin = &alias.label;
    OK(ILpProofreadProject_import_page(target, &src.page, 0, LP_PAGE_IMPORT_STRICT, map, 2, &copy));
    CHECK(src.refs == 1 && src.proof.refs == 1);
    CHECK(src.translations[0].refs == 1 && src.translations[1].refs == 1);
    CHECK(ILpProofreadPage_translation_label_count(copy) == 2 && ILpProofreadPage_proofread_label_count(copy) == 1);
    OK(ILpProofreadPage_get_proofread_label(copy, 0, &proof));
    OK(ILpProofreadLabel_get_origin_translation_label(proof, &translation));
    CHECK(ILpProofreadLabel_get_category_index(proof) == 1);
    CHECK(ILpTranslationLabel_get_category_index(translation) == 0);
    ILpTranslationLabel_Release(translation);
    ILpProofreadLabel_Release(proof);

    // Repeat through a proxy that obtains fresh SDK handles for each translation and origin.
    OK(ILpProofreadProject_clear_pages(target));
    src.delegate = copy;
    OK(ILpProofreadProject_import_page(target, &src.page, 0, LP_PAGE_IMPORT_STRICT, NULL, 0, NULL));
    CHECK(ILpProofreadPage_Release(copy) == 0);

    ILpString *json;
    OK(ILpProofreadProject_export_json(target, &json));
    LpStrSlice view = bytes(json);
    const LpStrSlice needle = STR("\"origin_translation_index\": 1");
    size_t i = 0;
    while (i + needle.len <= view.len && memcmp(view.ptr + i, needle.ptr, needle.len)) ++i;
    CHECK(i + needle.len <= view.len);
    ILpString_Release(json);
    ILpProofreadProject_Release(target);
}

//======================================================================================================================
// Reserve one scratch file exclusively for the duration of this test.
//======================================================================================================================
int main(void) {
    char name[96];
    int len = snprintf(name, sizeof name, "lp-abi-%llu-%lu.tmp",
                       (unsigned long long)time(NULL), (unsigned long)clock());
    CHECK(len > 0 && (size_t)len < sizeof name);
    const LpStrSlice path = { (const uint8_t *)name, (size_t)len };
    FILE *scratch = fopen(name, "wbx");
    CHECK(scratch != NULL);
    CHECK(fputc(0xff, scratch) == 0xff);
    CHECK(fclose(scratch) == 0);
    ILpProject *invalid = NULL;
    HR(lp_project_import_lp_file(path, &invalid), LP_E_IO);
    string_test();
    legacy_test(path);
    proofread_test(path);
    inactive_labels();
    foreign_import_test();
    CHECK(remove(name) == 0);
    factory_errors(path);
    return 0;
}
