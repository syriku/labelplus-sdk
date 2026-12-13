#include "labelplus_sdk.h"

//======================================================================================================================
// C++ virtual dispatch and COM identity
//======================================================================================================================
#define CHECK(condition) do { if (!(condition)) return __LINE__; } while (false)

//----------------------------------------------------------------------------------------------------------------------
int main() {
    const LpStrSlice text = { reinterpret_cast<const uint8_t *>("abcd"), 4 };
    ILpProject *project = nullptr;
    CHECK(lp_project_create(&project) == S_OK);
    void *result = nullptr;
    CHECK(project->QueryInterface(IID_ILpProjectBase, &result) == S_OK);
    auto *base = static_cast<ILpProjectBase *>(result);
    ILpPage *page = nullptr;
    CHECK(project->add_page(text, &page) == S_OK);
    CHECK(project->Release() == 1);
    CHECK(base->rename_page(0, text) == S_OK);
    CHECK(base->clear_pages() == S_OK);
    CHECK(base->page_count() == 0);
    CHECK(base->Release() == 0);

    ILpLabel *label = nullptr;
    CHECK(page->insert_label(0, 0.125, 0.25, 7, text, &label) == S_OK);
    CHECK(page->Release() == 0);
    ILpLabelBase *position = label;
    CHECK(position->set_position(0.5, 0.75) == S_OK);
    CHECK(label->get_x() == 0.5 && position->get_y() == 0.75);
    CHECK(position->get_category_index() == 7);
    CHECK(label->set_proofread_confirmed(true) == S_OK);
    CHECK(label->is_proofread_confirmed());
    CHECK(label->set_proofread_text(text) == S_OK);
    ILpString *output = nullptr;
    CHECK(label->get_effective_text(&output) == S_OK);
    CHECK(label->Release() == 0);
    CHECK(output->byte_len() == text.len && output->as_ptr()[3] == 'd');
    CHECK(output->Release() == 0);

    ILpProofreadProject *proof = nullptr;
    CHECK(lp_proofread_project_create(&proof) == S_OK);
    CHECK(proof->set_name(text) == S_OK);
    ILpProofreadPage *other = nullptr;
    CHECK(proof->add_page(text, &other) == S_OK);
    CHECK(other->add_translation_label(0, 1, 0, text, nullptr) == S_OK);
    CHECK(proof->enable_proofread_mode() == S_OK);
    CHECK(proof->get_name(&output) == S_OK);
    CHECK(proof->set_name({ nullptr, 0 }) == S_OK);
    CHECK(output->byte_len() == text.len && output->as_ptr()[3] == 'd');
    CHECK(output->Release() == 0);
    CHECK(proof->page_count() == 1 && other->is_proofread_mode());
    ILpProofreadLabel *copy = nullptr;
    CHECK(other->get_proofread_label(0, &copy) == S_OK);
    CHECK(!copy->is_added() && !copy->is_deleted());
    CHECK(other->Release() == 0);
    CHECK(proof->Release() == 0);
    ILpTranslationLabel *source = nullptr;
    CHECK(copy->get_origin_translation_label(&source) == S_OK);
    CHECK(copy->Release() == 0);
    CHECK(source->get_y() == 1);
    CHECK(source->set_text(text) == LP_E_PROOFREAD_MODE_ACTIVE);
    CHECK(source->Release() == 0);

    // Older schema 2 documents can contain proofs without an explicit proofread_initialized flag.
    const char doc[] = R"({
        "schema_version": 2, "proofread_mode": true, "pages": [
            {"name": "edited",
             "translation_labels": [{"x": 0, "y": 0, "category_index": 0, "text": "a"}],
             "proofread_labels": [{"x": 1, "y": 0, "category_index": 0, "text": "b",
                                   "origin_translation_index": 0, "proofread_confirmed": true}]},
            {"name": "empty", "proofread_initialized": true,
             "translation_labels": [{"x": 0, "y": 0, "category_index": 0, "text": "c"}]}
        ]
    })";
    ILpProofreadProject *target = nullptr;
    const LpStrSlice json = { reinterpret_cast<const uint8_t *>(doc), sizeof(doc) - 1 };
    CHECK(lp_proofread_project_load_json(json, &proof) == S_OK);
    CHECK(lp_proofread_project_create(&target) == S_OK);
    CHECK(target->enable_proofread_mode() == S_OK);
    for (uint32_t i = 0; i < 2; ++i) {
        CHECK(proof->get_page(i, &other) == S_OK);
        CHECK(target->import_page(other, i, LP_PAGE_IMPORT_STRICT, nullptr, 0, nullptr) == S_OK);
        CHECK(other->Release() == 0);
    }
    CHECK(proof->Release() == 0);
    CHECK(target->get_page(0, &other) == S_OK);
    CHECK(other->get_proofread_label(0, &copy) == S_OK);
    CHECK(copy->is_proofread_confirmed() && copy->get_x() == 1);
    CHECK(copy->Release() == 0);
    CHECK(other->Release() == 0);
    CHECK(target->get_page(1, &other) == S_OK);
    CHECK(other->translation_label_count() == 1 && other->proofread_label_count() == 0);
    CHECK(target->import_page(other, 0, LP_PAGE_IMPORT_STRICT, nullptr, 0, nullptr) == E_ALREADY_EXISTS);
    CHECK(other->Release() == 0);
    CHECK(target->Release() == 0);
    return 0;
}
