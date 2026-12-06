//! Targeted tests for LeanKeys Rust core upgrades:
//! - P0 hot-path shifted-case allocation fix & Vietnamese syllable preservation
//! - P2 zero-allocation stack FFI (`ime_key_into`, `ime_key_ext_into`)
//! - P2 deterministic double-key escape & auto-restore fixes
//! - P2 `allow_foreign_consonants` / `free_tone` / stroke consistency

use gonhanh_core::data::keys;
use gonhanh_core::engine::{Action, Engine};
use gonhanh_core::utils::type_word;
use gonhanh_core::{
    ime_add_shortcut, ime_clear, ime_clear_shortcuts, ime_init, ime_key_ext_into, ime_key_into,
    ime_method, ImeResult,
};
use serial_test::serial;
use std::ffi::CString;
use std::mem::MaybeUninit;

fn type_physical_events(engine: &mut Engine, events: &[(u16, char, bool, bool)]) -> String {
    let mut screen = String::new();
    for &(key, fallback_ch, caps, shift) in events {
        let result = engine.on_key_ext(key, caps, false, shift);
        if result.action == Action::Send as u8 {
            let bs = result.backspace as usize;
            for _ in 0..bs.min(screen.chars().count()) {
                screen.pop();
            }
            for i in 0..result.count as usize {
                if let Some(ch) = char::from_u32(result.chars[i]) {
                    screen.push(ch);
                }
            }
        } else {
            screen.push(fallback_ch);
        }
    }
    screen
}

// ============================================================
// P0: Shifted-case segment behavior (camelCase vs accidental Shift)
// ============================================================

#[test]
fn shifted_case_camel_case_and_vn_preservation() {
    // camelCase with transformed English prefix ("use" -> "úe" invalid VN) restores cleanly
    let mut e = Engine::new();
    e.set_english_auto_restore(true);
    let use_effect = [
        (keys::U, 'u', false, false),
        (keys::S, 's', false, false),
        (keys::E, 'e', false, false),
        (keys::E, 'E', true, true),
        (keys::F, 'f', false, false),
        (keys::F, 'f', false, false),
        (keys::E, 'e', false, false),
        (keys::C, 'c', false, false),
        (keys::T, 't', false, false),
    ];
    assert_eq!(type_physical_events(&mut e, &use_effect), "useEffect");

    // Accidental mid-word Shift after valid VN syllable with circumflex ("tô" + Shift+I)
    // must NOT silently corrupt "tô" back to English "tooI".
    let mut e2 = Engine::new();
    e2.set_english_auto_restore(true);
    let too_shift_i = [
        (keys::T, 't', false, false),
        (keys::O, 'o', false, false),
        (keys::O, 'o', false, false),
        (keys::I, 'I', true, true),
    ];
    assert_eq!(type_physical_events(&mut e2, &too_shift_i), "tôI");

    // Plain untransformed prefix ("onClick") must NOT emit redundant backspaces on Shift+C
    let mut e3 = Engine::new();
    e3.set_english_auto_restore(true);
    assert_eq!(
        e3.on_key_ext(keys::O, false, false, false).action,
        Action::None as u8
    );
    assert_eq!(
        e3.on_key_ext(keys::N, false, false, false).action,
        Action::None as u8
    );
    let on_c = e3.on_key_ext(keys::C, true, false, true);
    assert_eq!(
        on_c.action,
        Action::None as u8,
        "Untransformed prefix must not send redundant backspace/replace on camelCase boundary"
    );
}

// ============================================================
// P2: Zero-allocation stack FFI (`ime_key_into` / `ime_key_ext_into`)
// ============================================================

#[test]
#[serial]
fn test_ime_key_into_zero_alloc_telex_and_vni() {
    ime_init();
    ime_clear_shortcuts();
    ime_method(0); // Telex

    // Works safely with uninitialized stack memory on Action::None
    let mut out = MaybeUninit::<ImeResult>::uninit();
    let action1 = unsafe { ime_key_into(keys::A, false, false, false, out.as_mut_ptr()) };
    assert_eq!(action1, Action::None as u8);
    unsafe {
        let p = out.as_ptr();
        assert_eq!(std::ptr::addr_of!((*p).action).read(), 0);
        assert_eq!(std::ptr::addr_of!((*p).backspace).read(), 0);
        assert_eq!(std::ptr::addr_of!((*p).count).read(), 0);
    }

    // Applying sắc ('s') writes full result into stack buffer
    let action2 = unsafe { ime_key_into(keys::S, false, false, false, out.as_mut_ptr()) };
    assert_eq!(action2, Action::Send as u8);
    let res = unsafe { out.assume_init() };
    assert_eq!(res.backspace, 1);
    assert_eq!(res.count, 1);
    assert_eq!(res.chars[0], 'á' as u32);

    // Null output pointer is handled safely without crashing
    ime_clear();
    let action_null = unsafe { ime_key_into(keys::A, false, false, false, std::ptr::null_mut()) };
    assert_eq!(action_null, Action::None as u8);

    // VNI Shift+number passthrough via ime_key_into
    ime_clear();
    ime_method(1); // VNI
    let mut vni_out = MaybeUninit::<ImeResult>::uninit();
    let _ = unsafe { ime_key_into(keys::A, false, false, false, vni_out.as_mut_ptr()) };
    let shift_num = unsafe { ime_key_into(keys::N2, false, false, true, vni_out.as_mut_ptr()) };
    assert_eq!(
        shift_num,
        Action::None as u8,
        "VNI Shift+2 should pass through '@' without applying huyền"
    );

    ime_method(0);
    ime_clear();
}

