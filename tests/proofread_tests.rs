use labelplus_sdk::*;
use serde_json::{Value, json};
use std::mem::offset_of;
use std::ptr::null_mut;
use windows_core::{HRESULT, Interface};

fn output<T>(call: impl FnOnce(*mut Option<T>) -> HRESULT) -> T {
    let mut result = None;
    assert_eq!(call(&mut result), S_OK);
    result.unwrap()
}

fn text(call: impl FnOnce(*mut Option<ILpString>) -> HRESULT) -> String {
    output(call).to_rust_string()
}

fn add_page(project: &ILpProofreadProject) -> ILpProofreadPage {
    output(|out| unsafe { project.add_page("page.jpg".into(), out) })
}

fn add_translation(page: &ILpProofreadPage, value: &str) -> ILpTranslationLabel {
    output(|out| unsafe { page.add_translation_label(0.25, 0.5, 0, value.into(), out) })
}

fn proof(page: &ILpProofreadPage, index: u32) -> ILpProofreadLabel {
    output(|out| unsafe { page.get_proofread_label(index, out) })
}

fn document(project: &ILpProofreadProject) -> Value {
    serde_json::from_str(&text(|out| unsafe { project.export_json(out) })).unwrap()
}

fn round_trip_interface<T: Interface, B: Interface>(interface: &T) -> B {
    let base = interface.cast::<B>().unwrap();
    assert_eq!(base.cast::<T>().unwrap().as_raw(), interface.as_raw());
    base
}

#[test]
fn query_interface_round_trips_preserve_identity_and_dispatch() {
    unsafe {
        let legacy = create_project();
        let base = round_trip_interface::<_, ILpProjectBase>(&legacy);
        let page = output(|out| legacy.add_page("legacy".into(), out));
        assert_eq!(base.page_count(), 1);
        let label = output(|out| page.add_label(0.25, 0.5, 0, "legacy".into(), out));
        let base = round_trip_interface::<_, ILpLabelBase>(&label);
        assert_eq!(base.set_position(0.75, 1.0), S_OK);
        assert_eq!(label.get_x(), 0.75);
        assert_eq!(text(|out| label.get_translation(out)), "legacy");

        let project = create_proofread_project();
        let base = round_trip_interface::<_, ILpProjectBase>(&project);
        let page = add_page(&project);
        assert_eq!(base.page_count(), 1);
        let translation = add_translation(&page, "source");
        let base = round_trip_interface::<_, ILpLabelBase>(&translation);
        assert_eq!(base.get_y(), 0.5);
        assert_eq!(project.enable_proofread_mode(), S_OK);
        let label = proof(&page, 0);
        let base = round_trip_interface::<_, ILpLabelBase>(&label);
        assert_eq!(base.set_category_index(1), S_OK);
        assert_eq!(label.get_category_index(), 1);
    }
}

