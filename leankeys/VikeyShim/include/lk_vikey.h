// lk_vikey.h: plain C view of Vikey's VikeyDriver (vendor/vikey/Engine/Driver.h) for Swift.
// One engine per process: Vikey keeps its state in globals.
#ifndef LK_VIKEY_H
#define LK_VIKEY_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct { int deleteCount; int length; uint16_t text[256]; int languageChanged; } lk_edit;

int  lk_vikey_init(void);                       // 1 = ok
void lk_vikey_press(uint16_t macKeyCode, int shift, double now, lk_edit* out);
void lk_vikey_reset_context(void);              // also clears the shim's copy of the current line
// Caps Lock is on for the next lk_vikey_press (a capital typed without Shift). When every letter of a word was typed
// with Caps Lock and Vikey puts its raw capitals back at the break, the shim keeps the Vietnamese word when it is a
// common syllable with no English reading ("BUIF " -> "BÙI ", "USA " stays), as a veto (Backspace twice gives the
// keys back): Vikey alone keeps the marks of all capitals only inside a run.
void lk_vikey_set_caps_lock(int on);
// The next lk_vikey_press, when it is Return/Enter, may finish the word being typed as Space would (Vikey's auto
// switch either way: "dduowcj" -> "được" and back to Vietnamese, "púh" -> "push"), then Return is typed. Off, the
// default, is Vikey D62: Return sends what is on screen (a fix there would remove an address bar's autocompletion).
// Consumed by the next press, like lk_vikey_set_caps_lock.
void lk_vikey_set_fix_at_return(int on);
// Vietnamese words (one per line, any case) that a Caps Lock word keeps even though Vikey's dictionary scores them
// low: family, middle and given names ("bùi", "nguyễn"). Replaces the previous list.
void lk_vikey_set_caps_words(const uint16_t* units, int count);

// Spec 12.1, on by default: Backspace right after a doubled key that undid a mark (Telex "hocjj" shows "hocj")
// gives back the word from before the doubled key ("học") and keeps Vietnamese, in one edit (delete the word,
// type the old one; languageChanged when the language comes back to Vietnamese). Off: Vikey's own Backspace.
void lk_vikey_set_double_key_fix(int on);
// Spec 12.2: Vikey's own fix of a finished word at a break key (English -> Vietnamese "cos " -> "có ", or back to
// English "ít " -> "its "), which Vikey lets the user undo with Backspace twice.
typedef struct {
    uint16_t before[64]; int beforeLength;     // the word on screen before Vikey changed it ("cos", "ít")
    uint16_t after[64];  int afterLength;      // the word Vikey made ("có", "its")
    uint16_t previous[64]; int previousLength; // the word before it on the same line, lower case; may be empty
    uint16_t keys[64]; int keysLength;         // the raw keys that typed the word, lower case; empty when unknown
} lk_fix;
// Called when Vikey has just fixed a word (words over 64 UTF-16 units are never reported). Return 1 to keep `before`:
// the shim undoes the fix inside the engine and types the break key again, all in the one edit the key returns, with
// the language as it was before the key. 0 lets the fix stand.
typedef int (*lk_fix_filter)(const lk_fix* fix);
void lk_vikey_set_fix_filter(lk_fix_filter filter); // NULL = never veto (the default)
// Called at a break key when Vikey made no fix of the word just finished and its raw keys are known (a word with a
// Backspace in it, or pasted, is not): `before` is the word as shown, `after` what converting it gives when that needs no
// rendering (the raw keys, when the word shows something else); EMPTY (afterLength 0) when the word shows its keys as
// typed, since its Telex form is only rendered once the filter returns 1. Also `keys`, `previous`. Return 1 to convert it
// within the break key's own edit (language follows the direction); ⌫⌫ or ⌃⌫ right after gives the word back as Vikey
// had it and queues a LK_UNDO_RULE_REVERSE event at once. A place-name rule of the shim goes first; 0 changes nothing.
typedef int (*lk_convert_filter)(const lk_fix* fix);
void lk_vikey_set_convert_filter(lk_convert_filter filter); // NULL = never convert (the default)
// An undo: the user pressed Backspace twice right after a fix (Vikey puts `before` back; reverse = 0), or right after
// a veto (the shim applies the fix after all: `after` comes back with its language; reverse = 1). `kind`:
//   LK_UNDO_BACKSPACE (0)    Backspace twice, or ⌃⌫ on a word Vikey had just fixed (it undoes the fix, reverse = 0).
//   LK_UNDO_CONVERT (1)      ⌃⌫ on a word Vikey left alone: `before` is what was shown, `after` what ⌃⌫ made, `keys` the
//                            raw keys. Held until the next key, and dropped when ⌃⌫ is pressed again (a change of mind).
//   LK_UNDO_RULE_REVERSE (2) the user undid a conversion a learned rule had made (never held; reverse = 1, switch on
//                            `kind`: `before` is what Vikey showed, `after` what the rule made, `keys` the raw keys).
// The events of kinds 0 and 1 that ⌃⌫ makes are held like 12.2a's: the next key (not ⌃⌫), a reset or a language change
// releases them; ⌃⌫ pressed again drops them.
#define LK_UNDO_BACKSPACE 0
#define LK_UNDO_CONVERT 1
#define LK_UNDO_RULE_REVERSE 2
typedef struct { lk_fix fix; int reverse; int kind; } lk_undo;
// 1 and fills `out` once per undo; 0 when there is none. One slot: a newer undo replaces one not yet taken.
// No lock: call it on the thread that calls lk_vikey_press, right after the press.
int  lk_vikey_take_undo(lk_undo* out);

