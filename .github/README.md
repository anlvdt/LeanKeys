<h1 align="center">
  <img src="../assets/leankeys-logo.png" alt="LeanKeys Logo" width="128" height="128"><br>
  LeanKeys
</h1>

<p align="center">
  <strong>A lean Vietnamese input method for macOS — accurate, instant, and compatible everywhere.</strong><br>
  No popups, no background bloat, no fighting your keystrokes.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/License-GPL--3.0-blue.svg" alt="License: GPL-3.0">
  <img src="https://img.shields.io/badge/macOS-13%2B%20(Apple%20Silicon%20%26%20Intel)-000000?logo=apple&logoColor=white" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Telex%20%C2%B7%20VNI-supported-green" alt="Telex and VNI">
</p>

---

## Philosophy: Why "Lean"?

Most modern input methods try to automate everything — guessing your language mid-sentence, scanning every text field for spelling underlines, popping up candidate bars, and rewriting words behind your back. At fast typing speeds, those heuristics inevitably misfire, steal navigation keys, add Accessibility latency, and fight the user.

LeanKeys takes the opposite approach and focuses strictly on three essentials:

1. **Accuracy first** — Deterministic Vietnamese input. Automatic language switching, auto-capitalization, and automatic learning are **off by default** so every keystroke behaves predictably.
2. **Zero hot-path bloat** — A dedicated high-priority `CGEventTap` thread, zero-allocation stack FFI (`ime_key_into`), async non-blocking debug logging, and an Accessibility circuit-breaker keep keystroke latency flat even when target apps stall.
3. **Broad app compatibility** — One unified compatibility registry covering browsers, Electron apps, IDEs, GPU terminals, Microsoft Office, Spotlight/Raycast, non-US Latin keyboard layouts, and remote desktop clients.
4. **Intentionally omitted** — No live red-underline spellcheck overlays, no floating predictive text bars hijacking `Tab` / `↓` / `Esc`, and no keystroke-harvesting phrase learners.

---

## Architecture & Engines

LeanKeys does **not** rewrite Vietnamese diacritic composition from scratch — reliable tone placement and edge-case handling depend on tens of thousands of validated words. Instead, LeanKeys uses a **two-tier architecture** that cleanly separates composition rules from the macOS runtime:

### Layer A — Vietnamese Composition Engines (Inherited & Directly Enhanced)
LeanKeys ships two battle-tested open-source engines side by side:
1. **Default Telex Engine — Vikey C++ (`vendor/vikey`, `v1.0.34`, OpenKey lineage)**
   - Upstream C++ code in `vendor/vikey` stays **untouched** for clean upstream tracking, wrapped via `VikeyShim` and `leankeys/LeanKeysKit/Engine/VikeyEngine.swift`.
   - LeanKeys disables `autoSwitch` **by default** (preventing unsolicited English ⇄ Vietnamese flips while typing fast) and mirrors shortcut/Telex toggles consistently.
2. **VNI & Optional Telex Engine — Gõ Nhanh Rust (`core/`, upstream `v1.0.165`)**
   - **Directly enhanced** inside `LEANKEYS-HOOK`-marked blocks (preserving clean upstream syncs):
     - Eliminates unconditional `String` + `HashSet` allocations on every keystroke (`core/src/engine/mod.rs`).
     - Adds zero-allocation stack FFI `ime_key_into` / `ime_key_ext_into` (`core/src/lib.rs`).
     - Fixes **78 double-key escape failures** (e.g., `chooosing` → `choosing`, `dowwntowwn` → `downtowwn`) while maintaining **100.00% (30,337 / 30,337)** canonical Telex & VNI accuracy.

### Layer B — macOS Runtime & Compatibility Engine (Rebuilt & Newly Written for LeanKeys)
This layer governs **latency, smoothness, and cross-app compatibility** — combining modules newly written for LeanKeys with proven patterns from modern 2024–2026 macOS Vietnamese IMEs:
- **Dedicated `CGEventTap` thread/RunLoop + Sleep/Wake/Unlock tap recreation** *(architecture inspired by PHTV, implemented in `platforms/macos/RustBridge.swift`)* — isolates keystroke capture from the Main Thread and SwiftUI.
- **`AppCompatibilityRegistry.swift`** *(newly built)* — single source of truth for browsers, IDEs (Cursor, Antigravity, VS Code, JetBrains, Zed), GPU terminals (Ghostty, iTerm2, Warp, Kitty, WezTerm), Electron apps (Claude Desktop, Slack, Discord, Figma, Notion, Teams, Obsidian), Microsoft Office, and Remote Desktop clients.
- **`AXCircuitBreaker.swift`** *(newly built)* — trips per bundle ID when Accessibility queries time out so slow apps never stall typing.
- **`LayoutKeyMapper.swift`** *(newly built)* — maps non-US Latin keyboard layouts (AZERTY, QWERTZ, Dvorak, Colemak) via `UCKeyTranslate`.
- **Opt-in `Clipboard` injection mode (`TransientType`)** *(newly added, inspired by macKey)* — clean fallback for hostile rich-text and Electron editors.
- **Async `O_APPEND` `DebugLog.swift`** *(rewritten)* and **`SystemConflictDetector.swift`** *(newly built — detects macOS Autocorrect, Inline Prediction, and Apple Telex conflicts)*.