#[test]
fn mode_transition_locks_translation_and_initializes_each_page_once() {
    unsafe {
        let project = create_proofread_project();
        let page = add_page(&project);
        assert!(!page.is_proofread_mode());
        let t = "draft".into();
        let inactive = LP_E_PROOFREAD_MODE_INACTIVE;
        assert_eq!(page.add_proofread_label(0., 0., 0, t, null_mut()), inactive);
        assert_eq!(
            page.insert_proofread_label(0, 0., 0., 0, t, null_mut()),
            inactive
        );
        assert_eq!(page.remove_proofread_label(0), inactive);
        assert_eq!(page.restore_proofread_label(0), inactive);
        assert_eq!(page.move_proofread_label(0, 0), inactive);
        assert_eq!(page.clear_proofread_labels(), inactive);
        assert_eq!(page.proofread_label_count(), 0);

        add_translation(&page, "discard");
        assert_eq!(page.clear_translation_labels(), S_OK);
        assert_eq!(page.translation_label_count(), 0);
        let retained = add_translation(&page, "draft");
        let other = output(|out| page.insert_translation_label(0, 0., 0., 0, t, out));
        assert_eq!(other.set_text("temporary".into()), S_OK);
        assert_eq!(page.move_translation_label(0, 1), S_OK);
        assert_eq!(page.remove_translation_label(1), S_OK);
        assert_eq!(retained.set_position(0.5, 0.75), S_OK);
        assert_eq!(retained.set_category_index(1), S_OK);
        assert_eq!(retained.set_text("source".into()), S_OK);
        let second = output(|out| project.insert_page(0, "second".into(), out));
        add_translation(&second, "another page");
        assert_eq!(project.enable_proofread_mode(), S_OK);
        assert!(project.is_proofread_mode());
        assert!(page.is_proofread_mode());
        assert_eq!(text(|out| proof(&second, 0).get_text(out)), "another page");
        let active = LP_E_PROOFREAD_MODE_ACTIVE;
        assert_eq!(page.add_translation_label(0., 0., 0, t, null_mut()), active);
        assert_eq!(
            page.insert_translation_label(0, 0., 0., 0, t, null_mut()),
            active
        );
        assert_eq!(page.remove_translation_label(0), active);
        assert_eq!(page.move_translation_label(0, 0), active);
        assert_eq!(page.clear_translation_labels(), active);
        assert_eq!(retained.set_position(0., 0.), active);
        assert_eq!(retained.set_category_index(0), active);
        assert_eq!(retained.set_text(t), active);
        assert_eq!(page.translation_label_count(), 1);
        let translation = output(|out| page.get_translation_label(0, out));
        let label = proof(&page, 0);
        assert_eq!(
            (label.get_x(), label.get_y(), label.get_category_index()),
            (0.5, 0.75, 1)
        );
        assert_eq!(text(|out| label.get_text(out)), "source");
        assert!(!label.is_added());
        assert!(!label.is_deleted());
        assert!(!label.is_proofread_confirmed());
        assert_eq!(label.set_position(0., 0.), S_OK);
        assert_eq!(label.set_category_index(0), S_OK);
        assert_eq!(label.set_text("edited".into()), S_OK);
        assert_eq!(label.set_proofread_confirmed(true), S_OK);
        let origin = output(|out| label.get_origin_translation_label(out));
        for source in [&translation, &retained, &origin] {
            assert_eq!(
                (source.get_x(), source.get_y(), source.get_category_index()),
                (0.5, 0.75, 1)
            );
            assert_eq!(text(|out| source.get_text(out)), "source");
        }
        let snapshot = document(&project);
        assert_eq!(project.enable_proofread_mode(), S_OK);
        assert_eq!(document(&project), snapshot);

        let added = output(|out| project.add_page("added".into(), out));
        let inserted = output(|out| project.insert_page(0, "inserted".into(), out));
        for new_page in [added, inserted] {
            assert!(new_page.is_proofread_mode());
            assert_eq!(new_page.translation_label_count(), 0);
            assert_eq!(new_page.proofread_label_count(), 0);
            assert_eq!(
                new_page.add_translation_label(0., 0., 0, t, null_mut()),
                active
            );
            assert_eq!(new_page.add_proofread_label(0., 0., 0, t, null_mut()), S_OK);
        }
    }
}

#[test]
fn inactive_proofread_handles_reject_all_edits() {
    let doc = json!({"schema_version":2, "proofread_mode":false, "pages":[{
        "name":"draft", "proofread_initialized":true, "proofread_labels":[
            {"x":0.25,"y":0.5,"category_index":1,"text":"saved draft"}
        ]
    }]});
    let project = load_proofread_json(&doc.to_string()).unwrap();
    unsafe {
        let page = output(|out| project.get_page(0, out));
        let label = proof(&page, 0);
        assert_eq!(label.set_position(0., 0.), LP_E_PROOFREAD_MODE_INACTIVE);
        assert_eq!(label.set_category_index(0), LP_E_PROOFREAD_MODE_INACTIVE);
        assert_eq!(
            label.set_text("edited".into()),
            LP_E_PROOFREAD_MODE_INACTIVE
        );
        assert_eq!(
            label.set_proofread_confirmed(true),
            LP_E_PROOFREAD_MODE_INACTIVE
        );
        assert_eq!(
            (label.get_x(), label.get_y(), label.get_category_index()),
            (0.25, 0.5, 1)
        );
        assert_eq!(text(|out| label.get_text(out)), "saved draft");
        assert!(!label.is_proofread_confirmed());
    }
}