#[test]
#[serial]
fn test_ime_key_ext_into_special_char_shortcut() {
    ime_init();
    ime_clear_shortcuts();
    ime_method(0);

    let trigger = CString::new("√√").unwrap();
    let replacement = CString::new("✅").unwrap();
    unsafe {
        ime_add_shortcut(trigger.as_ptr(), replacement.as_ptr());
    }

    let mut out = MaybeUninit::<ImeResult>::uninit();
    let a1 =
        unsafe { ime_key_ext_into(keys::V, false, false, false, '√' as u32, out.as_mut_ptr()) };
    assert_eq!(a1, Action::None as u8);

    let a2 =
        unsafe { ime_key_ext_into(keys::V, false, false, false, '√' as u32, out.as_mut_ptr()) };
    assert_eq!(a2, Action::Send as u8);
    let res = unsafe { out.assume_init() };
    assert_eq!(res.backspace, 1);
    assert_eq!(res.count, 1);
    assert_eq!(res.chars[0], '✅' as u32);

    ime_clear_shortcuts();
    ime_clear();
}

// ============================================================
// P2: Deterministic double-key escapes & auto-restore fixes
// ============================================================

#[test]
fn test_deterministic_double_key_escapes() {
    let cases = [
        // Previously dropped consumed consonant ('s' / 'd')
        ("chooosing ", "choosing "),
        ("dooodling ", "doodling "),
        // Partial triple-o words escaping to English on space or invalid letter
        ("ooost ", "oost "),
        ("booos ", "boos "),
        ("gooof ", "goof "),
        // Clean escaped buffer containing legitimate English double consonants (-ss-)
        ("powwerlessness ", "powerlessness "),
        // Compound words with two double-key escapes
        ("dowwntowwn ", "downtown "),
        ("coookboook ", "cookbook "),
        ("coookboooks ", "cookbooks "),
        ("vooodooo ", "voodoo "),
        ("beeekeeeping ", "beekeeping "),
        ("beeekeeepers ", "beekeepers "),
        ("gooodloooking ", "goodlooking "),
        ("deeedeee ", "deedee "),
        ("lowwdowwn ", "lowdown "),
        ("lowwbroww ", "lowbrow "),
        ("hooodooo ", "hoodoo "),
        ("teeepeee ", "teepee "),
        ("reeengineeering ", "reengineering "),
        ("powwwoww ", "powwow "),
        // Invalid-VN-prefix muscle-memory double-key escapes
        ("geee ", "gee "),
        ("geeese ", "geese "),
        ("geeek ", "geek "),
        ("ceee ", "cee "),
        ("kuwwait ", "kuwait "),
        ("kawwasaki ", "kawasaki "),
        ("typhooon ", "typhoon "),
        ("tycooon ", "tycoon "),
        ("bylaww ", "bylaw "),
        ("bylawws ", "bylaws "),
        ("lyceee ", "lycee "),
        ("lyddda ", "lydda "),
        ("tyreee ", "tyree "),
        ("kooo ", "koo "),
        ("kaaa ", "kaa "),
        ("sydoww ", "sydow "),
    ];

    for (input, expected) in cases {
        let mut e = Engine::new();
        e.set_method(0);
        e.set_english_auto_restore(true);
        let actual = type_word(&mut e, input);
        assert_eq!(
            actual, expected,
            "[Double-key escape] '{}' -> '{}', expected '{}'",
            input, actual, expected
        );
    }
}

#[test]
fn test_extended_vn_and_acronyms_preserved() {
    let cases = [
        // Extended Vietnamese stroke + repeated vowels (verifies c.stroke fix)
        ("ddiiii ", "điiii "),
        // Issue #211 extended vowels remain intact
        ("aaaa ", "aaa "),
        ("asaaa ", "áaa "),
        ("haraaa ", "hảaa "),
        // Complete Vietnamese triple-o syllables remain intact
        ("booosng ", "boóng "),
        ("gooofng ", "goòng "),
        ("chooongf ", "choòng "),
        ("ooosng ", "oóng "),
        // Known acronyms with triple letters remain intact
        ("aaai ", "aaai "),
        ("ieee ", "ieee "),
    ];

    for (input, expected) in cases {
        let mut e = Engine::new();
        e.set_method(0);
        e.set_english_auto_restore(true);
        let actual = type_word(&mut e, input);
        assert_eq!(
            actual, expected,
            "[Preservation] '{}' -> '{}', expected '{}'",
            input, actual, expected
        );
    }
}

#[test]
fn test_foreign_consonants_and_free_tone_consistency() {
    // Bracket shortcuts & w-shortcut with allow_foreign_consonants enabled
    let mut e = Engine::new();
    e.set_method(0);
    e.set_bracket_shortcut(true);
    e.set_allow_foreign_consonants(true);
    assert_eq!(type_word(&mut e, "f]"), "fư");
    e.clear();
    assert_eq!(type_word(&mut e, "z["), "zơ");
    e.clear();
    assert_eq!(type_word(&mut e, "fw"), "fư");

    // Disabled by default: foreign initials do not convert bracket/w shortcuts
    let mut e_default = Engine::new();
    e_default.set_method(0);
    e_default.set_bracket_shortcut(true);
    assert_eq!(type_word(&mut e_default, "f]"), "f]");
    e_default.clear();
    assert_eq!(type_word(&mut e_default, "fw"), "fw");

    // free_tone enabled allows bracket shortcuts on relaxed consonant prefixes too
    let mut e_free = Engine::new();
    e_free.set_method(0);
    e_free.set_bracket_shortcut(true);
    e_free.set_free_tone(true);
    assert_eq!(type_word(&mut e_free, "f]"), "fư");
}