Every upstream modification in `platforms/macos/` or `core/` is tagged with `LEANKEYS-HOOK` and verified by `sync/check-divergence.sh` so LeanKeys can pull upstream engine updates without losing its runtime upgrades.

---

## Key Capabilities

### Typing Accuracy & Full Control
- **Telex & VNI** with modern (`oà`, `uý`) or classic (`òa`, `úy`) tone placement.
- **`W → Ư` and `[ ] → Ơ Ư`** shortcuts supported consistently on both Vikey and Gõ Nhanh engines.
- **Manual word conversion (`⌃⌫`)** — Flip the word you just typed between Vietnamese and raw English keys (`cos` ⇄ `có`, `beer` ⇄ `bể`), preserving trailing punctuation and spaces.
- **Double-key typo recovery (`hocjj⌫` → `học`)** — On by default without any background learning.
- **Central Highlands & ethnic place names** — Proper tone and diacritic handling for words like *Đắk Lắk*, *Krông Búk*, *Cư M'gar*, even when tones are typed after `k`.
- **Optional Laban-style Advanced Telex** (off by default): `cc→ch`, `gg→gi`, `kk→kh`, `nn→ng`, `pp→ph`, `qq→qu`, `tt→th` at word start.
- **Deterministic Text Expansion & Pinned Words** — User-authored snippet table (`Bảng gõ tắt`, with case preservation `vn` → `Việt Nam`, `VN` → `VIỆT NAM` and import/export) plus a static **Pinned Words** (`Từ giữ nguyên`) list for technical terms or English words you never want altered.
- **Strictly opt-in automation** — Automatic language switching, auto-capitalization, stray-Enter key filtering, and undo learning live collapsed under *Settings › Advanced* and stay **off** unless you explicitly enable them.

### Speed & Reliability
- **Isolated `CGEventTap` thread** — Runs on a dedicated `.userInteractive` thread/RunLoop with atomic settings snapshots so SwiftUI updates never jitter typing or trigger `tapDisabledByTimeout`.
- **Resilient AX & tap recovery** — Automatically recreates invalidated event taps on Sleep/Wake/Unlock, bounds AX reads to `AXStringForRange` (`<= 32` UTF-16 units) instead of copying whole documents, checks `AssistiveControl` before scanning windows, and trips `AXCircuitBreaker` on stalling apps.
- **Zero-allocation FFI & async logging** — Stack-allocated `ime_key_into` / `ime_key_ext_into` on every keystroke; opt-in debug logs flush asynchronously via a serial queue with `O_APPEND` and auto-expire after 24 hours.

### Broad App Compatibility
- **Unified App Compatibility Registry** — Pre-tuned profiles for Chromium browsers (Chrome, Arc, Brave, Edge, Vivaldi), Safari, Firefox, Cursor, Antigravity, Claude Desktop, VS Code / Insiders, Windsurf, JetBrains IDEs / Android Studio, Zed, GPU terminals (Ghostty, iTerm2, Warp, Kitty, WezTerm, Alacritty, Rio, Terminal), Slack, Discord, Figma, Notion, Obsidian, Linear, Microsoft Teams, Word/Excel/PowerPoint/OneNote, Zalo, and Remote Desktop clients.
- **Per-App Overrides (`Settings › Apps`)** — Customize Vietnamese ON/OFF state, injection delay slider, or injection method per application, including an opt-in **Clipboard-Paste** mode (`TransientType` + automatic pasteboard restoration) for hostile rich-text or Electron editors. The app picker scans both running apps and installed apps in `/Applications`.
- **Non-US Latin Keyboard Layouts** — `LayoutKeyMapper` translates logical characters via `UCKeyTranslate` for AZERTY, QWERTZ, Dvorak, and Colemak layouts (with zero-cost bypass on standard US/ABC QWERTY).
- **Clear Remote Desktop separation** — Dedicated switches distinguish **outgoing** remote-control clients (composing on a remote machine that lacks a Vietnamese IME) from **incoming** remote sessions (`Session Tap` for RustDesk, AnyDesk, TeamViewer controlling this Mac).
- **macOS Conflict Detector** — Detects active macOS Autocorrect, Inline Predictive Text, and Apple's built-in Vietnamese input source during onboarding and in Settings (with macOS Tahoe 26 Accessibility instructions).

### On-Demand Text & Document Converter (UniKey Toolkit)
Available strictly on demand from the menu bar popover (**Công cụ chữ** — zero background listeners or clipboard polling):
- **Instant clipboard transforms** (`⌘C` → transform → `⌘V`): strip diacritics, `UPPERCASE`, `lowercase`, `Sentence case`, `Title Case`, and charset conversion with automatic source encoding detection and 1-click undo.
- **Full legacy Vietnamese charset support** (two-way with Unicode, tables derived from UniKey): TCVN3 (ABC), VNI Windows / VNI Mac, VIQR, Unicode Compound / CP 1258, HTML entities (`&#7879;`), `\u` escapes, VISCII, VPS, BK HCM 1 & 2, Vietware F & X, ISC — preserving bold/italic/size and font mapping (`.VnTime`, `.VnTimeH`, `VNI-Times` → `Times New Roman`).
- **Batch File Converter (`Chuyển mã`)** — Drag-and-drop conversion for **Word (`.docx`, `.doc`), Excel (`.xlsx`), PowerPoint (`.pptx`), RTF, ODT, PDF (including on-device Vision OCR for scanned PDFs), TXT, CSV, and HTML**; always writes new output files without modifying originals.