#[test]
fn removal_restore_and_clear_distinguish_added_and_derived_labels() {
    unsafe {
        let project = create_proofread_project();
        let page = add_page(&project);
        let original = add_translation(&page, "first");
        add_translation(&page, "second");
        assert_eq!(project.enable_proofread_mode(), S_OK);
        let first = proof(&page, 0);
        let second = proof(&page, 1);
        let added = output(|out| page.insert_proofread_label(1, 0., 0., 0, "new".into(), out));
        assert!(added.is_added());
        assert!(!added.is_deleted());
        assert_eq!(added.get_origin_translation_label(null_mut()), E_POINTER);
        let mut raw_origin = original.as_raw();
        assert_eq!(
            added.get_origin_translation_label((&raw mut raw_origin).cast()),
            E_NOT_FOUND
        );
        assert!(raw_origin.is_null());
        assert_eq!(page.restore_proofread_label(1), E_INVALIDARG);
        assert_eq!(page.remove_proofread_label(0), S_OK);
        assert!(first.is_deleted());
        assert!(proof(&page, 0).is_deleted());
        assert_eq!(page.proofread_label_count(), 3);
        assert_eq!(page.restore_proofread_label(0), S_OK);
        assert!(!first.is_deleted());
        assert_eq!(page.remove_proofread_label(1), S_OK);
        assert_eq!(page.proofread_label_count(), 2);
        assert_eq!(text(|out| proof(&page, 1).get_text(out)), "second");
        assert_eq!(
            page.add_proofread_label(0., 0., 0, "extra".into(), null_mut()),
            S_OK
        );
        assert_eq!(page.clear_proofread_labels(), S_OK);
        assert_eq!(page.proofread_label_count(), 2);
        assert!(first.is_deleted() && second.is_deleted());
        for i in 0..2 {
            let label = proof(&page, i);
            assert!(label.is_deleted());
            assert!(!label.is_added());
        }
    }
}

#[test]
fn category_changes_remap_both_layers_including_deleted_labels() {
    unsafe {
        let project = create_proofread_project();
        assert_eq!(project.add_category("third".into(), null_mut()), S_OK);
        let page = add_page(&project);
        let first = add_translation(&page, "first");
        let second_page = output(|out| project.add_page("second".into(), out));
        let second = add_translation(&second_page, "second");
        assert_eq!(first.set_category_index(1), S_OK);
        assert_eq!(second.set_category_index(2), S_OK);
        assert_eq!(project.enable_proofread_mode(), S_OK);
        let derived = proof(&page, 0);
        let deleted = proof(&second_page, 0);
        let added = output(|out| page.add_proofread_label(0., 0., 2, "added".into(), out));
        assert_eq!(second_page.remove_proofread_label(0), S_OK);
        assert_eq!(project.remove_category(1), S_OK);
        assert_eq!(
            (first.get_category_index(), derived.get_category_index()),
            (0, 0)
        );
        assert_eq!(
            (
                second.get_category_index(),
                deleted.get_category_index(),
                added.get_category_index()
            ),
            (1, 1, 1)
        );
        assert_eq!(project.clear_categories(), S_OK);
        assert_eq!(project.category_count(), 0);
        assert_eq!(
            (
                second.get_category_index(),
                deleted.get_category_index(),
                added.get_category_index()
            ),
            (0, 0, 0)
        );
    }
}

#[test]
fn json_v2_round_trips_both_layers_and_rebinds_reordered_origins() {
    unsafe {
        let project = create_proofread_project();
        let page = add_page(&project);
        add_translation(&page, "first");
        add_translation(&page, "second");
        assert_eq!(project.set_comment("note".into()), S_OK);
        let translation = document(&project);
        assert_eq!(translation["schema_version"], 2);
        assert_eq!(translation["proofread_mode"], false);
        assert_eq!(translation["pages"][0]["proofread_initialized"], false);
        let loaded = load_proofread_json(&format!("\u{feff}{translation}")).unwrap();
        assert_eq!(document(&loaded), translation);
        let page = output(|out| loaded.get_page(0, out));
        assert_eq!(loaded.enable_proofread_mode(), S_OK);
        assert_eq!(page.move_proofread_label(1, 0), S_OK);
        let edited = proof(&page, 0);
        assert_eq!(edited.set_text("revised".into()), S_OK);
        assert_eq!(edited.set_position(0.75, 1.0), S_OK);
        assert_eq!(edited.set_category_index(1), S_OK);
        assert_eq!(edited.set_proofread_confirmed(true), S_OK);
        assert_eq!(page.remove_proofread_label(1), S_OK);
        assert_eq!(
            page.add_proofread_label(0., 0., 0, "extra".into(), null_mut()),
            S_OK
        );
        let snapshot = document(&loaded);
        let labels = &snapshot["pages"][0]["proofread_labels"];
        assert_eq!(labels[0]["origin_translation_index"], 1);
        assert_eq!(labels[1]["origin_translation_index"], 0);
        assert_eq!(labels[2]["origin_translation_index"], Value::Null);
        let restored = load_proofread_json(&snapshot.to_string()).unwrap();
        assert_eq!(document(&restored), snapshot);
        let page = output(|out| restored.get_page(0, out));
        let edited = proof(&page, 0);
        assert!(page.is_proofread_mode());
        assert!(edited.is_proofread_confirmed());
        assert_eq!(text(|out| edited.get_text(out)), "revised");
        assert_eq!(
            (edited.get_x(), edited.get_y(), edited.get_category_index()),
            (0.75, 1., 1)
        );
        let origin = output(|out| edited.get_origin_translation_label(out));
        assert_eq!(text(|out| origin.get_text(out)), "second");
        let deleted = proof(&page, 1);
        assert!(deleted.is_deleted());
        let origin = output(|out| deleted.get_origin_translation_label(out));
        assert_eq!(text(|out| origin.get_text(out)), "first");
        assert!(proof(&page, 2).is_added());

        let mut uninitialized = translation;
        uninitialized["proofread_mode"] = json!(true);
        let loaded = load_proofread_json(&uninitialized.to_string()).unwrap();
        let page = output(|out| loaded.get_page(0, out));
        assert_eq!(page.proofread_label_count(), 2);
        assert_eq!(document(&loaded)["pages"][0]["proofread_initialized"], true);
    }
}