void lk_vikey_set_language(int vietnamese);     // 1 = Việt, 0 = Anh; a change clears the copy of the line too (same language: no-op)
int  lk_vikey_language(void);
void lk_vikey_set_options(int modernOrthography, int autoSwitch, int telexStyle);
// On by default: a word with a wrong spelling that ends at a break key comes back as typed ("push", "user").
// Off (pure Telex, together with auto switch off): the keys stay Telex ("push " -> "púh ").
void lk_vikey_set_restore_wrong_spelling(int on);

// How common `letters` is as a word, from Vikey's built-in dictionaries (vAutoSwitchWordScore).
// letters: plain ASCII letters, under 39 of them; case is ignored. Anything else (digits, spaces,
// accented letters) scores LK_VIKEY_NOT_A_WORD.
//   vietnamese = 0: the English word list, plus the SCOWL forms it lacks (those score -8).
//   vietnamese = 1: letters are Telex keys, replayed through the engine: "dduowcj" is được.
//     Keys that type no mark ("em", "an", "co", "cam") are looked up as the unaccented word.
//     Teencode words count too (vTeencode is on by default).
// Returns LK_VIKEY_NOT_A_WORD (-1000) when it is not a word. Otherwise 10*log10(occurrences per million):
// a positive score is a word seen more than once per million words; 0 or below is a real but rare word.
// The Vietnamese path runs the engine and restores its state, so call it on the key-handling thread only.
#define LK_VIKEY_NOT_A_WORD (-1000)
int  lk_vikey_word_score(int vietnamese, const char* letters);

// 1 when typing `letters` (plain ASCII letters, under 31, case ignored) in Vietnamese Telex shows exactly
// those letters: no aa/dd/w/tone transform ("sdt" -> 1, "dd" -> 0 (đ), "as" -> 0 (á), "w" -> 0 (ư) in Telex).
// Uses the current Telex style; auto switch is off for the replay. 0 for anything else.
// Main (key-handling) thread only: it replays through the engine's global state. The engine cannot restore
// its private per-word state from outside vendor/, so afterwards the typing context is reset, as after a click
// (lk_vikey_reset_context): the word being typed, Backspace history and look-back are forgotten.
int  lk_vikey_types_as_is(const char* letters);

// The ⌃⌫ key: converts the last word between its Telex form and its raw keys ("có " <-> "cos ", "pú" <-> "pus"), in
// one edit (delete the word and the break characters after it, type the new word and the same breaks; `languageChanged`
// when the language changes: the raw keys are English, the Telex form Vietnamese). The word is the letter run before the
// break characters (Space , . ; ? ! ) ] " ' ”) at the end of the line the shim has followed. 1 and `out` filled when
// there is a word to convert; 0 and an empty `out` when there is none (no word, a line the shim lost track of, a word
// longer than 64 letters, or keys Telex does not change: "sdt", "ok"), and the key then goes through to the app, which
// edits the text itself: a 0 return resets the typing context, as lk_vikey_reset_context does. Pressed
// again with no other key between, it gives the word and language from before the first press back. Main
// (key-handling) thread only: it replays keys through the engine, as lk_vikey_press does.
int  lk_vikey_convert_last_word(double now, lk_edit* out);

// The app changed the case of the word just typed on screen (auto capitalisation: "hà nội " -> "Hà Nội "): the shim's
// copy of the line takes the cased `units` for the last word (before the break characters), so ⌃⌫ converts what is
// on screen. Ignored unless the word there has the same length and the same letters apart from case.
void lk_vikey_set_last_word_case(const uint16_t* units, int length);

// Prefix completions from Vikey's built-in dictionary (`vAutoSwitchCompletions`), sorted best score first.
// vietnamese = 1 searches Telex-keyed Vietnamese syllables; vietnamese = 0 searches English words.
// Returns the number of entries written (up to `maxOut`, capped at 16). Safe with NULL/empty input.
int lk_vikey_completions(int vietnamese, const char* prefix, char out[][32], int* scores, int maxOut);

// Renders ASCII Telex `letters` (under 39 chars) into Unicode UTF-16 `out` using Vikey's word scorer/renderer.
// Returns the rendered UTF-16 unit count when valid, or 0 if not a valid Vietnamese word / invalid input.
// Call on the key-handling thread only.
int lk_vikey_render_telex(const char* letters, uint16_t* out, int maxOut);

// 1 when `lowerAscii` (lowercase, accents removed) is in Vikey's KeepWords list (words people really type: ntn, cta,
// brands), which auto-correct never changes. Binary search; safe with NULL. Any thread.
int lk_vikey_is_keep_word(const char* lowerAscii);

#ifdef __cplusplus
}
#endif

#endif