---

## Privacy & Security by Design

- **Password & auth fields pass straight through** — Keys bypass the IME in `AXSecureTextField`, password managers (1Password, Bitwarden, KeePassXC, Apple Passwords), and explicit password/OTP/passcode inputs.
- **Terminals & remote desktop clients pass through by default** — Prevents mangling `sudo`, `ssh`, or remote passwords until you explicitly opt in for a specific app.
- **Zero telemetry** — No analytics, no cloud calls (only HTTPS release checks against GitHub).
- **Privacy-safe debug logs** — When enabled manually, logs record only key types/lengths and injection timings — never typed characters — inside `~/Library/Logs/LeanKeys/debug.log` (`0600`) and auto-disable after 24 hours.
- **Hardened Runtime** — Prevents code injection into LeanKeys to hijack its macOS Accessibility permission.

---

## Installation

1. Download the latest `LeanKeys-x.y.dmg` from [Releases](https://github.com/anlvdt/LeanKeys/releases), open it, and drag `LeanKeys.app` into `/Applications`.
2. Because LeanKeys is not Apple-notarized, clear the quarantine attribute on first install:

   ```sh
   xattr -cr /Applications/LeanKeys.app
   ```

3. Open **LeanKeys**, click **Cấp quyền Trợ năng** (Grant Accessibility), and toggle **LeanKeys** on in **System Settings › Privacy & Security › Accessibility** (confirm with Touch ID or password on macOS Tahoe 26 if prompted). LeanKeys relaunches itself ready to type.

> **Important:** Do not run LeanKeys simultaneously with another Vietnamese IME (Gõ Nhanh, Vikey, OpenKey, EVKey, or macOS built-in Vietnamese Telex/VNI). Use LeanKeys' built-in Conflict Detector banner if macOS Autocorrect or Apple Vietnamese is active.

---

## Build & Development

Requires **Xcode** and **Rust** (`rustup` with `aarch64-apple-darwin` and `x86_64-apple-darwin` targets).

```sh
# Initialize the Vikey C++ engine submodule
git submodule update --init vendor/vikey

# Build universal (arm64 + x86_64) app bundle and DMG
leankeys/build.sh --version 1.17 --dmg
```

`leankeys/build.sh` signs the bundle in this order:
1. Developer ID (when `LEANKEYS_SIGN_IDENTITY` and `LEANKEYS_NOTARY_PROFILE` are set).
2. Local `LeanKeys Self-Signed` certificate from your Keychain (created once via `sync/make-signing-cert.sh`, which preserves macOS Accessibility permissions across rebuilds/updates).
3. Ad-hoc signing (hardened runtime enabled).

### Tests & Verification Gates

Enable the pre-push hook once per clone:

```sh
git config core.hooksPath .githooks
```

Manual checks:

```sh
# Rust core tests & lint
cd core && cargo fmt --check && cargo clippy -- -D warnings && cargo test

# SwiftPM unit & privacy-defaults gate tests
swift test

# Upstream hook & privacy checks
./sync/check-divergence.sh v1.0.165
zsh tests/sync/test_check_divergence.sh
zsh tests/privacy/test_debug_log.sh
zsh tests/update/test_swap_script.sh
```

- **Bilingual typing benchmark**: See [tools/mixbench/README.md](../tools/mixbench/README.md).
- **Release checklist**: See [sync/manual-checklist.md](../sync/manual-checklist.md) and `sync/release.sh --dry-run`.

---

## Acknowledgements & License

LeanKeys builds upon these open-source projects:

- **[Gõ Nhanh](https://github.com/khaphanspace/gonhanh.org)** — khaphanspace & Gõ Nhanh contributors (`BSD-3-Clause`)
- **[Vikey](https://github.com/tonyminibot/Vikey)** — Tony Dinh (`GPL-3.0`)
- **[OpenKey](https://github.com/tuyenvm/OpenKey)** — Mai Vũ Tuyên (`GPL-3.0`)
- **[UniKey](https://www.unikey.org)** (Phạm Kim Long) via [ibus-unikey](https://github.com/vn-input/ibus-unikey) — legacy charset conversion tables (`GPL-2.0+`)

See [ACKNOWLEDGEMENTS.md](../ACKNOWLEDGEMENTS.md) for full details. LeanKeys is an independent project and is not affiliated with the upstream projects above.

Licensed under [GPL-3.0](../LICENSE). Upstream Gõ Nhanh components retain their original `BSD-3-Clause` license ([LICENSES/gonhanh-BSD-3.txt](../LICENSES/gonhanh-BSD-3.txt)).