#[test]
fn json_rejects_unsupported_versions_and_invalid_origins() {
    assert!(matches!(
        load_proofread_json(r#"{"schema_version":1}"#),
        Err(LpFormatError::UnsupportedSchemaVersion(1))
    ));
    let source = json!({"x":0., "y":1., "category_index":0, "text":"origin"});
    let mut derived = source.clone();
    derived["origin_translation_index"] = json!(0);
    let mut outside = derived.clone();
    outside["origin_translation_index"] = json!(1);
    let mut deleted = source.clone();
    deleted["deleted"] = json!(true);
    for invalid in [
        json!([outside]),
        json!([derived, derived]),
        json!([deleted]),
    ] {
        let doc = json!({"schema_version":2,"pages":[{
            "name":"page", "translation_labels":[source], "proofread_labels":invalid
        }]});
        assert!(
            matches!(
                load_proofread_json(&doc.to_string()),
                Err(LpFormatError::InvalidBody(_))
            ),
            "{doc}"
        );
    }
}

#[test]
fn lp_exports_the_active_layer_and_numbers_visible_labels_in_order() {
    let input = "1,0\n-\nA\nB\n-\nnotes\n\n\n>>>>>>>>[page.jpg]<<<<<<<<\n----------------[1]----------------[0.2500,0.5000,1]\nfirst\n\n----------------[2]----------------[0.5000,0.2500,2]\nsecond\n";
    let project = import_proofread_lp_text(input).unwrap();
    unsafe {
        assert!(!project.is_proofread_mode());
        assert_eq!(project.set_name("project".into()), S_OK);
        let page = output(|out| project.get_page(0, out));
        assert_eq!(page.translation_label_count(), 2);
        assert_eq!(page.proofread_label_count(), 0);
        let translation = text(|out| project.export_lp_text(out));
        assert_eq!(translation.trim_end(), input.trim_end());
        assert_eq!(project.enable_proofread_mode(), S_OK);
        assert_eq!(page.remove_proofread_label(0), S_OK);
        assert_eq!(proof(&page, 1).set_text("edited".into()), S_OK);
        assert_eq!(
            page.add_proofread_label(0.25, 0.5, 0, "added".into(), null_mut()),
            S_OK
        );
        let exported = text(|out| project.export_lp_text(out));
        let expected = input
            .replace("[0.2500,0.5000,1]\nfirst", "[0.5000,0.2500,2]\nedited")
            .replace("[0.5000,0.2500,2]\nsecond", "[0.2500,0.5000,1]\nadded");
        assert_eq!(exported.trim_end(), expected.trim_end());
    }
}

#[test]
fn ffi_factories_import_and_load_memory_and_files() {
    let dir = std::env::temp_dir().join(format!(
        "labelplus-proofread-{}-{}",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos()
    ));
    std::fs::create_dir(&dir).unwrap();
    let lp_path = dir.join("page.txt");
    let json_path = dir.join("page.json");
    unsafe {
        assert_eq!(lp_proofread_project_create(null_mut()), E_POINTER);
        let project = output(|out| lp_proofread_project_create(out));
        let name = " 校对\0一 ";
        assert_eq!(project.set_name(name.into()), S_OK);
        let page = add_page(&project);
        add_translation(&page, "ffi");
        assert_eq!(project.enable_proofread_mode(), S_OK);
        let lp = text(|out| project.export_lp_text(out));
        let json = text(|out| project.export_json(out));
        let lp_path = lp_path.to_str().unwrap().into();
        let json_path = json_path.to_str().unwrap().into();
        assert_eq!(project.export_lp_file(lp_path), S_OK);
        assert_eq!(project.save_json_file(json_path), S_OK);
        for imported in [
            output(|out| lp_proofread_project_import_lp_text(lp.as_str().into(), out)),
            output(|out| lp_proofread_project_import_lp_file(lp_path, out)),
        ] {
            assert!(!imported.is_proofread_mode());
            assert_eq!(text(|out| imported.get_name(out)), "");
            assert_eq!(text(|out| imported.export_lp_text(out)), lp);
        }
        for loaded in [
            output(|out| lp_proofread_project_load_json(json.as_str().into(), out)),
            output(|out| lp_proofread_project_load_json_file(json_path, out)),
        ] {
            assert!(loaded.is_proofread_mode());
            assert_eq!(text(|out| loaded.get_name(out)), name);
            assert_eq!(document(&loaded), document(&project));
        }
        let mut out = None;
        assert_eq!(
            lp_proofread_project_import_lp_text("invalid".into(), &mut out),
            LP_E_FORMAT
        );
        assert_eq!(
            lp_proofread_project_load_json("invalid".into(), &mut out),
            LP_E_FORMAT
        );
        let missing = dir.join("missing");
        let path = missing.to_str().unwrap().into();
        assert_eq!(lp_proofread_project_import_lp_file(path, &mut out), LP_E_IO);
        assert_eq!(lp_proofread_project_load_json_file(path, &mut out), LP_E_IO);
    }
    std::fs::remove_file(lp_path).unwrap();
    std::fs::remove_file(json_path).unwrap();
    std::fs::remove_dir(dir).unwrap();
}

//======================================================================================================================
// Project names in the v2 interface and JSON format
//======================================================================================================================
#[test]
fn project_name_methods_follow_the_existing_vtable_slots() {
    type Vtable = <ILpProofreadProject as Interface>::Vtable;
    let slot = size_of::<extern "system" fn()>();
    let base_size = size_of::<<ILpProjectBase as Interface>::Vtable>();
    assert_eq!(base_size, 20 * slot);
    assert_eq!(size_of::<<ILpProject as Interface>::Vtable>(), 24 * slot);
    assert_eq!(offset_of!(Vtable, get_name), 26 * slot);
    assert_eq!(offset_of!(Vtable, set_name), 27 * slot);
}

//----------------------------------------------------------------------------------------------------------------------
#[test]
fn project_name_preserves_utf8_and_returns_an_independent_string() {
    unsafe {
        let project = create_proofread_project();
        assert_eq!(project.get_name(null_mut()), E_POINTER);
        assert_eq!(text(|out| project.get_name(out)), "");
        let name = " 项目\0一 ";
        assert_eq!(project.set_name(name.into()), S_OK);
        let invalid = LpStrSlice {
            ptr: b"\xff".as_ptr(),
            len: 1,
        };
        assert_eq!(project.set_name(invalid), E_INVALIDARG);
        let missing = LpStrSlice {
            ptr: std::ptr::null(),
            len: 1,
        };
        assert_eq!(project.set_name(missing), E_POINTER);
        assert_eq!(document(&project)["name"], name);
        let saved = output(|out| project.get_name(out));
        assert_eq!(project.enable_proofread_mode(), S_OK);
        assert_eq!(project.set_name(LpStrSlice::empty()), S_OK);
        assert_eq!(text(|out| project.get_name(out)), "");
        assert_eq!(saved.to_rust_string(), name);
    }
}

//----------------------------------------------------------------------------------------------------------------------
#[test]
fn json_project_name_is_optional_and_only_used_in_schema_two() {
    let old = load_proofread_json(r#"{"schema_version":2}"#).unwrap();
    assert_eq!(document(&old)["name"], "");
    for invalid in [json!(null), json!([65]), json!(42)] {
        let doc = json!({"schema_version": 2, "name": invalid}).to_string();
        let mut project = None;
        let hr = unsafe { lp_proofread_project_load_json(doc.as_str().into(), &mut project) };
        assert_eq!(hr, LP_E_FORMAT);
        assert!(project.is_none());
    }

    let legacy = load_json(r#"{"schema_version":1,"name":"ignored"}"#).unwrap();
    let json = text(|out| unsafe { legacy.export_json(out) });
    let doc: Value = serde_json::from_str(&json).unwrap();
    assert!(doc.get("name").is_none());
}
