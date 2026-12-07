# What fills `__TEXT,__const` (link map, 2026-12-07)

A scratch Release build at the 1.25 commit (arm64 only, `LD_GENERATE_MAP_FILE=YES`, separate
derived-data folder; `dist/` and `build/dd` were not touched) gives per-target link maps.

## Result

App executable, arm64: `__TEXT,__const` = 0x3A3CC8 = 3,816,648 bytes (same figure as the
shipped 1.25 slice).

Of that, `VikeyEngine.o` brings 0x345701 = 3,430,145 bytes. Its symbols:

| Table (vendor/vikey/Engine) | Symbols | Bytes |
|---|---|---:|
| BigramData.h | kBigramKeys 1,745,836 + kBigramOffsets 641,544 + kBigramLogCounts 160,388 | 2,547,768 |
| AutoSwitchData.h | En/Vn Words, Offsets, Scores | 628,885 |
| EnglishFormsData.h | kEnglishFormsWords + kEnglishFormsOffsets | 252,124 |
| everything else | small tables, literals | ~1,400 |

So the 3.4 MB blob is Vikey's autoswitch data, and three quarters of it is the bigram
tie-break table. The universal binary carries it twice (arm64 and x86_64).

## Does LeanKeys use it?

- Bigrams are read only by `asBigramVote` / `asNextPairVote`, called from
  `asShouldRestoreToEnglishCore` and `vAutoSwitchCheckEnglishWord`.
- `asShouldRestoreToEnglishCore` returns at once unless `asEnabled()`, which is
  `vAutoSwitchByTyping`. LeanKeys always sets it to 0: `VikeyEngine.applyOptions` calls
  `lk_vikey_set_options(modernTone, 0, telexStyle)`.
- The shim does not call `vAutoSwitchCheckEnglishWord`, and nothing in LeanKeysKit or
  platforms/macos calls `lk_vikey_word_score`.

So at run time the bigram table is never read. The linker keeps it because the code that
reads it is still reachable from `vKeyHandleEvent` (behind the runtime flag). The
AutoSwitch and EnglishForms tables are read by the same autoswitch scorer; their other
callers were not traced to the end, so treat them as "probably unused", not proven.

Runtime cost is nil: `__TEXT` is mapped lazily and pages that are never touched never become
resident. The cost is download and disk size only.

## Done: the bigram table is left out (same day)

`Package.swift` force-includes `leankeys/VikeyData/NoBigramData.h` (`-include`) into the
VikeyEngine target. It defines `BigramData_h` with empty tables, so Engine.cpp's
`#include "BigramData.h"` is skipped. vendor/vikey is unchanged, and Vikey's own tests still
build with the full table. AutoSwitchData and EnglishForms stay: the dictionary scores may
be read outside auto-switch (Caps Lock names, for one).

## Options considered (vendor/vikey is not edited here)

1. **Upstream compile switch in Vikey** (recommended): wrap the three `#include`s and their
   readers in `#ifndef VIKEY_NO_AUTOSWITCH` (or make the built-in bigram table optional, as the
   run-time `_asBigrams` loader already is for tests). LeanKeys then sets the define in
   the VikeyEngine target of the root `Package.swift`
   (`cxxSettings: [.define("VIKEY_NO_AUTOSWITCH")]`), which is LeanKeys' own file, not an
   upstream one.
2. **Header shadowing from LeanKeys**: a stub on the header search path does not work
   (`#include "BigramData.h"` searches the including file's folder first), but defining the
   include guard first through `-include` does. That is what was done above.
3. **Do nothing**: no speed or memory effect; only the DMG and app size.

The size saved by option 1 was not measured on a DMG: per slice up to 3.43 MB of executable
(2.55 MB bigrams alone), times two in the universal build, less after DMG compression.
