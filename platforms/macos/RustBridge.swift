import AppKit
import Carbon
import Foundation
import IOKit
import LeanKeysKit // LEANKEYS-HOOK: engine-dispatch

// MARK: - Accessibility helpers

/// Create a system-wide AX element with a bounded messaging timeout.
///
/// AX attribute queries are synchronous IPC to the *focused* (foreign) app.
/// Without a bound, a slow or busy app — common with Electron apps, or any app
/// queried on the first keystroke right after an app switch — blocks the
/// event-tap callback. If the callback stalls past the OS limit (~1s), macOS
/// disables the tap entirely, killing input in every app until the process is
/// relaunched. Setting the timeout on the system-wide element sets the default
/// for all elements obtained through it. 0.1s is far above normal AX latency
/// (~1-5ms) yet well under the tap timeout, so detection degrades to a fast
/// fallback instead of hanging.
func axSystemWideBounded() -> AXUIElement {
    let element = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(element, 0.1)
    return element
}

// MARK: - Debug Logging

/// Debug logging - only active when ~/Library/Logs/LeanKeys/debug.log exists (DebugLog: no typed text, no character key codes) // LEANKEYS-HOOK: debug-log
/// Enable or disable from Advanced settings // LEANKEYS-HOOK: debug-log
/// PERFORMANCE: isEnabled cached, @autoclosure defers string formatting until needed
private enum Log {
    private static let logPath = DebugLog.path // LEANKEYS-HOOK: debug-log
    private static let lock = NSLock() // LEANKEYS-HOOK: debug-log
    private static var _enabled: Bool?
    private static var perfTimer: Timer?
    private static var keystrokeCount: UInt64 = 0

    static var isEnabled: Bool {
        readIsEnabledLocked() // LEANKEYS-HOOK: debug-log
    }

    /// Call to refresh enabled state (e.g., on app activation)
    static func refresh() {
        // LEANKEYS-HOOK-BEGIN: debug-log
        let on = DebugLog.isOnAfterExpiry()
        lock.withLock { _enabled = on }
        if !on {
            DispatchQueue.main.async {
                lock.withLock {
                    perfTimer?.invalidate()
                    perfTimer = nil
                }
            }
        }
        // LEANKEYS-HOOK-END
    }

    /// Increment keystroke counter (for perf stats)
    static func countKey() {
        lock.withLock { keystrokeCount += 1 } // LEANKEYS-HOOK: debug-log
    }

    private static func write(_ msg: @autoclosure () -> String) {
        guard isEnabled else { return } // LEANKEYS-HOOK: debug-log
        let now = CFAbsoluteTimeGetCurrent()
        let secs = Int(now) % 86400
        let ms = Int((now - floor(now)) * 1000)
        let ts = String(format: "%02d:%02d:%02d.%03d", secs / 3600, (secs / 60) % 60, secs % 60, ms)
        DebugLog.appendLine("[\(ts)] \(msg())\n") // LEANKEYS-HOOK: debug-log
    }

    /// Start periodic performance logging (every 5 min)
    private static func startPerfLogging() {
        // LEANKEYS-HOOK-BEGIN: debug-log
        DispatchQueue.main.async {
            guard lock.withLock({ perfTimer == nil }) else { return }
            logPerf() // Log immediately on start
            let timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { _ in
                guard DebugLog.isOnAfterExpiry() else {
                    refresh()
                    return
                }
                logPerf()
            }
            lock.withLock { perfTimer = timer }
        }
        // LEANKEYS-HOOK-END
    }

    /// Log memory/thread stats
    private static func logPerf() {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            let mb = Double(info.resident_size) / 1024 / 1024
            let count = lock.withLock { keystrokeCount } // LEANKEYS-HOOK: debug-log
            write("P: RAM=\(String(format: "%.1f", mb))MB keys=\(count)") // LEANKEYS-HOOK: debug-log
        }
    }

    static func key(_ code: UInt16, _ result: @autoclosure () -> String) {
        guard isEnabled else { return }; countKey(); write("K:\(DebugLog.keyLabel(code)) → \(result())") // LEANKEYS-HOOK: debug-log
    }

    static func method(_ name: @autoclosure () -> String) {
        guard isEnabled else { return }; write("M: \(name())")
    }

    static func info(_ msg: @autoclosure () -> String) {
        guard isEnabled else { return }; write("I: \(msg())")
    }

    static func queue(_ msg: @autoclosure () -> String) {
        guard isEnabled else { return }; write("Q: \(msg())")
    }
}

// MARK: - Constants

private enum KeyCode {
    // Navigation keys
    static let backspace: CGKeyCode = 0x33
    static let forwardDelete: CGKeyCode = 0x75
    static let leftArrow: CGKeyCode = 0x7B
    static let rightArrow: CGKeyCode = 0x7C
    static let downArrow: CGKeyCode = 0x7D
    static let upArrow: CGKeyCode = 0x7E
    static let home: CGKeyCode = 0x73
    static let end: CGKeyCode = 0x77
    static let pageUp: CGKeyCode = 0x74
    static let pageDown: CGKeyCode = 0x79
    static let space: CGKeyCode = 0x31
    static let tab: CGKeyCode = 0x30
    static let returnKey: CGKeyCode = 0x24
    static let enter: CGKeyCode = 0x4C
    static let esc: CGKeyCode = 0x35

    // Punctuation keys
    static let dot: CGKeyCode = 0x2F
    static let comma: CGKeyCode = 0x2B
    static let slash: CGKeyCode = 0x2C
    static let semicolon: CGKeyCode = 0x29
    static let quote: CGKeyCode = 0x27
    static let lbracket: CGKeyCode = 0x21
    static let rbracket: CGKeyCode = 0x1E
    static let backslash: CGKeyCode = 0x2A
    static let minus: CGKeyCode = 0x1B
    static let equal: CGKeyCode = 0x18
    static let backquote: CGKeyCode = 0x32

    // Number keys (shifted = !@#$%^&*())
    static let n0: CGKeyCode = 0x1D
    static let n1: CGKeyCode = 0x12
    static let n2: CGKeyCode = 0x13
    static let n3: CGKeyCode = 0x14
    static let n4: CGKeyCode = 0x15
    static let n5: CGKeyCode = 0x17
    static let n6: CGKeyCode = 0x16
    static let n7: CGKeyCode = 0x1A
    static let n8: CGKeyCode = 0x1C
    static let n9: CGKeyCode = 0x19
}

/// Check if key is a break key (space, punctuation, arrows, etc.)
/// When shift=true, also treat number keys as break (they produce !@#$%^&*())
private func isBreakKey(_ keyCode: CGKeyCode, shift: Bool) -> Bool {
    if standardBreakKeys.contains(keyCode) { // LEANKEYS-HOOK: engine-dispatch (file-scope set: no allocation per key)
        return true
    }

    // Shifted number keys produce symbols: !@#$%^&*()
    if shift {
        return numberKeys.contains(keyCode) // LEANKEYS-HOOK: engine-dispatch (file-scope set: no allocation per key)
    }

    return false
}
// LEANKEYS-HOOK-BEGIN: engine-dispatch
// Built once: Gõ Nhanh built both sets inside isBreakKey, which runs on every key the engine answers.
/// Standard break keys: space, tab, return, arrows, punctuation.
private let standardBreakKeys: Set<CGKeyCode> = [
    KeyCode.space, KeyCode.tab, KeyCode.returnKey, KeyCode.enter, KeyCode.esc,
    KeyCode.leftArrow, KeyCode.rightArrow, KeyCode.upArrow, KeyCode.downArrow,
    KeyCode.dot, KeyCode.comma, KeyCode.slash, KeyCode.semicolon, KeyCode.quote,
    KeyCode.lbracket, KeyCode.rbracket, KeyCode.backslash, KeyCode.minus,
    KeyCode.equal, KeyCode.backquote,
]
/// Number keys: with Shift they type !@#$%^&*().
private let numberKeys: Set<CGKeyCode> = [
    KeyCode.n0, KeyCode.n1, KeyCode.n2, KeyCode.n3, KeyCode.n4,
    KeyCode.n5, KeyCode.n6, KeyCode.n7, KeyCode.n8, KeyCode.n9,
]
// LEANKEYS-HOOK-END

// MARK: - Injection Method

private enum InjectionMethod {
    case fast // Default: backspace + text with minimal delays
    case slow // Terminals/Electron: backspace + text with higher delays
    case charByChar // Safari Google Docs: backspace + text character-by-character
    case selection // Browser address bars: Shift+Left select + type replacement
    case axDirect // Spotlight primary: AX API direct text manipulation (macOS 13+)
    case emptyCharPrefix // Browser address bars: empty char to break autocomplete + extra backspace
    case syncProxy // Games: synchronous injection via CGEventTapPostEvent(proxy)
    case clipboard // Opt-in pasteboard injection with TransientType + restore // LEANKEYS-HOOK: engine-dispatch
    case passthrough // iPhone Mirroring: pass through all keys (remote device handles input)
}

// MARK: - Text Injector

/// Handles text injection with proper sequencing to prevent race conditions
private class TextInjector {
    static let shared = TextInjector()

    /// Lock to serialize text injections across threads without main-thread semaphore deadlock // LEANKEYS-HOOK: engine-dispatch
    private let injectionLock = NSLock() // LEANKEYS-HOOK: engine-dispatch

    private init() {}

    /// Post break key (Enter, punctuation) synthetically after text injection
    /// Used for auto-restore to ensure correct event ordering
    func postBreakKey(keyCode: CGKeyCode, shift: Bool, flags: CGEventFlags = []) { // LEANKEYS-HOOK: engine-dispatch
        guard let src = CGEventSource(stateID: .privateState) else { return }
        var preserved = flags.intersection([.maskShift, .maskAlternate, .maskControl, .maskCommand, .maskAlphaShift]) // LEANKEYS-HOOK: engine-dispatch
        if shift { preserved.insert(.maskShift) } // LEANKEYS-HOOK: engine-dispatch
        postKey(keyCode, source: src, flags: preserved) // LEANKEYS-HOOK: engine-dispatch
    }

    /// Inject text replacement synchronously (blocks until complete)
    func injectSync(bs: Int, text: String, method: InjectionMethod, delays: (UInt32, UInt32, UInt32), proxy: CGEventTapProxy) {
        injectionLock.lock() // LEANKEYS-HOOK: engine-dispatch
        defer { injectionLock.unlock() } // LEANKEYS-HOOK: engine-dispatch

        switch method {
        case .selection:
            injectViaSelection(bs: bs, text: text, delays: delays)
        case .axDirect:
            injectViaAXWithFallback(bs: bs, text: text, proxy: proxy)
        case .emptyCharPrefix:
            injectViaBackspace(bs: bs, text: text, delays: delays, emptyCharPrefix: true)
        case .charByChar:
            injectViaBackspace(bs: bs, text: text, delays: delays, charByChar: true)
        case .slow, .fast:
            injectViaBackspace(bs: bs, text: text, delays: delays)
        case .syncProxy:
            injectViaProxy(bs: bs, text: text, proxy: proxy)
        case .clipboard: // LEANKEYS-HOOK: engine-dispatch
            injectViaClipboard(bs: bs, text: text, delays: delays) // LEANKEYS-HOOK: engine-dispatch
        case .passthrough:
            // Should not reach here - passthrough is handled in keyboard callback
            break
        }

        // LEANKEYS-HOOK-BEGIN: engine-dispatch
        // Settle time from LeanKeysKit: 1 ms fast, 8 ms slow, 5 ms others, tuned per app via AppCompatibilityRegistry/InjectionTuning.
        usleep(InjectionTuning.settleMicros(method == .fast ? .fast : method == .slow ? .slow : .other, name: DetectionCache.name, bundleID: DetectionCache.bundleID))
        // LEANKEYS-HOOK-END
    }

    // LEANKEYS-HOOK-BEGIN: engine-dispatch
    /// Opt-in clipboard-paste injection: saves NSPasteboard.general items, writes replacement text tagged with
    /// TransientType & ConcealedType so clipboard managers ignore it, sends backspaces + Cmd+V, and restores the
    /// original pasteboard asynchronously if unmodified.
    private static let pasteboardRestoreQueue = DispatchQueue(label: "io.github.anlvdt.leankeys.pasteboard-restore", qos: .utility)
    private static let clipboardChain = ClipboardRestoreChain<[[NSPasteboard.PasteboardType: Data]]>()
    private static let transientPasteboardType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private static let concealedPasteboardType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    private static let autoGeneratedPasteboardType = NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType")
    /// Lightweight, non-promised pasteboard types snapshotted for restore (avoids stalling on large images/Office lazy promises).
    private static let snapshotPasteboardTypes: [NSPasteboard.PasteboardType] = [.string, .rtf, .html, .tabularText, .URL, .fileURL]
    private static let maxSnapshotBytes = 1_048_576

    private func injectViaClipboard(bs: Int, text: String, delays: (UInt32, UInt32, UInt32)) {
        guard let src = CGEventSource(stateID: .privateState) else { return }

        if bs > 0 {
            let bsDelay = delays.0 > 0 ? delays.0 : 1000
            for _ in 0 ..< bs {
                postKey(KeyCode.backspace, source: src)
                usleep(bsDelay)
            }
            usleep(delays.1 > 0 ? delays.1 : 3000)
        }

        guard !text.isEmpty else { return }

        let pb = NSPasteboard.general
        let token = Self.clipboardChain.performPaste(
            currentChangeCount: { pb.changeCount },
            snapshot: {
                var totalBytes = 0
                return (pb.pasteboardItems ?? []).compactMap { item in
                    var copy: [NSPasteboard.PasteboardType: Data] = [:]
                    for type in Self.snapshotPasteboardTypes where item.types.contains(type) {
                        if let data = item.data(forType: type) {
                            totalBytes += data.count
                            if totalBytes > Self.maxSnapshotBytes { return nil }
                            copy[type] = data
                        }
                    }
                    return copy.isEmpty ? nil : copy
                }
            },
            write: {
                let item = NSPasteboardItem()
                item.setString(text, forType: .string)
                item.setData(Data(), forType: Self.transientPasteboardType)
                item.setData(Data(), forType: Self.concealedPasteboardType)
                item.setData(Data(), forType: Self.autoGeneratedPasteboardType)
                pb.clearContents()
                pb.writeObjects([item])
                return pb.changeCount
            }
        )

        // Cmd+V mapped to the physical key that produces 'v' on the active layout (fixes Dvorak).
        let vKey = LayoutKeyMapper.shared.physicalKeyCode(forLogicalASCII: "v") ?? 0x09
        postKey(vKey, source: src, flags: .maskCommand)

        Self.pasteboardRestoreQueue.asyncAfter(deadline: .now() + 0.12) {
            Self.clipboardChain.performRestore(token, currentChangeCount: { pb.changeCount }) { savedItems in
                let restored: [NSPasteboardItem] = savedItems.compactMap { dict in
                    guard !dict.isEmpty else { return nil }
                    let restoredItem = NSPasteboardItem()
                    for (type, data) in dict {
                        restoredItem.setData(data, forType: type)
                    }
                    return restoredItem
                }
                pb.clearContents()
                if !restored.isEmpty {
                    pb.writeObjects(restored)
                }
            }
        }
    }
    // LEANKEYS-HOOK-END
    // MARK: - Injection Methods

    /// Standard backspace injection: delete N chars, then type replacement
    /// - charByChar: character-by-character mode (slower but more reliable for Safari Google Docs)
    /// - emptyCharPrefix: send empty char (U+202F) first to break autocomplete highlight (for browser address bars)
    private func injectViaBackspace(bs: Int, text: String, delays: (UInt32, UInt32, UInt32), charByChar: Bool = false, emptyCharPrefix: Bool = false) {
        guard let src = CGEventSource(stateID: .privateState) else {
            Log.info("inject FAILED: no event source")
            return
        }

        let startTime = Log.isEnabled ? CFAbsoluteTimeGetCurrent() : 0
        var bs = bs

        // Empty char prefix: send U+202F to break autocomplete highlight, then +1 backspace
        if emptyCharPrefix {
            let emptyChar: [UniChar] = [0x202F]
            if let dn = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: true),
               let up = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: false)
            {
                dn.setIntegerValueField(.eventSourceUserData, value: kEventMarker)
                up.setIntegerValueField(.eventSourceUserData, value: kEventMarker)
                dn.keyboardSetUnicodeString(stringLength: 1, unicodeString: emptyChar)
                up.keyboardSetUnicodeString(stringLength: 1, unicodeString: emptyChar)
                dn.flags = []; up.flags = [] // LEANKEYS-HOOK: engine-dispatch
                dn.post(tap: .cgSessionEventTap)
                up.post(tap: .cgSessionEventTap)
            }
            usleep(delays.0 > 0 ? delays.0 : 1000)
            bs += 1 // +1 to also delete the empty char
        }

        for _ in 0 ..< bs {
            postKey(KeyCode.backspace, source: src)
            usleep(delays.0)
        }
        if bs > 0 {
            usleep(delays.1)
        }

        let chunks = postText(text, source: src, delay: delays.2, chunkSize: charByChar ? 1 : 20)

        if Log.isEnabled {
            let elapsed = (CFAbsoluteTimeGetCurrent() - startTime) * 1000
            let expected = (Double(bs) * Double(delays.0) + (bs > 0 ? Double(delays.1) : 0) + Double(chunks) * Double(delays.2)) / 1000
            Log.info("inject done: bs=\(bs) chunks=\(chunks) time=\(String(format: "%.1f", elapsed))ms expect=\(String(format: "%.1f", expected))ms")
        }
    }

    /// Synchronous proxy injection: uses CGEventTapPostEvent(proxy) for zero-delay delivery
    /// Events are injected directly into the event tap pipeline, guaranteeing correct ordering
    private func injectViaProxy(bs: Int, text: String, proxy: CGEventTapProxy) {
        guard let src = CGEventSource(stateID: .privateState) else { return }

        for _ in 0 ..< bs {
            postKey(KeyCode.backspace, source: src, proxy: proxy)
        }

        postText(text, source: src, proxy: proxy)
    }

    /// Selection injection: Shift+Left to select, then type replacement (for browser address bars)
    /// For backspace-only (text empty): use backspace to properly delete spaces/punctuation
    /// For text replacement: use Shift+Left to select (normal behavior)
    private func injectViaSelection(bs: Int, text: String, delays: (UInt32, UInt32, UInt32)) {
        guard let src = CGEventSource(stateID: .privateState) else { return }

        let (selDelay, waitDelay, textDelay) = InjectionTuning.selectionWaits(name: DetectionCache.name, delays) // LEANKEYS-HOOK: engine-dispatch (sel:prosemirror waits zero; others keep 1 + 3 + 2 ms for 0)

        if bs > 0 {
            // If text is empty (backspace-only, no replacement), use backspace to properly delete spaces/punctuation
            // This fixes issue where Shift+Left selects space instead of deleting it
            if text.isEmpty {
                // Backspace-only: use backspace for all deletions
                for _ in 0 ..< bs {
                    postKey(KeyCode.backspace, source: src)
                    usleep(selDelay)
                }
            } else {
                // Text replacement: use Shift+Left to select (normal selection method)
                for _ in 0 ..< bs {
                    postKey(KeyCode.leftArrow, source: src, flags: .maskShift)
                    usleep(selDelay)
                }
            }
            usleep(waitDelay)
        }

        postText(text, source: src, delay: textDelay)
    }

    /// Autocomplete injection: Forward Delete to clear suggestion, then backspace + text via proxy
    /// Used for Spotlight where autocomplete auto-selects suggestion text after cursor
    private func injectViaAutocomplete(bs: Int, text: String, proxy: CGEventTapProxy) {
        guard let src = CGEventSource(stateID: .privateState) else { return }

        // Forward Delete clears auto-selected suggestion
        postKey(KeyCode.forwardDelete, source: src, proxy: proxy)
        usleep(3000)

        // Backspaces remove typed characters
        for _ in 0 ..< bs {
            postKey(KeyCode.backspace, source: src, proxy: proxy)
            usleep(1000)
        }
        if bs > 0 {
            usleep(5000)
        }

        // Type replacement text
        postText(text, source: src, proxy: proxy)
    }

    /// AX API injection: Directly manipulate text field via Accessibility API
    /// Used for Spotlight/Arc where synthetic keyboard events are unreliable due to autocomplete
    /// Returns true if successful, false if caller should fallback to synthetic events
    func injectViaAX(bs: Int, text: String) -> Bool {
        // LEANKEYS-HOOK-BEGIN: engine-dispatch
        let axBundleID = DetectionCache.bundleID ?? HotPathState.frontmostBundleID
        let axStart = CFAbsoluteTimeGetCurrent()
        guard AXCircuitBreaker.shared.shouldAllow(bundleID: axBundleID) else {
            Log.info("AX: circuit open for \(axBundleID ?? "nil")")
            return false
        }
        // LEANKEYS-HOOK-END
        // Get focused element
        let systemWide = axSystemWideBounded()
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let ref = focusedRef
        else {
            AXCircuitBreaker.shared.recordFailure(bundleID: axBundleID) // LEANKEYS-HOOK: engine-dispatch
            Log.info("AX: no focus")
            return false
        }
        let axEl = ref as! AXUIElement

        // Read current text value
        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axEl, kAXValueAttribute as CFString, &valueRef) == .success else {
            AXCircuitBreaker.shared.recordFailure(bundleID: axBundleID) // LEANKEYS-HOOK: engine-dispatch
            Log.info("AX: no value")
            return false
        }
        let fullText = (valueRef as? String) ?? ""

        // Read cursor position and selection
        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axEl, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
              let axRange = rangeRef
        else {
            AXCircuitBreaker.shared.recordFailure(bundleID: axBundleID) // LEANKEYS-HOOK: engine-dispatch
            Log.info("AX: no range")
            return false
        }
        var range = CFRange()
        guard AXValueGetValue(axRange as! AXValue, .cfRange, &range), range.location >= 0 else {
            Log.info("AX: bad range")
            return false
        }

        let cursor = range.location
        let selection = range.length

        // LEANKEYS-HOOK-BEGIN: engine-dispatch
        // Safe UTF-16 mid-text slicing and post-NFC cursor computation (fixes suffix duplication & NFD cursor drift).
        let replaced = AXTextReplacement.apply(
            fullText: fullText,
            cursorUTF16: cursor,
            selectionUTF16: selection,
            backspace: bs,
            insert: text
        )
        let newText = replaced.newText
        // LEANKEYS-HOOK-END

        // Write new value
        guard AXUIElementSetAttributeValue(axEl, kAXValueAttribute as CFString, newText as CFTypeRef) == .success else {
            AXCircuitBreaker.shared.recordFailure(bundleID: axBundleID) // LEANKEYS-HOOK: engine-dispatch
            Log.info("AX: write failed")
            return false
        }

        // Update cursor to end of inserted text (use post-NFC UTF-16 offset) // LEANKEYS-HOOK: engine-dispatch
        var newCursor = CFRange(location: replaced.newCursorUTF16, length: 0) // LEANKEYS-HOOK: engine-dispatch
        if let newRange = AXValueCreate(.cfRange, &newCursor) {
            AXUIElementSetAttributeValue(axEl, kAXSelectedTextRangeAttribute as CFString, newRange)
        }

        AXCircuitBreaker.shared.record(bundleID: axBundleID, succeeded: true, elapsedMs: (CFAbsoluteTimeGetCurrent() - axStart) * 1000) // LEANKEYS-HOOK: engine-dispatch (a slow write counts, audit 2026-12-07)
        return true
    }

    /// Try AX injection with retries, fallback to synthetic events if all fail
    /// Spotlight can be busy searching, causing AX API to fail temporarily
    func injectViaAXWithFallback(bs: Int, text: String, proxy: CGEventTapProxy) {
        // Try AX API up to 3 times (Spotlight might be busy)
        let retryStart = CFAbsoluteTimeGetCurrent() // LEANKEYS-HOOK: engine-dispatch (retries bounded in time, audit 2026-12-07)
        for attempt in 0 ..< AXInjectRetry.maxAttempts { // LEANKEYS-HOOK: engine-dispatch
            let axBundleID = DetectionCache.bundleID ?? HotPathState.frontmostBundleID // LEANKEYS-HOOK: engine-dispatch
            guard AXInjectRetry.mayTry(attempt: attempt, elapsedMs: (CFAbsoluteTimeGetCurrent() - retryStart) * 1000, // LEANKEYS-HOOK: engine-dispatch
                                       allowed: !AXCircuitBreaker.shared.isOpen(bundleID: axBundleID)) else { break } // LEANKEYS-HOOK: engine-dispatch
            if attempt > 0 {
                usleep(AXInjectRetry.pauseMicros) // LEANKEYS-HOOK: engine-dispatch
            }
            if injectViaAX(bs: bs, text: text) {
                return // Success!
            }
        }

        // All AX attempts failed - fallback to autocomplete method
        Log.info("AX: fallback to autocomplete")
        injectViaAutocomplete(bs: bs, text: text, proxy: proxy)
    }

    // MARK: - Helpers

    /// Post a single key press event
    private func postKey(_ keyCode: CGKeyCode, source: CGEventSource, flags: CGEventFlags = [], proxy: CGEventTapProxy? = nil) {
        guard let dn = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else { return }
        dn.setIntegerValueField(.eventSourceUserData, value: kEventMarker)
        up.setIntegerValueField(.eventSourceUserData, value: kEventMarker)
        // Always set flags: an event from a reused source inherits its last modifiers (Shift+Fn after the selection's Shift+Left), // LEANKEYS-HOOK: engine-dispatch
        // and a stray Fn turns Backspace into Forward Delete. // LEANKEYS-HOOK: engine-dispatch
        dn.flags = flags; up.flags = flags // LEANKEYS-HOOK: engine-dispatch

        if let proxy {
            dn.tapPostEvent(proxy)
            up.tapPostEvent(proxy)
        } else {
            dn.post(tap: .cgSessionEventTap)
            up.post(tap: .cgSessionEventTap)
        }
    }

    /// Post text in chunks (CGEvent has 20-char limit)
    /// Set chunkSize=1 for character-by-character mode (slower but more reliable for some apps)
    /// Handles newline characters by sending Return key events (Issue #343)
    /// Returns number of chunks posted
    @discardableResult
    private func postText(_ text: String, source: CGEventSource, delay: UInt32 = 0, proxy: CGEventTapProxy? = nil, chunkSize: Int = 20) -> Int {
        // Fast path: no newlines (99%+ of calls) — skip split allocation
        guard text.contains("\n") else {
            return postTextSegment(text, source: source, delay: delay, proxy: proxy, chunkSize: chunkSize)
        }
        // Split text on newlines, send Return key between segments (Issue #343)
        let segments = text.split(separator: "\n", omittingEmptySubsequences: false)
        var totalChunks = 0

        for (i, segment) in segments.enumerated() {
            // Send text segment
            if !segment.isEmpty {
                totalChunks += postTextSegment(String(segment), source: source, delay: delay, proxy: proxy, chunkSize: chunkSize)
            }
            // Send Return key between segments (not after the last one)
            if i < segments.count - 1 {
                postKey(KeyCode.returnKey, source: source, proxy: proxy)
                if delay > 0 {
                    usleep(delay)
                }
                totalChunks += 1
            }
        }
        return totalChunks
    }

    /// Post a text segment (no newlines) in chunks
    @discardableResult
    private func postTextSegment(_ text: String, source: CGEventSource, delay: UInt32 = 0, proxy: CGEventTapProxy? = nil, chunkSize: Int = 20) -> Int {
        let utf16 = Array(text.utf16)
        var offset = 0
        var chunkNum = 0

        while offset < utf16.count {
            let end = min(offset + chunkSize, utf16.count)
            let chunk = Array(utf16[offset ..< end])
            chunkNum += 1

            guard let dn = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
            else {
                Log.info("postText FAILED: chunk \(chunkNum)")
                break
            }
            dn.setIntegerValueField(.eventSourceUserData, value: kEventMarker)
            up.setIntegerValueField(.eventSourceUserData, value: kEventMarker)
            dn.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
            up.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
            // Text rides on virtual key 0 (the A key): an inherited Fn makes it Fn+A, which opens Spotlight on macOS 26. // LEANKEYS-HOOK: engine-dispatch
            dn.flags = []; up.flags = [] // LEANKEYS-HOOK: engine-dispatch

            if let proxy {
                dn.tapPostEvent(proxy)
                up.tapPostEvent(proxy)
            } else {
                dn.post(tap: .cgSessionEventTap)
                up.post(tap: .cgSessionEventTap)
            }
            if delay > 0 {
                usleep(delay)
            }
            offset = end
        }
        return chunkNum
    }
}

// MARK: - FFI (Rust Bridge)

/// FFI result struct - must match Rust `Result` struct layout exactly
/// Size: 256 UInt32 chars (1024 bytes) + 4 bytes = 1028 bytes
/// Max replacement: 255 UTF-32 codepoints (Vietnamese diacritics = 1 each)
private struct ImeResult {
    /// 256 UInt32 values for UTF-32 codepoints (matches core/src/engine/buffer.rs MAX)
    /// 32 lines × 8 values = 256 total
    var chars: (
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 1
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 2
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 3
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 4
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 5
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 6
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 7
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 8
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 9
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 10
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 11
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 12
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 13
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 14
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 15
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 16
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 17
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 18
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 19
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 20
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 21
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 22
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 23
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 24
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 25
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 26
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 27
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 28
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 29
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 30
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, // 31
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32 // 32
    )
    var action: UInt8
    var backspace: UInt8
    var count: UInt8
    var flags: UInt8 // bit 0: key_consumed
}

private let FLAG_KEY_CONSUMED: UInt8 = 0x01 // Key was consumed by shortcut, don't pass through

@_silgen_name("ime_init") private func ime_init()
// LEANKEYS-HOOK-BEGIN: engine-dispatch
@_silgen_name("ime_key_into") private func ime_key_into(_ key: UInt16, _ caps: Bool, _ ctrl: Bool, _ shift: Bool, _ out: UnsafeMutablePointer<ImeResult>) -> UInt8
@_silgen_name("ime_key_ext_into") private func ime_key_ext_into(_ key: UInt16, _ caps: Bool, _ ctrl: Bool, _ shift: Bool, _ shiftChar: UInt32, _ out: UnsafeMutablePointer<ImeResult>) -> UInt8
// LEANKEYS-HOOK-END
@_silgen_name("ime_key_ext") private func ime_key_ext(_ key: UInt16, _ caps: Bool, _ ctrl: Bool, _ shift: Bool) -> UnsafeMutablePointer<ImeResult>?
@_silgen_name("ime_key_with_char") private func ime_key_with_char(_ key: UInt16, _ caps: Bool, _ ctrl: Bool, _ shift: Bool, _ charCode: UInt32) -> UnsafeMutablePointer<ImeResult>?
@_silgen_name("ime_method") private func ime_method(_ method: UInt8)
@_silgen_name("ime_enabled") private func ime_enabled(_ enabled: Bool)
@_silgen_name("ime_skip_w_shortcut") private func ime_skip_w_shortcut(_ skip: Bool)
@_silgen_name("ime_bracket_shortcut") private func ime_bracket_shortcut(_ enabled: Bool)
@_silgen_name("ime_esc_restore") private func ime_esc_restore(_ enabled: Bool)
@_silgen_name("ime_free_tone") private func ime_free_tone(_ enabled: Bool)
@_silgen_name("ime_modern") private func ime_modern(_ modern: Bool)
@_silgen_name("ime_english_auto_restore") private func ime_english_auto_restore(_ enabled: Bool)
@_silgen_name("ime_auto_capitalize") private func ime_auto_capitalize(_ enabled: Bool)
@_silgen_name("ime_allow_foreign_consonants") private func ime_allow_foreign_consonants(_ enabled: Bool)
@_silgen_name("ime_clear") private func ime_clear()
@_silgen_name("ime_clear_all") private func ime_clear_all()
@_silgen_name("ime_free") private func ime_free(_ result: UnsafeMutablePointer<ImeResult>?)

// Shortcut FFI
@_silgen_name("ime_add_shortcut") private func ime_add_shortcut(_ trigger: UnsafePointer<CChar>?, _ replacement: UnsafePointer<CChar>?)
@_silgen_name("ime_remove_shortcut") private func ime_remove_shortcut(_ trigger: UnsafePointer<CChar>?)
@_silgen_name("ime_clear_shortcuts") private func ime_clear_shortcuts()

/// Word Restore FFI
@_silgen_name("ime_restore_word") private func ime_restore_word(_ word: UnsafePointer<CChar>?)

// MARK: - RustBridge (Public API)

class RustBridge {
    private static let rustLock = NSRecursiveLock() // LEANKEYS-HOOK: engine-dispatch (serializes Rust global state across dedicated EventTap thread & Main Thread)
    // LEANKEYS-HOOK-BEGIN: engine-dispatch
    /// Reusable FFI result buffer protected by `rustLock`: zero heap allocations and zero per-keystroke 1028B zero-init.
    private static let resultBuffer: UnsafeMutablePointer<ImeResult> = {
        let ptr = UnsafeMutablePointer<ImeResult>.allocate(capacity: 1)
        memset(ptr, 0, MemoryLayout<ImeResult>.size)
        return ptr
    }()
    // LEANKEYS-HOOK-END
    private static var isInitialized = false

    static func initialize() {
        rustLock.lock() // LEANKEYS-HOOK: engine-dispatch
        defer { rustLock.unlock() } // LEANKEYS-HOOK: engine-dispatch
        guard !isInitialized else { return }
        ime_init()
        isInitialized = true
    }
    static func refreshDebugLog() { Log.refresh() } // LEANKEYS-HOOK: debug-log

    /// Process a keystroke. Returns (backspace, chars, keyConsumed) or nil if no action.
    ///
    /// - Parameters:
    ///   - keyCode: macOS virtual keycode
    ///   - caps: true if CapsLock/Shift is active
    ///   - ctrl: true if Cmd/Ctrl is pressed (bypasses IME)
    ///   - shift: true if Shift is pressed
    ///   - char: Optional actual Unicode character (Issue #275). When provided,
    ///           uses this for shortcut matching instead of deriving from keycode.
    ///           Used for Option-modified keys (e.g., Option+V → √).
    static func processKey(keyCode: UInt16, caps: Bool, ctrl: Bool, shift: Bool = false, char: Character? = nil, option: Bool = false) -> (Int, [Character], Bool)? { // LEANKEYS-HOOK: engine-dispatch
        rustLock.lock() // LEANKEYS-HOOK: engine-dispatch
        defer { rustLock.unlock() } // LEANKEYS-HOOK: engine-dispatch
        guard isInitialized else { return nil }
        // LEANKEYS-HOOK-BEGIN: engine-dispatch
        // Vikey runs only on an allowed input source; elsewhere stock Gõ Nhanh (gated off by ime_enabled) decides.
        // Option+key passes `option: true, ctrl: false, char: char` so Vikey can expand Option shortcuts (e.g. √√ → ✅)
        // instead of swallowing them in the Cmd/Ctrl bypass path.
        let effectiveOption = option || ((keyCode == 0x24 || keyCode == 0x4C)
            && CGEventSource.flagsState(.combinedSessionState).contains(.maskAlternate))
        let vikeyCtrl = (effectiveOption && char != nil) ? false : ctrl
        if InputSourceObserver.shared.isAllowedInputSource,
           case .handled(let r) = EngineRouter.shared.intercept(keyCode: keyCode, caps: caps, ctrl: vikeyCtrl, shift: shift,
                                                                option: effectiveOption, char: char) {
            return r
        }
        // Gõ Nhanh decides from here: its result (nil on every early return) feeds the mirror. Ctrl chords (and
        // Option+key, sent with ctrl) and other input sources type nothing the US keycode map can tell: discard.
        var observed: (Int, [Character], Bool)?
        defer {
            if ctrl || !InputSourceObserver.shared.isAllowedInputSource {
                EngineRouter.shared.discardPending()
            } else {
                EngineRouter.shared.observeGoNhanh(keyCode: keyCode, shift: shift, caps: caps, result: observed)
            }
        } // end defer
        let charCode = char?.unicodeScalars.first?.value ?? 0
        let action = (char != nil)
            ? ime_key_ext_into(keyCode, caps, ctrl, shift, charCode, resultBuffer)
            : ime_key_into(keyCode, caps, ctrl, shift, resultBuffer)
        guard action == 1 else { return nil }
        let r = resultBuffer.pointee
        // LEANKEYS-HOOK-END

        let chars = withUnsafePointer(to: r.chars) { p in
            p.withMemoryRebound(to: UInt32.self, capacity: 256) { bound in
                (0 ..< Int(r.count)).compactMap { Unicode.Scalar(bound[$0]).map(Character.init) }
            }
        }
        let keyConsumed = (r.flags & FLAG_KEY_CONSUMED) != 0
        // LEANKEYS-HOOK-BEGIN: engine-dispatch
        observed = (Int(r.backspace), chars, keyConsumed)
        return observed
        // LEANKEYS-HOOK-END
    }

    static func setMethod(_ method: Int) {
        rustLock.withLock { ime_method(UInt8(method)) } // LEANKEYS-HOOK: engine-dispatch
        EngineRouter.shared.setMethod(method) // LEANKEYS-HOOK: engine-dispatch
    }

    static func setEnabled(_ enabled: Bool) {
        // GATE: Only enable if input source is allowed, always allow disable
        rustLock.withLock { ime_enabled(enabled && InputSourceObserver.shared.isAllowedInputSource) } // LEANKEYS-HOOK: engine-dispatch
        EngineRouter.shared.setEnabled(enabled && InputSourceObserver.shared.isAllowedInputSource) // LEANKEYS-HOOK: engine-dispatch
    }

    /// Set whether to skip w→ư shortcut in Telex mode
    static func setSkipWShortcut(_ skip: Bool) {
        rustLock.withLock { ime_skip_w_shortcut(skip) } // LEANKEYS-HOOK: engine-dispatch
        EngineRouter.shared.setSkipWShortcut(skip) // LEANKEYS-HOOK: engine-dispatch
    }

    /// Set whether bracket shortcuts are enabled: ] → ư, [ → ơ (Issue #159)
    static func setBracketShortcut(_ enabled: Bool) {
        rustLock.withLock { ime_bracket_shortcut(enabled) } // LEANKEYS-HOOK: engine-dispatch
        EngineRouter.shared.setBracketShortcut(enabled) // LEANKEYS-HOOK: engine-dispatch
    }

    /// Set whether restore shortcut is enabled
    /// NOTE: Enable in Rust engine so we can get restore data, but Swift controls when to trigger
    static func setRestoreShortcutEnabled(_ enabled: Bool) {
        rustLock.withLock { ime_esc_restore(enabled) } // LEANKEYS-HOOK: engine-dispatch
        HotPathState.setRestoreShortcutEnabled(enabled) // LEANKEYS-HOOK: engine-dispatch
    }

    /// Set whether to enable free tone placement (skip validation)
    static func setFreeTone(_ enabled: Bool) {
        rustLock.withLock { ime_free_tone(enabled) } // LEANKEYS-HOOK: engine-dispatch
        EngineRouter.shared.setFreeTone(enabled) // LEANKEYS-HOOK: engine-dispatch
    }

    /// Set whether to use modern orthography for tone placement
    static func setModernTone(_ modern: Bool) {
        rustLock.withLock { ime_modern(modern) } // LEANKEYS-HOOK: engine-dispatch
        EngineRouter.shared.setModernTone(modern) // LEANKEYS-HOOK: engine-dispatch
    }

    /// Set whether to enable English auto-restore (experimental)
    /// When enabled, automatically restores English words that were transformed
    static func setEnglishAutoRestore(_ enabled: Bool) {
        let effective = EngineRouter.shared.spellCheck // LEANKEYS-HOOK: auto-fix (Kiểm tra chính tả drives it under VNI; the old switch is gone)
        rustLock.withLock { ime_english_auto_restore(effective) } // LEANKEYS-HOOK: auto-fix
    }

    /// Set whether to enable auto-capitalize after sentence-ending punctuation
    /// When enabled, capitalizes first letter after . ! ? Enter
    static func setAutoCapitalize(_ enabled: Bool) {
        let effective = false // LEANKEYS-HOOK: auto-fix (auto-capitalisation was removed on 2026-12-06)
        rustLock.withLock { ime_auto_capitalize(effective) } // LEANKEYS-HOOK: auto-fix
        EngineRouter.shared.setAutoCapitalize(effective) // LEANKEYS-HOOK: engine-dispatch
    }

    /// Set whether to allow foreign consonants (z, w, j, f) as valid initials
    /// When enabled, these letters are accepted as Vietnamese consonants for loanwords
    static func setAllowForeignConsonants(_ enabled: Bool) {
        rustLock.withLock { ime_allow_foreign_consonants(false) } // LEANKEYS-HOOK: engine-dispatch (removed 2026-12-07: z, w, j, f are never initials)
        Log.info("Allow foreign consonants: \(enabled)")
    }

    static func clearBuffer() {
        rustLock.withLock { ime_clear() } // LEANKEYS-HOOK: engine-dispatch
        EngineRouter.shared.clear() // LEANKEYS-HOOK: engine-dispatch
    }

    /// Clear buffer and word history (use on mouse click, focus change)
    static func clearBufferAll() {
        rustLock.withLock { ime_clear_all() } // LEANKEYS-HOOK: engine-dispatch
        EngineRouter.shared.clear() // LEANKEYS-HOOK: engine-dispatch
    }

    /// Restore buffer from a Vietnamese word (for backspace-into-word editing)
    static func restoreWord(_ word: String) {
        rustLock.withLock { word.withCString { ime_restore_word($0) } } // LEANKEYS-HOOK: engine-dispatch
    }

    // MARK: - Shortcuts

    /// Add a shortcut to the engine
    static func addShortcut(trigger: String, replacement: String) {
        rustLock.withLock { trigger.withCString { t in replacement.withCString { r in ime_add_shortcut(t, r) } } } // LEANKEYS-HOOK: engine-dispatch
    }

    /// Remove a shortcut from the engine
    static func removeShortcut(trigger: String) {
        rustLock.withLock { trigger.withCString { ime_remove_shortcut($0) } } // LEANKEYS-HOOK: engine-dispatch
    }

    /// Clear all shortcuts from the engine
    static func clearShortcuts() {
        rustLock.withLock { ime_clear_shortcuts() } // LEANKEYS-HOOK: engine-dispatch
    }

    /// Sync shortcuts from UI to engine
    static func syncShortcuts(_ shortcuts: [(key: String, value: String, enabled: Bool)]) {
        rustLock.withLock { ime_clear_shortcuts(); for s in shortcuts where s.enabled { addShortcut(trigger: s.key, replacement: s.value) } } // LEANKEYS-HOOK: engine-dispatch
    }
}

// MARK: - Accessibility Keyboard Detection

/// Bundle id of the macOS Accessibility Keyboard panel host (System Settings > Accessibility
/// > Keyboard). The panel is drawn by the "AssistiveControl" input method
/// (/System/Library/Input Methods/Assistive Control.app). Bundle id is the canonical,
/// reverse-DNS, locale-independent identifier — preferred over the window owner name.
private let kAccessibilityKeyboardBundleId = "com.apple.inputmethod.AssistiveControl"

// LEANKEYS-HOOK-BEGIN: engine-dispatch
/// Cached observer tracking whether macOS Accessibility Keyboard (`AssistiveControl`) is running.
/// Avoids expensive `CGWindowListCopyWindowInfo` calls on every mouse click and 2s watchdog tick when unused.
private final class AssistiveControlMonitor {
    static let shared = AssistiveControlMonitor()
    private let lock = NSLock()
    private var _isRunning = false
    private var observers: [NSObjectProtocol] = []

    var isRunning: Bool {
        lock.withLock { _isRunning }
    }

    private init() {
        refresh()
        let center = NSWorkspace.shared.notificationCenter
        let launchObs = center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               let id = app.bundleIdentifier,
               id == kAccessibilityKeyboardBundleId || id == "com.apple.AssistiveControl" {
                self?.lock.withLock { self?._isRunning = true }
            }
        }
        let termObs = center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               let id = app.bundleIdentifier,
               id == kAccessibilityKeyboardBundleId || id == "com.apple.AssistiveControl" {
                self?.refresh()
            }
        }
        observers = [launchObs, termObs]
    }

    func refresh() {
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: kAccessibilityKeyboardBundleId).isEmpty
            || !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.AssistiveControl").isEmpty
        lock.withLock { _isRunning = running }
    }
}

/// Lock-protected hot-path snapshot so the dedicated `CGEventTap` thread never touches SwiftUI `@Published` `AppState`.
private enum HotPathState {
    private static let lock = NSLock()
    private static var _restoreShortcutEnabled: Bool = UserDefaults.standard.bool(forKey: SettingsKey.restoreShortcutEnabled)
    private static var _frontmostBundleID: String? = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    private static var _toggleShortcut: KeyboardShortcut = KeyboardShortcut.load()
    private static var _restoreShortcut: KeyboardShortcut = KeyboardShortcut.loadRestoreShortcut()
    private static var _secondaryShortcut: KeyboardShortcut? = KeyboardShortcut.activeSecondaryToggle()
    private static var _isRecordingShortcut = false
    private static var _isRecordingRestoreShortcut = false
    private static var _recordingModifiers: CGEventFlags = []
    private static var _peakRecordingModifiers: CGEventFlags = []
    private static var _skipWordRestoreAfterClick = false

    static var restoreShortcutEnabled: Bool { lock.withLock { _restoreShortcutEnabled } }
    static func setRestoreShortcutEnabled(_ enabled: Bool) { lock.withLock { _restoreShortcutEnabled = enabled } }

    static var frontmostBundleID: String? {
        get { lock.withLock { _frontmostBundleID } }
        set { lock.withLock { _frontmostBundleID = newValue } }
    }

    static var toggleShortcut: KeyboardShortcut {
        get { lock.withLock { _toggleShortcut } }
        set { lock.withLock { _toggleShortcut = newValue } }
    }

    static var restoreShortcut: KeyboardShortcut {
        get { lock.withLock { _restoreShortcut } }
        set { lock.withLock { _restoreShortcut = newValue } }
    }

    static var secondaryShortcut: KeyboardShortcut? {
        get { lock.withLock { _secondaryShortcut } }
        set { lock.withLock { _secondaryShortcut = newValue } }
    }

    static var isRecordingShortcut: Bool {
        get { lock.withLock { _isRecordingShortcut } }
        set { lock.withLock { _isRecordingShortcut = newValue } }
    }

    static var isRecordingRestoreShortcut: Bool {
        get { lock.withLock { _isRecordingRestoreShortcut } }
        set { lock.withLock { _isRecordingRestoreShortcut = newValue } }
    }

    static func recordingState() -> (active: Bool, restore: Bool) {
        lock.withLock { (_isRecordingShortcut, _isRecordingRestoreShortcut) }
    }

    static func beginShortcutRecording(restore: Bool) {
        lock.withLock {
            guard !_isRecordingShortcut else { return }
            _recordingModifiers = []
            _peakRecordingModifiers = []
            _isRecordingRestoreShortcut = restore
            _isRecordingShortcut = true
        }
    }

    static func endShortcutRecording() {
        lock.withLock {
            _isRecordingShortcut = false
            _isRecordingRestoreShortcut = false
            _recordingModifiers = []
            _peakRecordingModifiers = []
        }
    }

    static func handleRecordingFlagsChanged(_ mods: CGEventFlags, restoreMode: Bool) -> KeyboardShortcut? {
        lock.withLock {
            guard _isRecordingShortcut, _isRecordingRestoreShortcut == restoreMode else { return nil }
            let canSave = restoreMode
                ? !_peakRecordingModifiers.isEmpty
                : (_peakRecordingModifiers.isFnOnly || _peakRecordingModifiers.modifierCount >= 2)
            if mods.isEmpty, canSave {
                let captured = KeyboardShortcut(keyCode: 0xFFFF, modifiers: _peakRecordingModifiers.rawValue)
                _isRecordingShortcut = false
                _isRecordingRestoreShortcut = false
                _recordingModifiers = []
                _peakRecordingModifiers = []
                return captured
            }
            _recordingModifiers = mods
            if mods.modifierCount > _peakRecordingModifiers.modifierCount {
                _peakRecordingModifiers = mods
            }
            return nil
        }
    }

    static var skipWordRestoreAfterClick: Bool {
        get { lock.withLock { _skipWordRestoreAfterClick } }
        set { lock.withLock { _skipWordRestoreAfterClick = newValue } }
    }

    static func handleRecordingEvent(type: CGEventType, event: CGEvent, flags: CGEventFlags) -> Unmanaged<CGEvent>? {
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let mods = flags.intersection(kModifierMask)
        let restoreMode = lock.withLock { _isRecordingRestoreShortcut }

        if restoreMode {
            if type == .keyDown {
                let captured = KeyboardShortcut(keyCode: keyCode, modifiers: mods.rawValue)
                endShortcutRecording()
                DispatchQueue.main.async { NotificationCenter.default.post(name: .shortcutRecorded, object: captured) }
                return nil
            }
            if type == .flagsChanged {
                if let captured = handleRecordingFlagsChanged(mods, restoreMode: true) {
                    DispatchQueue.main.async { NotificationCenter.default.post(name: .shortcutRecorded, object: captured) }
                }
                return Unmanaged.passUnretained(event)
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .keyDown, keyCode == KeyCode.esc {
            endShortcutRecording()
            DispatchQueue.main.async { NotificationCenter.default.post(name: .shortcutRecordingCancelled, object: nil) }
            return nil
        }

        if type == .flagsChanged {
            if let captured = handleRecordingFlagsChanged(mods, restoreMode: false) {
                DispatchQueue.main.async { NotificationCenter.default.post(name: .shortcutRecorded, object: captured) }
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .keyDown, !mods.isEmpty {
            let captured = KeyboardShortcut(keyCode: keyCode, modifiers: mods.rawValue)
            endShortcutRecording()
            DispatchQueue.main.async { NotificationCenter.default.post(name: .shortcutRecorded, object: captured) }
            return nil
        }

        return Unmanaged.passUnretained(event)
    }

    static func syncFromDefaults() {
        let restore = UserDefaults.standard.bool(forKey: SettingsKey.restoreShortcutEnabled)
        lock.withLock {
            _restoreShortcutEnabled = restore
        }
    }
}
// LEANKEYS-HOOK-END
/// Whether the given CGWindowList entry is owned by the Accessibility Keyboard panel.
/// Resolves the window's owner PID to its bundle id (the stable identifier).
private func windowIsAccessibilityKeyboard(_ w: [String: Any]) -> Bool {
    guard let pid = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value else { return false }
    return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == kAccessibilityKeyboardBundleId
}

/// Whether a click at the given screen point (NSEvent coordinates: bottom-left origin)
/// lands on the macOS Accessibility Keyboard panel.
///
/// Walks the on-screen window list front-to-back and inspects the topmost visible window
/// containing the point. Only window owner/bounds are read (no titles), so this needs no
/// Screen Recording permission. Used to avoid clearing the composition buffer when the
/// user taps a virtual key (issue #395).
private func isClickOnAccessibilityKeyboard(_ nsPoint: CGPoint) -> Bool {
    guard AssistiveControlMonitor.shared.isRunning else { return false } // LEANKEYS-HOOK: engine-dispatch
    // Convert NSEvent screen coordinates (origin bottom-left of the primary display, y up)
    // to CoreGraphics global coordinates (origin top-left of the primary display, y down).
    guard let primary = NSScreen.screens.first else { return false }
    let point = CGPoint(x: nsPoint.x, y: primary.frame.height - nsPoint.y)

    guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
        as? [[String: Any]] else { return false }

    for w in windows {
        // Skip fully transparent overlay windows that would otherwise shadow the panel.
        let alpha = (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
        if alpha <= 0.01 {
            continue
        }

        guard let boundsDict = w[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
              !bounds.isEmpty, bounds.contains(point) else { continue }

        // Topmost visible window under the click — decide based on its owner alone.
        return windowIsAccessibilityKeyboard(w)
    }
    return false
}

/// Whether the macOS Accessibility Keyboard panel is currently visible on screen.
///
/// Its synthetic keystrokes are only visible at the session-level event tap (issue #395),
/// so when the panel is up we transparently switch to that tap even if the user hasn't
/// enabled the manual "remote desktop" toggle. Detects the panel (not just the background
/// process) by requiring a panel-sized on-screen window owned by AssistiveControl.
private func isAccessibilityKeyboardVisible() -> Bool {
    guard AssistiveControlMonitor.shared.isRunning else { return false } // LEANKEYS-HOOK: engine-dispatch
    guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
        as? [[String: Any]] else { return false }

    for w in windows {
        guard windowIsAccessibilityKeyboard(w) else { continue }
        let alpha = (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
        if alpha <= 0.01 {
            continue
        }
        guard let boundsDict = w[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }
        // The keyboard panel is large; ignore tiny helper/menu windows the process may own.
        if bounds.width >= 200, bounds.height >= 80 {
            return true
        }
    }
    return false
}

// MARK: - Keyboard Hook Manager

enum SecureInputTransition: Equatable {
    case unchanged
    case becameBlocked
    case becameAvailable
}

struct SecureInputStateTracker {
    private(set) var isBlocked = false

    mutating func update(isBlocked newValue: Bool) -> SecureInputTransition {
        guard newValue != isBlocked else { return .unchanged }
        isBlocked = newValue
        return newValue ? .becameBlocked : .becameAvailable
    }
}

enum SecureInputPresentation {
    static func shouldShow(engineEnabled: Bool, inputSourceAllowed: Bool, secureInputBlocked: Bool) -> Bool {
        engineEnabled && inputSourceAllowed && secureInputBlocked
    }

    /// Sentence shown while blocked. Names the holder when macOS reports one so the
    /// user knows which app to leave or quit; falls back to generic guidance otherwise.
    static func warningMessage(holderName: String?) -> String {
        if let name = holderName {
            return "\(name) đang giữ macOS Secure Input. Rời ô mật khẩu hoặc thoát ứng dụng đó; \(AppMetadata.name) sẽ tự hoạt động lại." // LEANKEYS-HOOK: copy
        }
        return "macOS Secure Input đang chặn bộ gõ. Rời ô mật khẩu hoặc ứng dụng đang giữ Secure Input; \(AppMetadata.name) sẽ tự hoạt động lại." // LEANKEYS-HOOK: copy
    }

    static func tooltip(holderName: String?) -> String {
        if let name = holderName {
            return "\(AppMetadata.name) tạm dừng gõ tiếng Việt vì \(name) đang bật Secure Input (ô mật khẩu)" // LEANKEYS-HOOK: copy
        }
        return "\(AppMetadata.name) tạm dừng gõ tiếng Việt vì một ô mật khẩu đang bật Secure Input" // LEANKEYS-HOOK: copy
    }
}

/// Identifies which process holds macOS Secure Input.
///
/// WindowServer publishes the holder as `kCGSSessionSecureInputPID` inside the
/// `IOConsoleUsers` property of the IORegistry root (the same value `ioreg` shows).
/// macOS attributes the PID to the *responsible* process, so a browser launched from a
/// terminal (e.g. Playwright E2E) is reported as the terminal or IDE that spawned it.
enum SecureInputHolder {
    static let sessionPIDKey = "kCGSSessionSecureInputPID"

    static func holderPID(consoleUsers: [[String: Any]]) -> pid_t? {
        for session in consoleUsers {
            if let pid = session[sessionPIDKey] as? Int, pid > 0 {
                return pid_t(pid)
            }
        }
        return nil
    }

    static func currentPID() -> pid_t? {
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        guard let users = IORegistryEntryCreateCFProperty(root, "IOConsoleUsers" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [[String: Any]]
        else { return nil }
        return holderPID(consoleUsers: users)
    }

    /// Human-readable app name for the current holder, or nil when macOS reports none.
    static func currentName() -> String? {
        guard let pid = currentPID() else { return nil }
        if let app = NSRunningApplication(processIdentifier: pid), let name = app.localizedName {
            return name
        }
        // Not an NSRunningApplication (daemon, CLI): fall back to the executable name.
        // PROC_PIDPATHINFO_MAXSIZE (4 * MAXPATHLEN) is a C macro not visible to Swift.
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let path = String(cString: buffer)
        return (path as NSString).lastPathComponent
    }
}

enum SecureInputRefreshPolicy {
    static let watchdogInterval: TimeInterval = 2.0
    static let watchdogTolerance: TimeInterval = 0.5
    static let mouseSettleDelay: TimeInterval = 0.05
    static let workspaceNotifications: [Notification.Name] = [
        NSWorkspace.didWakeNotification,
        NSWorkspace.sessionDidBecomeActiveNotification,
    ]

    static func shouldRefreshAfterMouseEvent(_ type: NSEvent.EventType) -> Bool {
        type == .leftMouseUp
    }
}

class KeyboardHookManager {
    static let shared = KeyboardHookManager()

    private let tapLock = NSLock() // LEANKEYS-HOOK: engine-dispatch
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var tapThread: Thread? // LEANKEYS-HOOK: engine-dispatch (dedicated .userInteractive event-tap thread)
    private var tapRunLoop: CFRunLoop? // LEANKEYS-HOOK: engine-dispatch
    private var mouseMonitor: Any? // NSEvent monitor for mouse clicks
    private var watchdogTimer: Timer? // periodically re-enables a silently-disabled tap
    private var workspaceObservers: [NSObjectProtocol] = []
    private var screenUnlockObserver: NSObjectProtocol? // LEANKEYS-HOOK: engine-dispatch
    private var defaultsObserver: NSObjectProtocol? // LEANKEYS-HOOK: engine-dispatch
    private var isRunning = false
    private var currentTapIsSession = false // which tap level the active hook was created at
    private var secureInputState = SecureInputStateTracker()

    private init() {}

    /// Whether the keyboard hook should run at session-tap level: either the user enabled it
    /// manually, or the Accessibility Keyboard panel is up and needs its synthetic events
    /// captured (issue #395). The latter is detected live so the tap switches automatically.
    private var wantsSessionTap: Bool {
        AppState.shared.sessionTapMode || isAccessibilityKeyboardVisible()
    }

    func start() {
        guard !isRunning else { return }

        guard AXIsProcessTrusted() else {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            AXIsProcessTrustedWithOptions(opts)
            return
        }

        RustBridge.initialize()
        HotPathState.syncFromDefaults() // LEANKEYS-HOOK: engine-dispatch

        // Listen for keyboard events only (mouse handled by NSEvent monitor)
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue)

        // Session tap mode: intercept at cgSessionEventTap level so that synthetic events
        // are visible — keystrokes from the macOS Accessibility Keyboard / on-screen
        // keyboards (issue #395) and remote desktop software (RustDesk, AnyDesk, TeamViewer),
        // all of which inject at session level and are invisible to the default HID tap.
        // Default (HID tap): highest priority, physical keystrokes only, best for most cases.
        let useSessionTap = wantsSessionTap
        currentTapIsSession = useSessionTap
        if startDedicatedEventTap(useSessionTap: useSessionTap, mask: mask) { // LEANKEYS-HOOK: engine-dispatch
            isRunning = true
            setupShortcutObserver()
            installDefaultsObserver() // LEANKEYS-HOOK: engine-dispatch
            startMouseMonitor()
            startWorkspaceObservers()
            refreshSecureInputState()
            startWatchdog()
        } else { // LEANKEYS-HOOK: engine-dispatch
            showAccessibilityAlert() // LEANKEYS-HOOK: engine-dispatch
        } // LEANKEYS-HOOK: engine-dispatch
    }

    /// Periodically verify the event tap is still alive and re-enable it if not.
    ///
    /// macOS silently disables an event tap after a callback overruns the system
    /// timeout. The callback receives a `.tapDisabledByTimeout` event, but if the
    /// run loop is wedged or the disable arrives mid-injection that recovery path
    /// does not always fire — leaving the IME dead in every app until the app is
    /// relaunched. This timer recovers it within a couple seconds, unattended.
    private func startWatchdog() {
        watchdogTimer?.invalidate()
        let timer = Timer(timeInterval: SecureInputRefreshPolicy.watchdogInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.refreshSecureInputState()
            // Issue #395: switch tap level when the Accessibility Keyboard panel appears or
            // disappears, so its session-level keystrokes are captured only while it is up.
            if self.wantsSessionTap != self.currentTapIsSession {
                Log.info("auto tap-mode: session=\(self.wantsSessionTap) → restart")
                self.restart()
                return
            }
            self.verifyOrRecreateTap(reason: "watchdog") // LEANKEYS-HOOK: engine-dispatch
        }
        timer.tolerance = SecureInputRefreshPolicy.watchdogTolerance
        // .common so it keeps firing during menu/modal run-loop tracking too.
        RunLoop.main.add(timer, forMode: .common)
        watchdogTimer = timer
    }

    /// Track macOS Secure Input without attempting to bypass it.
    ///
    /// Secure Input intentionally prevents event taps from receiving keyboard events.
    /// Once the owning password field releases it, re-enable our tap and discard any
    /// pending composition so the next word starts from a clean state.
    func refreshSecureInputState() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.refreshSecureInputState() }
            return
        }
        // A delayed mouse/workspace refresh may outlive stop() by one run-loop turn.
        // Ignore it so a stopped engine neither queries Secure Input nor republishes UI state.
        guard isRunning else { return }

        switch secureInputState.update(isBlocked: IsSecureEventInputEnabled()) {
        case .unchanged:
            return
        case .becameBlocked:
            EngineRouter.shared.discardPending() // LEANKEYS-HOOK: engine-dispatch
            RustBridge.clearBufferAll()
            let holder = SecureInputHolder.currentName()
            AppState.shared.setSecureInputBlocked(true, holderName: holder)
            Log.info("secure input: blocked by \(holder ?? "unknown process")")
        case .becameAvailable:
            EngineRouter.shared.discardPending() // LEANKEYS-HOOK: engine-dispatch
            RustBridge.clearBufferAll()
            verifyOrRecreateTap(reason: "secure-input") // LEANKEYS-HOOK: engine-dispatch
            AppState.shared.setSecureInputBlocked(false)
            Log.info("secure input: available, event tap re-enabled")
        }
    }

    /// Start NSEvent global monitor for mouse events
    /// This is more reliable than CGEventTap for detecting mouse clicks
    private func startMouseMonitor() {
        // Monitor both mouseDown and mouseUp to catch clicks and drag-selects
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { event in
            // Mouse-up runs after focus normally settles. Query only once per click;
            // mouse-down still clears composition below but does no Secure Input work.
            if SecureInputRefreshPolicy.shouldRefreshAfterMouseEvent(event.type) {
                DispatchQueue.main.asyncAfter(deadline: .now() + SecureInputRefreshPolicy.mouseSettleDelay) {
                    KeyboardHookManager.shared.refreshSecureInputState()
                }
            }
            // Issue #395: tapping a key on the macOS Accessibility Keyboard (on-screen
            // keyboard) is a mouse click on its panel. That panel is non-activating, so the
            // text cursor never moves — clearing the buffer here would wipe each character
            // before the next one arrives and Telex/VNI could never compose. Skip the clear
            // for clicks that land on the keyboard panel itself.
            if isClickOnAccessibilityKeyboard(NSEvent.mouseLocation) {
                return
            }
            RustBridge.clearBufferAll() // Clear everything including word history
            DetectionCache.expire() // LEANKEYS-HOOK: engine-dispatch
            HotPathState.skipWordRestoreAfterClick = true // LEANKEYS-HOOK: engine-dispatch
        }
    }

    /// Wake/unlock are rare, event-driven opportunities to recover immediately.
    /// The watchdog remains the only fallback for background holders that emit no event.
    private func startWorkspaceObservers() {
        stopWorkspaceObservers()
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers = SecureInputRefreshPolicy.workspaceNotifications.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refreshSecureInputState()
                self?.verifyOrRecreateTap(reason: "workspace:\(name.rawValue)") // LEANKEYS-HOOK: engine-dispatch
            }
        }
        // LEANKEYS-HOOK-BEGIN: engine-dispatch
        screenUnlockObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshSecureInputState()
            self?.verifyOrRecreateTap(reason: "screen-unlock")
        }
        // LEANKEYS-HOOK-END
    }

    private func stopWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach(center.removeObserver)
        workspaceObservers.removeAll()
        // LEANKEYS-HOOK-BEGIN: engine-dispatch
        if let obs = screenUnlockObserver {
            DistributedNotificationCenter.default().removeObserver(obs)
            screenUnlockObserver = nil
        }
        // LEANKEYS-HOOK-END
    }

    func stop() {
        secureInputState = SecureInputStateTracker()
        AppState.shared.setSecureInputBlocked(false)
        stopWorkspaceObservers()
        guard isRunning else { return }
        watchdogTimer?.invalidate()
        watchdogTimer = nil
        stopDedicatedEventTap() // LEANKEYS-HOOK: engine-dispatch
        if let monitor = mouseMonitor {
            NSEvent.removeMonitor(monitor)
        }
        // Remove notification observers to prevent leak across restart() cycles
        if let obs = shortcutObserver {
            NotificationCenter.default.removeObserver(obs); shortcutObserver = nil
        }
        if let obs = restoreShortcutObserver {
            NotificationCenter.default.removeObserver(obs); restoreShortcutObserver = nil
        }
        if let obs = secondaryShortcutObserver {
            NotificationCenter.default.removeObserver(obs); secondaryShortcutObserver = nil
        }
        // eventTap & runLoopSource cleared under tapLock in stopDedicatedEventTap() // LEANKEYS-HOOK: engine-dispatch
        mouseMonitor = nil
        isRunning = false
    }

    func getTap() -> CFMachPort? {
        tapLock.withLock { eventTap } // LEANKEYS-HOOK: engine-dispatch
    }

    /// Restart the keyboard hook with the current tap mode setting.
    /// Called when sessionTapMode is toggled in settings.
    func restart() {
        stop()
        start()
    }

    private func showAccessibilityAlert() {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "\(AppMetadata.name) cần quyền Trợ năng" // LEANKEYS-HOOK: copy
            alert.informativeText = "Để gõ tiếng Việt, \(AppMetadata.name) cần quyền Trợ năng.\n\n1. Mở Cài đặt hệ thống › Quyền riêng tư & Bảo mật › Trợ năng\n2. Bật công tắc cạnh \(AppMetadata.name)\n3. Mở lại \(AppMetadata.name)" // LEANKEYS-HOOK: copy
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Mở Cài đặt hệ thống") // LEANKEYS-HOOK: copy
            alert.addButton(withTitle: "Huỷ") // LEANKEYS-HOOK: copy
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            }
        }
    }
}

// MARK: - Modifier Chord Tracker

/// Detects clean press-and-release of a modifier-only shortcut (e.g. Ctrl+Shift).
///
/// macOS `flagsChanged` events report the full bitmask of currently-held modifiers,
/// not which key changed — so comparing the current flags to the shortcut can't tell
/// a modifier *release* apart from a modifier *addition*. Pressing Cmd on top of
/// Ctrl+Shift looks identical to releasing the combo (issue #399).
///
/// This tracks the high-water mark of modifiers held during a chord and reports the
/// peak only on full release, and only if no non-modifier key was pressed mid-chord.
struct ModifierChordTracker {
    private var peak: CGEventFlags = []
    private var invalidated = false

    /// Feed a modifier-flag change (already masked to modifier bits).
    /// Returns the peak modifiers iff the chord just completed cleanly
    /// (all modifiers released, no key pressed during the chord); else nil.
    mutating func modifiersChanged(to mods: CGEventFlags) -> CGEventFlags? {
        guard !mods.isEmpty else {
            let result = invalidated ? nil : peak
            peak = []
            invalidated = false
            return result
        }
        // `mods` is already masked to modifier bits, so popcount == modifier count
        // (allocation-free, unlike CGEventFlags.modifierCount).
        if mods.rawValue.nonzeroBitCount > peak.rawValue.nonzeroBitCount {
            peak = mods
        }
        return nil
    }

    /// Note a non-modifier key press; invalidates the chord if modifiers are held.
    mutating func keyPressed(modifiersHeld mods: CGEventFlags) {
        if !mods.isEmpty {
            invalidated = true
        }
    }
}

// MARK: - Keyboard Callback

private let kEventMarker: Int64 = 0x474E_4820 // "GNH "
private let kModifierMask: CGEventFlags = [.maskSecondaryFn, .maskControl, .maskAlternate, .maskShift, .maskCommand]
// Modifier-only shortcut detection state (see ModifierChordTracker).
private var modifierChord = ModifierChordTracker()
private var currentShortcut = KeyboardShortcut.load()
private var currentRestoreShortcut = KeyboardShortcut.loadRestoreShortcut()
private var currentSecondaryShortcut = KeyboardShortcut.activeSecondaryToggle() // nil when disabled
private var isRecordingShortcut = false
private var recordingModifiers: CGEventFlags = [] // Current modifiers being held
private var peakRecordingModifiers: CGEventFlags = [] // Peak modifiers during recording
private var shortcutObserver: NSObjectProtocol?
private var restoreShortcutObserver: NSObjectProtocol?
private var secondaryShortcutObserver: NSObjectProtocol?
/// Skip word restore after mouse click (user may be selecting/deleting text)
/// Reset to false after first keystroke
private var skipWordRestoreAfterClick = false
/// Track Control key state to detect keydown for buffer clearing (Issue #150)
private var wasControlPressed = false

// MARK: - Word Restore Support

/// Get word that we're about to backspace into
/// Returns the word only if cursor is right after a space/punctuation that follows a word
/// This ensures we only restore when actually entering a word, not when deleting within a word
private func getWordToRestoreOnBackspace() -> String? {
    return getWordToRestoreBounded() // LEANKEYS-HOOK: engine-dispatch
}

private extension CGEvent {
    /// Get the character from a keyboard event
    func keyboardCharacter() -> Character? {
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &chars)
        guard length > 0 else { return nil }
        return String(utf16CodeUnits: chars, count: length).first
    }
}

private extension CGEventFlags {
    var modifierCount: Int {
        [contains(.maskSecondaryFn), contains(.maskControl), contains(.maskAlternate), contains(.maskShift), contains(.maskCommand)].filter { $0 }.count
    }

    /// Check if only fn key is pressed (no other modifiers)
    var isFnOnly: Bool {
        contains(.maskSecondaryFn) &&
            !contains(.maskControl) &&
            !contains(.maskAlternate) &&
            !contains(.maskShift) &&
            !contains(.maskCommand)
    }
}

// MARK: - Shortcut Recording

private var isRecordingRestoreShortcut = false // Separate flag for restore shortcut recording

func startShortcutRecording() {
    HotPathState.beginShortcutRecording(restore: false) // LEANKEYS-HOOK: engine-dispatch
}

func stopShortcutRecording() {
    HotPathState.endShortcutRecording() // LEANKEYS-HOOK: engine-dispatch
}

func startRestoreShortcutRecording() {
    HotPathState.beginShortcutRecording(restore: true) // LEANKEYS-HOOK: engine-dispatch
}

func setupShortcutObserver() {
    shortcutObserver = NotificationCenter.default.addObserver(forName: .shortcutChanged, object: nil, queue: .main) { _ in
        HotPathState.toggleShortcut = KeyboardShortcut.load() // LEANKEYS-HOOK: engine-dispatch
    }
    restoreShortcutObserver = NotificationCenter.default.addObserver(forName: .restoreShortcutChanged, object: nil, queue: .main) { _ in
        HotPathState.restoreShortcut = KeyboardShortcut.loadRestoreShortcut() // LEANKEYS-HOOK: engine-dispatch
    }
    secondaryShortcutObserver = NotificationCenter.default.addObserver(forName: .secondaryShortcutChanged, object: nil, queue: .main) { _ in
        HotPathState.secondaryShortcut = KeyboardShortcut.activeSecondaryToggle() // LEANKEYS-HOOK: engine-dispatch
    }
}

/// Either the primary or the (optional) secondary toggle shortcut fires the toggle.
private func matchesToggleShortcut(keyCode: UInt16, flags: CGEventFlags) -> Bool {
    HotPathState.toggleShortcut.matches(keyCode: keyCode, flags: flags) // LEANKEYS-HOOK: engine-dispatch
        || HotPathState.secondaryShortcut?.matches(keyCode: keyCode, flags: flags) == true // LEANKEYS-HOOK: engine-dispatch
}

private func matchesRestoreShortcut(keyCode: UInt16, flags: CGEventFlags) -> Bool {
    // Issue #157: Modifier-only shortcuts (e.g., Shift alone) are handled in flagsChanged,
    // not here in keyDown. Returning true here would block Shift+A from typing uppercase.
    let restore = HotPathState.restoreShortcut // LEANKEYS-HOOK: engine-dispatch
    if restore.isModifierOnly { // LEANKEYS-HOOK: engine-dispatch
        return false
    }
    return restore.matches(keyCode: keyCode, flags: flags) // LEANKEYS-HOOK: engine-dispatch
}

private func matchesModifierOnlyShortcut(flags: CGEventFlags) -> Bool {
    HotPathState.toggleShortcut.matchesModifierOnly(flags: flags) // LEANKEYS-HOOK: engine-dispatch
        || HotPathState.secondaryShortcut?.matchesModifierOnly(flags: flags) == true // LEANKEYS-HOOK: engine-dispatch
}

private var restoreRepeatSwallowed = false // LEANKEYS-HOOK: engine-dispatch (the last restore press converted a word under Vikey: its auto-repeats are swallowed)
/// Trigger restore shortcut - restore raw ASCII and clear buffer
@discardableResult private func triggerRestoreShortcut(flags: CGEventFlags, proxy: CGEventTapProxy) -> Bool { // LEANKEYS-HOOK: engine-dispatch (false: keys pass through, nothing restored)
    let shift = flags.contains(.maskShift)
    let caps = shift || flags.contains(.maskAlphaShift)
    // Don't bypass IME for restore shortcut - modifiers are part of the shortcut itself
    // Always pass ctrl=false so engine performs the restore action
    let (method, delays) = detectMethod()
    if EngineRouter.shared.active == .vikey, method != .passthrough, InputSourceObserver.shared.isAllowedInputSource { // LEANKEYS-HOOK: engine-dispatch (⌃⌫ converts the last word; before discardPending so the mirror keeps the edit; not on a source Vikey is not fed from)
        guard let (bs, chars, _) = EngineRouter.shared.convertLastWord(frontmostBundleID: DetectionCache.bundleID ?? HotPathState.frontmostBundleID) else { return false } // LEANKEYS-HOOK: engine-dispatch
        sendReplacement(backspace: bs, chars: chars, method: method, delays: delays, proxy: proxy) // LEANKEYS-HOOK: engine-dispatch
        return true // LEANKEYS-HOOK: engine-dispatch
    } // LEANKEYS-HOOK: engine-dispatch
    EngineRouter.shared.discardPending() // LEANKEYS-HOOK: engine-dispatch
    if method == .passthrough { RustBridge.clearBuffer(); return false } // LEANKEYS-HOOK: engine-dispatch (no restore inside a sign-in field or terminal)
    if let (bs, chars, _) = RustBridge.processKey(keyCode: UInt16(KeyCode.esc), caps: caps, ctrl: false, shift: shift) {
        Log.key(UInt16(KeyCode.esc), "restore: bs=\(bs) chars=\(DebugLog.redact(chars))") // LEANKEYS-HOOK: debug-log
        sendReplacement(backspace: bs, chars: chars, method: method, delays: delays, proxy: proxy)
    } else { // LEANKEYS-HOOK: engine-dispatch (nothing to restore: the key reaches the app, as ⌃⌫ would)
        RustBridge.clearBuffer() // LEANKEYS-HOOK: engine-dispatch
        return false // LEANKEYS-HOOK: engine-dispatch
    } // LEANKEYS-HOOK: engine-dispatch
    RustBridge.clearBuffer()
    return true // LEANKEYS-HOOK: engine-dispatch
}

// LEANKEYS-HOOK-BEGIN: engine-dispatch
// Gõ Nhanh built these sets inside keyboardCallback, a heap allocation on every key that reached them.
/// Arrows and Home/End/PageUp/PageDown: with ⌘, ⌥ or ⇧ they move or select, so the word being composed ends.
private let navigationKeys: Set<UInt16> = [
    UInt16(KeyCode.leftArrow), UInt16(KeyCode.rightArrow), UInt16(KeyCode.upArrow), UInt16(KeyCode.downArrow),
    UInt16(KeyCode.home), UInt16(KeyCode.end), UInt16(KeyCode.pageUp), UInt16(KeyCode.pageDown),
]
/// Keys that still do their job after the restore shortcut (Esc closes, Tab moves focus, arrows move the cursor).
private let restorePassthroughKeys: Set<CGKeyCode> = [
    KeyCode.esc, KeyCode.tab, KeyCode.returnKey, KeyCode.enter,
    KeyCode.leftArrow, KeyCode.rightArrow, KeyCode.upArrow, KeyCode.downArrow,
    KeyCode.home, KeyCode.end, KeyCode.pageUp, KeyCode.pageDown,
    KeyCode.forwardDelete,
]

// LEANKEYS-HOOK-END
private func keyboardCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon _: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        Log.info("tap disabled (type=\(type.rawValue)) → re-enabling")
        if let tap = KeyboardHookManager.shared.getTap(), CFMachPortIsValid(tap) { // LEANKEYS-HOOK: engine-dispatch
            CGEvent.tapEnable(tap: tap, enable: true)
        } else { // LEANKEYS-HOOK: engine-dispatch
            DispatchQueue.main.async { KeyboardHookManager.shared.verifyOrRecreateTap(reason: "callback-disabled") } // LEANKEYS-HOOK: engine-dispatch
        }
        return Unmanaged.passUnretained(event)
    }

    // LEANKEYS-HOOK-BEGIN: engine-dispatch
    // Spotlight detection via synchronous AX IPC on first keyDown (`checkSpotlightOnce`) removed:
    // FocusChangeObserver + DetectionCache expiry on Cmd+Space / Cmd+key / focus changes handle panels with zero hot-path AX IPC.
    // LEANKEYS-HOOK-END

    let flags = event.flags

    // MARK: Shortcut Recording Mode

    if HotPathState.isRecordingShortcut { // LEANKEYS-HOOK: engine-dispatch
        return HotPathState.handleRecordingEvent(type: type, event: event, flags: flags) // LEANKEYS-HOOK: engine-dispatch
    } // LEANKEYS-HOOK: engine-dispatch

    // Handle modifier-only shortcuts (Ctrl+Shift, Cmd+Option, etc.)
    if type == .flagsChanged {
        // Issue #150: Control key press clears buffer (rhythm break like EVKey)
        let isControlNowPressed = flags.contains(.maskControl)
        let restoreEnabled = HotPathState.restoreShortcutEnabled // LEANKEYS-HOOK: engine-dispatch
        let restoreShortcut = HotPathState.restoreShortcut // LEANKEYS-HOOK: engine-dispatch
        if isControlNowPressed, !wasControlPressed, // LEANKEYS-HOOK: engine-dispatch
           SettingsLayout.resetsOnControlPress(active: EngineRouter.shared.active, restoreEnabled: restoreEnabled, restoreModifiers: restoreShortcut.modifiers) // LEANKEYS-HOOK: engine-dispatch (Vikey keeps its word for the ⌃⌫ convert key)
        { // LEANKEYS-HOOK: engine-dispatch
            // Control just pressed - clear buffer to break rhythm
            EngineRouter.shared.discardPending() // LEANKEYS-HOOK: engine-dispatch
            RustBridge.clearBuffer()
        }
        wasControlPressed = isControlNowPressed

        // Fire toggle/restore only on a clean press-and-release of the exact combo
        // (see ModifierChordTracker).
        if let peak = modifierChord.modifiersChanged(to: flags.intersection(kModifierMask)) {
            // Chord completed cleanly - evaluate against the peak modifiers held.
            if restoreEnabled, // LEANKEYS-HOOK: engine-dispatch
               SettingsLayout.showsRestoreShortcut(active: EngineRouter.shared.active), // LEANKEYS-HOOK: engine-dispatch
               restoreShortcut.isModifierOnly, // LEANKEYS-HOOK: engine-dispatch
               restoreShortcut.matchesModifierOnly(flags: peak) // LEANKEYS-HOOK: engine-dispatch
            {
                triggerRestoreShortcut(flags: flags, proxy: proxy)
            }
            if matchesModifierOnlyShortcut(flags: peak) {
                DispatchQueue.main.async { NotificationCenter.default.post(name: .toggleVietnamese, object: nil) }
            }
        }
        return Unmanaged.passUnretained(event)
    }

    guard type == .keyDown else { return Unmanaged.passUnretained(event) }

    // A key press while modifiers are held invalidates the chord (see ModifierChordTracker).
    modifierChord.keyPressed(modifiersHeld: flags.intersection(kModifierMask))

    if event.getIntegerValueField(.eventSourceUserData) == kEventMarker {
        return Unmanaged.passUnretained(event)
    }

    let perfStart = Log.isEnabled ? CFAbsoluteTimeGetCurrent() : 0 // LEANKEYS-HOOK: debug-log
    let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
    // LEANKEYS-HOOK-BEGIN: engine-dispatch
    // Expire DetectionCache on Tab, Return, or Cmd+Space / Cmd+key so Spotlight & focus switches re-detect cleanly.
    let isCmdSpace = flags.contains(.maskCommand) && keyCode == UInt16(KeyCode.space)
    // A ⌘ or ⌃ chord, or ⌥Space, may be a global hotkey that opens a non-activating panel (Alfred ⌥Space, the
    // Character Viewer ⌃⌘Space): focus leaves the frontmost app without an app switch or a focus event that
    // FrontmostFocusWatcher sees, so the cache would otherwise outlive the field for up to liveTTL.
    let mayOpenPanel = isCmdSpace || flags.contains(.maskCommand) || flags.contains(.maskControl)
        || (flags.contains(.maskAlternate) && keyCode == UInt16(KeyCode.space))
    if mayOpenPanel { DetectionCache.expire() }
    defer { if keyCode == UInt16(KeyCode.tab) || keyCode == 0x24 || keyCode == 0x4C || mayOpenPanel { DetectionCache.expire() } }
    // LEANKEYS-HOOK-END

    // Custom shortcut to toggle Vietnamese (default: Ctrl+Space)
    if matchesToggleShortcut(keyCode: keyCode, flags: flags) {
        DispatchQueue.main.async { NotificationCenter.default.post(name: .toggleVietnamese, object: nil) }
        return nil
    }

    // Compute modifier states early - needed for Enter handling and later processing
    let shift = flags.contains(.maskShift)
    let caps = shift || flags.contains(.maskAlphaShift)
    // Issue #275: Option-only (without Cmd/Ctrl) should NOT bypass IME for shortcuts
    // Option+Key produces special characters (e.g., Option+V → √) that can be shortcut triggers
    let hasOption = flags.contains(.maskAlternate)
    let hasCmdOrCtrl = flags.contains(.maskCommand) || flags.contains(.maskControl)
    let bypassIME = hasCmdOrCtrl

    // Enter: submit and trigger auto-capitalize pending state
    // IMPORTANT: Send Enter to engine FIRST to trigger auto-capitalize pending state,
    // then clear buffer. Engine sets pending_capitalize when it sees Enter key.
    // Also handle auto-restore and shortcut results (same as ESC handling)
    if keyCode == 0x24 || keyCode == 0x4C { // Return (0x24) or Enter/Numpad (0x4C)
        if isDiscordFocusedContext() {
            RustBridge.clearBufferAll()
            return Unmanaged.passUnretained(event)
        }

        let (method, delays) = detectMethod()
        if method == .passthrough { EngineRouter.shared.discardPending(); RustBridge.clearBuffer(); return Unmanaged.passUnretained(event) } // LEANKEYS-HOOK: engine-dispatch
        defer { if perfStart > 0 { let ms = String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - perfStart) * 1000); Log.info("perf: key ms=\(ms)") } } // LEANKEYS-HOOK: debug-log
        Log.info("keyDown: code=\(DebugLog.keyLabel(keyCode))") // LEANKEYS-HOOK: debug-log

        if let (bs, chars, keyConsumed) = RustBridge.processKey(keyCode: keyCode, caps: caps, ctrl: bypassIME, shift: shift, option: hasOption) { // LEANKEYS-HOOK: engine-dispatch
            Log.key(keyCode, "enter: bs=\(bs) chars=\(DebugLog.redact(chars)) consumed=\(keyConsumed)\(EngineRouter.shared.languageLog)") // LEANKEYS-HOOK: debug-log
            sendReplacement(backspace: bs, chars: chars, method: method, delays: delays, proxy: proxy)

            if bs > 0 || !chars.isEmpty {
                // Shortcut: consumed, don't post. Auto-restore: post Enter after replacement
                if !keyConsumed {
                    TextInjector.shared.postBreakKey(keyCode: keyCode, shift: shift, flags: flags) // LEANKEYS-HOOK: engine-dispatch
                }
                return nil
            }
        }

        return Unmanaged.passUnretained(event)
    }
    // Issue #149: Restore shortcut - restore raw ASCII if enabled
    // Issue #157: Pass key through after restore so it still functions normally (Tab inserts tab, ESC closes dialog)
    // Issue #303: Only pass through special keys (ESC, Tab, etc.), not letter/number keys with modifiers (Shift-Z, Option-Z)
    if HotPathState.restoreShortcutEnabled && SettingsLayout.showsRestoreShortcut(active: EngineRouter.shared.active) && matchesRestoreShortcut(keyCode: keyCode, flags: flags) { // LEANKEYS-HOOK: engine-dispatch
        // Under Vikey a held key repeats: after a ⌃⌫ that converted, the repeats are swallowed (each would toggle the word); // LEANKEYS-HOOK: engine-dispatch
        let restoreRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0 // LEANKEYS-HOOK: engine-dispatch
        if restoreRepeat, restoreRepeatSwallowed, EngineRouter.shared.active == .vikey { return nil } // LEANKEYS-HOOK: engine-dispatch
        let restored = triggerRestoreShortcut(flags: flags, proxy: proxy) // LEANKEYS-HOOK: engine-dispatch
        if !restoreRepeat { restoreRepeatSwallowed = restored && EngineRouter.shared.active == .vikey } // LEANKEYS-HOOK: engine-dispatch
        guard restored else { return Unmanaged.passUnretained(event) } // LEANKEYS-HOOK: engine-dispatch (pass-through: the key is not swallowed)
        // Only pass through special keys that should still function after restore
        // (ESC closes dialogs, Tab moves focus, Enter submits, etc.)
        // For letter/number keys with modifiers (Shift-Z, Option-Z), consume the event
        if restorePassthroughKeys.contains(keyCode) { // LEANKEYS-HOOK: engine-dispatch (set built once, not per key)
            if EngineRouter.shared.active == .vikey { EngineRouter.shared.clear() } // LEANKEYS-HOOK: engine-dispatch (the key moves focus or the cursor: the word is gone)
            return Unmanaged.passUnretained(event) // Pass through special keys
        }
        return nil // Consume letter/number keys with modifiers
    }

    // Detect injection method once per keystroke (expensive AX query)
    let (method, delays) = detectMethod()

    // iPhone Mirroring and other passthrough apps: pass all keys directly
    // These apps handle text input remotely and cannot receive macOS text injection
    if method == .passthrough {
        EngineRouter.shared.discardPending() // LEANKEYS-HOOK: engine-dispatch
        RustBridge.clearBuffer() // LEANKEYS-HOOK: engine-dispatch
        return Unmanaged.passUnretained(event)
    }
    defer { if perfStart > 0 { let ms = String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - perfStart) * 1000); Log.info("perf: key ms=\(ms)") } } // LEANKEYS-HOOK: debug-log
    Log.info("keyDown: code=\(DebugLog.keyLabel(keyCode))") // LEANKEYS-HOOK: debug-log (after pass-through: nothing logged in a sign-in field)

    // Arrow keys with any modifier (Cmd/Option/Shift) that moves cursor - clear buffer
    // Cmd+Arrow: move by line, Option+Arrow: move by word, Shift+Arrow: select
    // Also: Shift+Home/End/PageUp/PageDown for text selection (Issue #251)
    // All of these invalidate the current composition context
    // LEANKEYS-HOOK: engine-dispatch (navigationKeys moved to file scope, built once)
    let hasModifier = flags.contains(.maskCommand) || flags.contains(.maskAlternate) || flags.contains(.maskShift)
    if hasModifier, navigationKeys.contains(keyCode) { // LEANKEYS-HOOK: engine-dispatch (file-scope set: no allocation per key)
        RustBridge.clearBuffer()
        return Unmanaged.passUnretained(event)
    }

    // Pass through all Cmd+key shortcuts (Cmd+A, Cmd+C, Cmd+V, Cmd+X, Cmd+Z, etc.)
    if flags.contains(.maskCommand), !flags.contains(.maskControl), !flags.contains(.maskAlternate) {
        // Any Cmd+key shortcut invalidates the current composition context:
        // Cmd+T/N/W switches tab/window, Cmd+A/V/X/Z modifies text, Cmd+1-9 switches tabs, etc.
        // Issue #365: without this, buffer leaks across tab switches (Cmd+T) in browsers.
        EngineRouter.shared.discardPending() // LEANKEYS-HOOK: engine-dispatch
        DetectionCache.expire() // LEANKEYS-HOOK: engine-dispatch (Cmd+Space / Cmd+Tab / Cmd+L may change focus or open Spotlight)
        RustBridge.clearBufferAll()
        return Unmanaged.passUnretained(event)
    }

    // Issue #293: Option+Backspace deletes whole word at OS level
    // Clear engine buffer so state doesn't become stale after word deletion
    if keyCode == KeyCode.backspace, hasOption {
        EngineRouter.shared.discardPending() // LEANKEYS-HOOK: engine-dispatch
        RustBridge.clearBuffer()
        return Unmanaged.passUnretained(event)
    }

    // Backspace handling: try to restore word from screen when backspacing into it
    // This enables editing marks on previously committed words
    if keyCode == KeyCode.backspace, !bypassIME {
        // First try Rust engine (handles immediate backspace-after-space)
        if let (bs, chars, _) = RustBridge.processKey(keyCode: keyCode, caps: caps, ctrl: bypassIME, shift: shift) {
            Log.key(keyCode, "backspace: bs=\(bs) chars=\(DebugLog.redact(chars))\(EngineRouter.shared.languageLog)") // LEANKEYS-HOOK: debug-log
            sendReplacement(backspace: bs, chars: chars, method: method, delays: delays, proxy: proxy)
            return nil
        }

        // Engine returned none - try to restore word from screen
        // This handles: "chào " + backspace to delete space and enter word
        // Skip restore if just clicked (user may be deleting a selection)
        if EngineRouter.shared.active == .gonhanh, !HotPathState.skipWordRestoreAfterClick, let word = getWordToRestoreOnBackspace() { // LEANKEYS-HOOK: engine-dispatch (never run synchronous AX restore under Vikey)
            RustBridge.restoreWord(word)
        }
        // Don't reset skipWordRestoreAfterClick here - keep skipping until a real letter is typed

        // Pass through backspace to delete the character
        return Unmanaged.passUnretained(event)
    }

    // Reset skip flag only when a real letter key is pressed (not backspace/delete/modifiers)
    // This ensures we skip word restore for ALL backspaces after a mouse click
    let isLetterKey = keyCode <= 0x32 && keyCode != KeyCode.backspace // Rough check for letter keys
    if isLetterKey {
        HotPathState.skipWordRestoreAfterClick = false // LEANKEYS-HOOK: engine-dispatch
    }

    // Block ESC from reaching Rust if restoreShortcutEnabled is enabled but shortcut is NOT ESC
    // This prevents Rust from auto-restoring when user configured a different shortcut
    if keyCode == KeyCode.esc, HotPathState.restoreShortcutEnabled, EngineRouter.shared.active == .gonhanh { // LEANKEYS-HOOK: engine-dispatch (under Vikey Esc reaches the router as a word break)
        let restore = HotPathState.restoreShortcut // LEANKEYS-HOOK: engine-dispatch
        let isEscShortcut = restore.keyCode == KeyCode.esc && restore.modifiers == 0 // LEANKEYS-HOOK: engine-dispatch
        if !isEscShortcut {
            // ESC pressed but shortcut is not ESC - just pass through without restore
            return Unmanaged.passUnretained(event)
        }
    }

    // Issue #275 + #307: Option+key → bypass Telex/VNI but still match shortcuts
    // Option+V produces √, pass actual char to engine for shortcut matching (ctrl=true skips transforms)
    if hasOption, !hasCmdOrCtrl {
        if let char = event.keyboardCharacter() {
            if let (bs, chars, keyConsumed) = RustBridge.processKey(
                keyCode: keyCode, caps: caps, ctrl: true, shift: shift, char: char, option: true // LEANKEYS-HOOK: engine-dispatch
            ) {
                Log.key(keyCode, "option: bs=\(bs) chars=\(DebugLog.redact(chars)) consumed=\(keyConsumed)") // LEANKEYS-HOOK: debug-log
                sendReplacement(backspace: bs, chars: chars, method: method, delays: delays, proxy: proxy)
                return nil
            }
        }
        // No shortcut match - pass through for macOS to handle
        return Unmanaged.passUnretained(event)
    }

    let engineKeyCode = LayoutKeyMapper.shared.translateToUSANSI(keyCode: keyCode, event: event) // LEANKEYS-HOOK: engine-dispatch (O(1) bypass on US/ABC QWERTY; maps AZERTY/QWERTZ/Dvorak/Colemak)
    if let (bs, chars, keyConsumed) = RustBridge.processKey(keyCode: engineKeyCode, caps: caps, ctrl: bypassIME, shift: shift) { // LEANKEYS-HOOK: engine-dispatch
        Log.key(keyCode, "bs=\(bs) chars=\(DebugLog.redact(chars)) consumed=\(keyConsumed)\(EngineRouter.shared.languageLog)") // LEANKEYS-HOOK: debug-log
        if EngineRouter.swallowsKeyOnly((bs, chars, keyConsumed)) { return nil } // LEANKEYS-HOOK: engine-dispatch
        sendReplacement(backspace: bs, chars: chars, method: method, delays: delays, proxy: proxy)

        // Break keys (punctuation, not space): pass through or post synthetically
        let isBreak = isBreakKey(engineKeyCode, shift: shift) && engineKeyCode != KeyCode.space && !keyConsumed // LEANKEYS-HOOK: engine-dispatch
        if isBreak {
            // Auto-restore: post break key after replacement for correct ordering
            if bs > 0, !chars.isEmpty {
                TextInjector.shared.postBreakKey(keyCode: keyCode, shift: shift, flags: flags) // LEANKEYS-HOOK: engine-dispatch
            } else {
                return Unmanaged.passUnretained(event)
            }
        }
        return nil
    }

    return Unmanaged.passUnretained(event)
}

// MARK: - Helper Functions

// MARK: - Text Replacement

// MARK: - Detection Cache

/// Cache for detectMethod() - avoids expensive AX queries on every keystroke
/// Expires on focus events (FrontmostFocusWatcher), keys that move focus and app switches, with a 3 s backstop; the 200 ms TTL only for an app whose focus events cannot be observed // LEANKEYS-HOOK: engine-dispatch
/// PERFORMANCE: Uses CFAbsoluteTimeGetCurrent() instead of Date() for faster timestamp
private enum DetectionCache {
    // LEANKEYS-HOOK-BEGIN: engine-dispatch
    private static var _result: (method: InjectionMethod, delays: (UInt32, UInt32, UInt32))?
    private static var _timestamp: CFAbsoluteTime = 0
    private static var _valid = false // cleared by every focus move; no clock needed while focus events are live
    private static var _focusEventsLive = false
    /// Set on main by FrontmostFocusWatcher: the frontmost app's AXFocusedUIElementChanged reaches `expire()`.
    static var focusEventsLive: Bool {
        get { expiryLock.withLock { _focusEventsLive } }
        set { expiryLock.withLock { _focusEventsLive = newValue } }
    }
    private static var _lastLoggedKey: String = ""
    private static var _name: String?
    private static var _bundleID: String?
    static var name: String? {
        get { expiryLock.withLock { _name } }
        set { expiryLock.withLock { _name = newValue } }
    }
    static var bundleID: String? {
        get { expiryLock.withLock { _bundleID } }
        set { expiryLock.withLock { _bundleID = newValue } }
    }
    // LEANKEYS-HOOK-END
    static let ttl: CFAbsoluteTime = 0.2 // LEANKEYS-HOOK: engine-dispatch (only for an app whose focus events cannot be observed)
    static let liveTTL: CFAbsoluteTime = 3 // LEANKEYS-HOOK: engine-dispatch (backstop for an app that takes the observer but never reports focus moves)

    /// Snapshot of per-app profile for current app, set on app switch to avoid
    /// accessing @Published dictionary from keystroke hot path (thread safety)
    /// Accessed from keystroke thread (read) and main thread (write) — use lock
    private static var _activeProfile: PerAppConfig?
    private static let profileLock = NSLock()

    static var activeProfile: PerAppConfig? {
        get {
            profileLock.lock()
            defer { profileLock.unlock() }
            return _activeProfile
        }
        set {
            profileLock.lock()
            _activeProfile = newValue
            profileLock.unlock()
        }
    }

    /// Base detection results per bundleId (before overrides), for UI hint
    /// Accessed from keystroke thread (write) and main thread (read) — use lock
    private static var _detectedDefaults: [String: (method: String, delays: (UInt32, UInt32, UInt32))] = [:]
    private static let defaultsLock = NSLock()

    static func setDetectedDefault(for bundleId: String, value: (method: String, delays: (UInt32, UInt32, UInt32))) {
        defaultsLock.lock()
        _detectedDefaults[bundleId] = value
        defaultsLock.unlock()
    }

    static func getDetectedDefault(for bundleId: String) -> (method: String, delays: (UInt32, UInt32, UInt32))? {
        defaultsLock.lock()
        defer { defaultsLock.unlock() }
        return _detectedDefaults[bundleId]
    }

    static func get() -> (InjectionMethod, (UInt32, UInt32, UInt32))? {
        return getLocked() // LEANKEYS-HOOK: engine-dispatch
    }

    static func set(_ method: InjectionMethod, _ delays: (UInt32, UInt32, UInt32), logKey: String) {
        setLocked(method, delays, logKey: logKey) // LEANKEYS-HOOK: engine-dispatch
    }

    static func clear() {
        clearLocked() // LEANKEYS-HOOK: engine-dispatch
    }
    private static let expiryLock = NSLock() // LEANKEYS-HOOK: engine-dispatch
    private static var generation = 0 // LEANKEYS-HOOK: engine-dispatch (bumped by every focus move)
    private static var detectGeneration = 0 // LEANKEYS-HOOK: engine-dispatch (the generation a slow detection started in)
    static func beginDetect() { expiryLock.lock(); detectGeneration = generation; expiryLock.unlock() } // LEANKEYS-HOOK: engine-dispatch
    static func expire() { expiryLock.lock(); generation &+= 1; _valid = false; expiryLock.unlock() } // LEANKEYS-HOOK: engine-dispatch (focus moved: the next key re-detects)
}

/// Get detected default for a bundleId (method name + delay tuple)
func getDetectedDefault(for bundleId: String) -> (method: String, delays: (UInt32, UInt32, UInt32))? {
    DetectionCache.getDetectedDefault(for: bundleId)
}

/// Clear detection cache (call on app switch or profile change)
func clearDetectionCache() {
    DetectionCache.clear()
    refreshActiveProfileForCurrentApp() // LEANKEYS-HOOK: engine-dispatch
}

private func isDiscordApp(_ app: NSRunningApplication?) -> Bool {
    guard let app else { return false }
    let bundleId = app.bundleIdentifier?.lowercased() ?? ""
    let name = app.localizedName?.lowercased() ?? ""
    return bundleId.contains("discord") || name.contains("discord")
}

private func isDiscordFocusedContext() -> Bool {
    return AppCompatibilityRegistry.isDiscord(bundleID: DetectionCache.bundleID ?? HotPathState.frontmostBundleID) // LEANKEYS-HOOK: engine-dispatch
}

private func detectMethod() -> (InjectionMethod, (UInt32, UInt32, UInt32)) {
    // Fast path: return cached result if valid
    if let cached = DetectionCache.get() {
        return cached
    }

    // Slow path: query AX for focused element
    DetectionCache.beginDetect() // LEANKEYS-HOOK: engine-dispatch
    let frontBundleId = HotPathState.frontmostBundleID ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier // LEANKEYS-HOOK: engine-dispatch
    let (role, axBundleId, focusedElement) = queryFocusedElementBounded(frontBundleId: frontBundleId) // LEANKEYS-HOOK: engine-dispatch
    var bundleId = axBundleId // LEANKEYS-HOOK: engine-dispatch

    // Fallback to frontmost app if we couldn't get bundle from focused element
    if bundleId == nil {
        bundleId = frontBundleId // LEANKEYS-HOOK: engine-dispatch
    }

    guard let bundleId else { return (.fast, (200, 800, 500)) }

    /// Helper to cache and return result (only logs when method+app changes)
    func cached(_ m: InjectionMethod, _ d: (UInt32, UInt32, UInt32), _ methodName: String) -> (InjectionMethod, (UInt32, UInt32, UInt32)) {
        let d = InjectionTuning.delays(for: methodName, bundleID: bundleId, d) // LEANKEYS-HOOK: engine-dispatch (tuned delays, LeanKeys.delays.<name> override)
        DetectionCache.name = methodName; DetectionCache.bundleID = bundleId // LEANKEYS-HOOK: engine-dispatch
        // Store base detection result (before overrides) for UI hint
        DetectionCache.setDetectedDefault(for: bundleId, value: (method: "\(m)", delays: d))
        if m == .passthrough { DetectionCache.set(m, d, logKey: "\(methodName) [\(bundleId)]"); return (m, d) } // LEANKEYS-HOOK: engine-dispatch (no per-app override replaces pass-through)

        // Apply per-app profile overrides from snapshot (set on app switch, thread-safe)
        if let profile = DetectionCache.activeProfile {
            var finalMethod = m
            let finalDelays = DelayPreset(rawValue: profile.delayPreset)?.delays ?? d

            // Injection method override
            if profile.injectionOverride >= 0, let inject = InjectionOverride(rawValue: profile.injectionOverride) {
                switch inject {
                case .fast: finalMethod = .fast
                case .slow: finalMethod = .slow
                case .charByChar: finalMethod = .charByChar
                case .selection: finalMethod = .selection
                case .emptyCharPrefix: finalMethod = .emptyCharPrefix
                case .clipboard: finalMethod = .clipboard // LEANKEYS-HOOK: engine-dispatch
                case .auto: break
                }
            }

            let logKey = "override:\(methodName) [\(bundleId)] m=\(finalMethod) d=\(finalDelays)"
            DetectionCache.set(finalMethod, finalDelays, logKey: logKey)
            return (finalMethod, finalDelays)
        }
        let logKey = "\(methodName) [\(bundleId)]" // LEANKEYS-HOOK: debug-log (no role)
        DetectionCache.set(m, d, logKey: logKey); return (m, d)
    }

    let (resolvedMethod, resolvedDelays, resolvedName) = resolveRegistryProfile(bundleId: bundleId, role: role, focusedElement: focusedElement) // LEANKEYS-HOOK: engine-dispatch
    return cached(resolvedMethod, resolvedDelays, resolvedName) // LEANKEYS-HOOK: engine-dispatch
}

private func sendReplacement(backspace bs: Int, chars: [Character], method: InjectionMethod, delays: (UInt32, UInt32, UInt32), proxy: CGEventTapProxy) {
    let str = String(chars)
    Log.info("inject: bs=\(bs) text=\(DebugLog.redact(chars)) method=\(method) delays=\(delays)") // LEANKEYS-HOOK: debug-log

    let perfStart = Log.isEnabled ? CFAbsoluteTimeGetCurrent() : 0 // LEANKEYS-HOOK: debug-log
    // Use TextInjector for synchronized text injection
    TextInjector.shared.injectSync(bs: bs, text: str, method: method, delays: delays, proxy: proxy)
    if perfStart > 0 { let ms = String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - perfStart) * 1000); Log.info("perf: send bs=\(bs) len=\(chars.count) ms=\(ms)") } // LEANKEYS-HOOK: debug-log
}

// MARK: - Focus Change Observer (AXObserver-based)

/// Observes focus changes for special panel apps (Spotlight, Raycast) using AXObserver.
/// Unlike polling on every keystroke, this is event-driven and triggers BEFORE any keystroke.
private class FocusChangeObserver {
    static let shared = FocusChangeObserver()

    private var observers: [pid_t: AXObserver] = [:]
    private var launchObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?

    /// Debounce: prevent rapid-fire processing from multiple AX notifications
    private static var lastProcessedTime: CFAbsoluteTime = 0
    private static let debounceInterval: CFAbsoluteTime = 0.15 // 150ms

    private init() {}

    /// Start observing special panel apps
    func start() {
        // Watch for special panel apps launching
        launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bundleId = app.bundleIdentifier,
                  SpecialPanelAppDetector.isSpecialPanelApp(bundleId) else { return }
            self?.observeApp(app)
        }

        // Watch for termination to clean up observers
        terminateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.stopObserving(pid: app.processIdentifier)
        }

        // Observe already-running special panel apps (e.g., Spotlight is always running)
        for bundleId in SpecialPanelAppDetector.specialPanelApps {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleId) {
                observeApp(app)
            }
        }
    }

    /// Stop all observers
    func stop() {
        [launchObserver, terminateObserver].compactMap { $0 }.forEach {
            NSWorkspace.shared.notificationCenter.removeObserver($0)
        }
        launchObserver = nil
        terminateObserver = nil

        for value in observers.values {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(value), .defaultMode)
        }
        observers.removeAll()
    }

    /// Start observing a specific app
    private func observeApp(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard observers[pid] == nil else { return }

        var observer: AXObserver?

        // Callback for AX notifications - must be a C function pointer
        let callback: AXObserverCallback = { _, element, notification, _ in
            // Debounce: skip if processed recently (prevents rapid-fire from multiple notifications)
            DetectionCache.expire() // LEANKEYS-HOOK: engine-dispatch
            let now = CFAbsoluteTimeGetCurrent()
            guard now - FocusChangeObserver.lastProcessedTime > FocusChangeObserver.debounceInterval else { return }
            FocusChangeObserver.lastProcessedTime = now

            // Dispatch to main thread to avoid race conditions
            DispatchQueue.main.async {
                var pid: pid_t = 0
                AXUIElementGetPid(element, &pid)

                if let app = NSRunningApplication(processIdentifier: pid),
                   let bundleId = app.bundleIdentifier,
                   SpecialPanelAppDetector.isSpecialPanelApp(bundleId)
                {
                    // When special panel app window is destroyed (closed), switch to actual frontmost app
                    if notification == kAXUIElementDestroyedNotification as CFString {
                        if let frontmost = NSWorkspace.shared.frontmostApplication,
                           let frontBundleId = frontmost.bundleIdentifier,
                           frontBundleId != bundleId
                        {
                            Log.info("AX: panel close → \(frontBundleId)")
                            PerAppModeManager.shared.handlePanelClosed(previousApp: frontBundleId)
                        }
                    } else {
                        // Panel focused - handle as app switch
                        Log.info("AX: panel \(bundleId)")
                        SpecialPanelAppDetector.updateLastFrontMostApp(bundleId)
                        SpecialPanelAppDetector.invalidateCache()
                        PerAppModeManager.shared.handleSpecialPanelAppActivated(bundleId)
                    }
                }
            }
        }

        let result = AXObserverCreate(pid, callback, &observer)
        guard result == .success, let observer else { return }

        let appElement = AXUIElementCreateApplication(pid)

        // Observe multiple notification types to catch panel apps like Spotlight
        // which may not fire standard window notifications
        AXObserverAddNotification(observer, appElement, kAXWindowCreatedNotification as CFString, nil)
        AXObserverAddNotification(observer, appElement, kAXFocusedWindowChangedNotification as CFString, nil)
        AXObserverAddNotification(observer, appElement, kAXApplicationActivatedNotification as CFString, nil)
        AXObserverAddNotification(observer, appElement, kAXFocusedUIElementChangedNotification as CFString, nil)
        AXObserverAddNotification(observer, appElement, kAXMainWindowChangedNotification as CFString, nil)
        AXObserverAddNotification(observer, appElement, kAXUIElementDestroyedNotification as CFString, nil)

        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        observers[pid] = observer
    }

    /// Stop observing a specific app
    private func stopObserving(pid: pid_t) {
        guard let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }
}

// MARK: - Per-App Mode Manager

class PerAppModeManager {
    static let shared = PerAppModeManager()

    private var currentBundleId: String?
    private var observer: NSObjectProtocol?

    private init() {}

    /// Get the current frontmost app bundle ID (includes special panel apps like Spotlight)
    func getCurrentBundleId() -> String? {
        currentBundleId
    }

    /// Start observing frontmost app changes
    func start() {
        // IMPORTANT: NSWorkspace notifications are posted to NSWorkspace.shared.notificationCenter,
        // NOT NotificationCenter.default!
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bundleId = app.bundleIdentifier else { return }
            SpecialPanelAppDetector.updateLastFrontMostApp(bundleId)
            SpecialPanelAppDetector.invalidateCache()
            self?.handleAppSwitch(bundleId)
        }

        // Start event-driven detection for special panel apps (Spotlight, Raycast)
        FocusChangeObserver.shared.start()
        FrontmostFocusWatcher.shared.watch(NSWorkspace.shared.frontmostApplication) // LEANKEYS-HOOK: engine-dispatch

        // Handle initial app state if per-app mode is enabled
        if let initialBundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier { // LEANKEYS-HOOK: engine-dispatch
            currentBundleId = initialBundleId // LEANKEYS-HOOK: engine-dispatch
            HotPathState.frontmostBundleID = initialBundleId // LEANKEYS-HOOK: engine-dispatch
            BrowserEditorInjection.prefetchElectronApp(bundleID: initialBundleId, bundleURL: NSWorkspace.shared.frontmostApplication?.bundleURL) // LEANKEYS-HOOK: engine-dispatch
            DetectionCache.activeProfile = SettingsLayout.advancedSettingsApply(advancedMode: AppState.shared.advancedMode) ? AppState.shared.perAppProfiles[initialBundleId] : nil // LEANKEYS-HOOK: engine-dispatch
            AppState.shared.applyPerAppProfile(bundleId: initialBundleId) // LEANKEYS-HOOK: engine-dispatch
        } // LEANKEYS-HOOK: engine-dispatch
        guard AppState.shared.perAppModeEnabled,
              let bundleId = currentBundleId else { return } // LEANKEYS-HOOK: engine-dispatch
        if AppState.shared.hasPerAppMode(bundleId: bundleId) {
            restorePerAppMode(for: bundleId)
        } else {
            AppState.shared.savePerAppMode(bundleId: bundleId, enabled: AppState.shared.isEnabled)
        }
    }

    /// Stop observing
    func stop() {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            self.observer = nil
        }
        FocusChangeObserver.shared.stop()
        FrontmostFocusWatcher.shared.stop() // LEANKEYS-HOOK: engine-dispatch
    }

    /// Called by FocusChangeObserver when a special panel app (Spotlight, Raycast) becomes active.
    /// This is event-driven and happens BEFORE any keystroke, fixing the race condition.
    func handleSpecialPanelAppActivated(_ bundleId: String) {
        guard !(SettingsLayout.advancedSettingsApply(advancedMode: AppState.shared.advancedMode) && SettingsLayout.skipsPanelDetection) else { return } // LEANKEYS-HOOK: copy (copy audit I2; the switch was removed on 2026-12-07)
        spotlightChecked = true // Mark as checked (AXObserver detected it)
        handleAppSwitch(bundleId)
    }

    /// Called when a special panel app (Spotlight, Raycast) closes.
    /// Resets currentBundleId to the previous app so next open triggers proper mode restore.
    func handlePanelClosed(previousApp: String) {
        // Reset to previous app - this ensures next panel open will trigger handleAppSwitch
        currentBundleId = previousApp
        HotPathState.frontmostBundleID = previousApp // LEANKEYS-HOOK: engine-dispatch
        spotlightChecked = false
        DetectionCache.activeProfile = SettingsLayout.advancedSettingsApply(advancedMode: AppState.shared.advancedMode) ? AppState.shared.perAppProfiles[previousApp] : nil // LEANKEYS-HOOK: copy
        // Same order as handleAppSwitch: profile first, then per-app mode
        AppState.shared.applyPerAppProfile(bundleId: previousApp)
        restorePerAppMode(for: previousApp)
    }

    /// Lightweight check for Spotlight only - called on first keystroke.
    /// Spotlight doesn't fire AX notifications, so we need this fallback.
    /// Uses flag to only check once per session (until next app switch).
    private var spotlightChecked = false

    func checkSpotlightOnce() {
        // LEANKEYS-HOOK-BEGIN: engine-dispatch
        // Removed synchronous AX IPC from keyDown hot path; Spotlight/panel focus is handled via FocusChangeObserver
        // and DetectionCache expiry on Cmd+Space / Cmd+key / focus changes.
        // LEANKEYS-HOOK-END
    }

    private func handleAppSwitch(_ bundleId: String, refreshSecureInput: Bool = true) {
        if refreshSecureInput {
            KeyboardHookManager.shared.refreshSecureInputState()
        }
        guard bundleId != currentBundleId else { return }
        Log.info("App: \(currentBundleId ?? "nil") → \(bundleId)")

        // Reset spotlightChecked when leaving any app (for next Spotlight detection)
        spotlightChecked = false
        currentBundleId = bundleId
        HotPathState.frontmostBundleID = bundleId // LEANKEYS-HOOK: engine-dispatch

        Log.refresh() // Re-check debug log file existence on app switch
        EngineRouter.shared.discardPending() // LEANKEYS-HOOK: engine-dispatch (R20: a phrase is never credited to the app switched to)
        RustBridge.clearBuffer()
        clearDetectionCache() // Clear injection method cache on app switch
        // LEANKEYS-HOOK-BEGIN: engine-dispatch
        let frontApp = NSWorkspace.shared.frontmostApplication
        FrontmostFocusWatcher.shared.watch(frontApp) // focus events expire DetectionCache (no TTL while they are live)
        BrowserEditorInjection.prefetchElectronApp(bundleID: bundleId, bundleURL: frontApp?.bundleURL)
        // LEANKEYS-HOOK-END

        // Snapshot per-app profile for keystroke hot path (thread-safe read)
        DetectionCache.activeProfile = SettingsLayout.advancedSettingsApply(advancedMode: AppState.shared.advancedMode) ? AppState.shared.perAppProfiles[bundleId] : nil // LEANKEYS-HOOK: copy

        // Update auto-capitalize state for new app (handles per-app exclusion)
        AppState.shared.updateAutoCapitalizeEngine()

        // Apply per-app profile override (enabled/method).
        // IMPORTANT: Must run BEFORE restorePerAppMode — profile may disable GN,
        // and restorePerAppMode's guard checks profile.enabledState to avoid re-enabling.
        AppState.shared.applyPerAppProfile(bundleId: bundleId)

        guard AppState.shared.perAppModeEnabled else { return }

        if AppState.shared.hasPerAppMode(bundleId: bundleId) {
            restorePerAppMode(for: bundleId)
        } else {
            // New app: save current state so it will be remembered next time
            AppState.shared.savePerAppMode(bundleId: bundleId, enabled: EngineRouter.shared.languageBeforeAutoSwitch ?? AppState.shared.isEnabled) // LEANKEYS-HOOK: engine-dispatch
        }
    }

    /// Restore per-app mode for a bundle ID and update UI
    private func restorePerAppMode(for bundleId: String) {
        // Skip if per-app profile has disabled GN — applyPerAppProfile handles it
        if SettingsLayout.advancedSettingsApply(advancedMode: AppState.shared.advancedMode), // LEANKEYS-HOOK: copy
           let profile = AppState.shared.perAppProfiles[bundleId],
           profile.enabledState != 0 // LEANKEYS-HOOK: engine-dispatch (skip for both ON=1 and OFF=-1)
        {
            return
        }
        guard AppState.shared.perAppModeEnabled,
              AppState.shared.hasPerAppMode(bundleId: bundleId) else { return }

        let mode = AppState.shared.getPerAppMode(bundleId: bundleId)
        Log.info("PerApp: \(mode ? "ON" : "OFF")")
        RustBridge.setEnabled(mode)
        EngineRouter.shared.setEnabled(mode && InputSourceObserver.shared.isAllowedInputSource, explicit: true) // LEANKEYS-HOOK: engine-dispatch
        AppState.shared.setEnabledSilently(mode)
        NotificationCenter.default.post(name: .inputSourceChanged, object: nil)
    }
}

// MARK: - Notifications

extension Notification.Name {
    static let toggleVietnamese = Notification.Name("toggleVietnamese")
    static let shortcutChanged = Notification.Name("shortcutChanged")
    static let restoreShortcutChanged = Notification.Name("restoreShortcutChanged")
    static let secondaryShortcutChanged = Notification.Name("secondaryShortcutChanged")
    static let shortcutRecorded = Notification.Name("shortcutRecorded")
    static let shortcutRecordingCancelled = Notification.Name("shortcutRecordingCancelled")
}
// LEANKEYS-HOOK-BEGIN: debug-log
private extension Log {
    static func readIsEnabledLocked() -> Bool {
        lock.lock()
        if let state = _enabled {
            lock.unlock()
            return state
        }
        let on = DebugLog.isOnAfterExpiry()
        _enabled = on
        lock.unlock()
        if on {
            startPerfLogging()
        } else {
            DispatchQueue.main.async {
                lock.withLock {
                    perfTimer?.invalidate()
                    perfTimer = nil
                }
            }
        }
        return on
    }
}
// LEANKEYS-HOOK-END
// LEANKEYS-HOOK-BEGIN: engine-dispatch
private func refreshActiveProfileForCurrentApp() {
    guard Thread.isMainThread,
          let bundleID = PerAppModeManager.shared.getCurrentBundleId(),
          SettingsLayout.advancedSettingsApply(advancedMode: AppState.shared.advancedMode) else {
        DetectionCache.activeProfile = nil
        return
    }
    DetectionCache.activeProfile = AppState.shared.perAppProfiles[bundleID]
}

private extension DetectionCache {
    static func getLocked() -> (InjectionMethod, (UInt32, UInt32, UInt32))? {
        expiryLock.withLock {
            guard let entry = _result, _valid,
                  CFAbsoluteTimeGetCurrent() - _timestamp < (_focusEventsLive ? liveTTL : ttl) else { return nil }
            return (entry.method, entry.delays)
        }
    }

    static func setLocked(_ method: InjectionMethod, _ delays: (UInt32, UInt32, UInt32), logKey: String) {
        let shouldLog: Bool = expiryLock.withLock {
            _result = (method, delays)
            _valid = generation == detectGeneration // a focus move during a slow detection leaves it unused
            _timestamp = CFAbsoluteTimeGetCurrent()
            if method != .passthrough, logKey != _lastLoggedKey {
                _lastLoggedKey = logKey
                return true
            }
            return false
        }
        if shouldLog {
            Log.method(logKey)
        }
    }

    static func clearLocked() {
        expiryLock.withLock {
            _result = nil
            _valid = false
        }
    }
}

/// Expires `DetectionCache` the moment focus moves inside the frontmost app (AXFocusedUIElementChanged,
/// AXFocusedWindowChanged), so a cached injection method is never reused for a field it was not detected in, however
/// long the user pauses. Checked on 2026-12-06: Chrome reports JS `focus()` moves and VS Code (Electron) its editor
/// switches. The callback runs on main in the common modes (menus and scrolling included).
final class FrontmostFocusWatcher {
    static let shared = FrontmostFocusWatcher()
    private var observer: AXObserver?
    private var pid: pid_t = 0

    /// Watches `app` instead of the previous one. Main thread.
    func watch(_ app: NSRunningApplication?) {
        let newPID = app?.processIdentifier ?? 0
        guard newPID != pid || observer == nil else { return }
        stop()
        pid = newPID
        guard newPID > 0 else { return }
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, _, _ in DetectionCache.expire() }
        guard AXObserverCreate(newPID, callback, &created) == .success, let created else { return }
        let element = AXUIElementCreateApplication(newPID)
        let focus = AXObserverAddNotification(created, element, kAXFocusedUIElementChangedNotification as CFString, nil)
        guard focus == .success || focus == .notificationAlreadyRegistered else { return }
        AXObserverAddNotification(created, element, kAXFocusedWindowChangedNotification as CFString, nil)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        observer = created
        DetectionCache.expire()
        DetectionCache.focusEventsLive = true
    }

    func stop() {
        DetectionCache.focusEventsLive = false
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        pid = 0
    }
}

private extension KeyboardHookManager {
    /// Spawns a dedicated `.userInteractive` Thread with its own `CFRunLoop` to host the `CGEventTap`
    /// so Main Thread / SwiftUI / AXObserver work never stalls or times out keyboard callbacks.
    func startDedicatedEventTap(useSessionTap: Bool, mask: CGEventMask) -> Bool {
        final class TapStartBox {
            let lock = NSLock()
            var tap: CFMachPort?
            var source: CFRunLoopSource?
            var rl: CFRunLoop?
            var timedOut = false
        }
        let box = TapStartBox()
        let ready = DispatchSemaphore(value: 0)

        let thread = Thread {
            let tap: CFMachPort? = if useSessionTap {
                CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                  options: .defaultTap, eventsOfInterest: mask,
                                  callback: keyboardCallback, userInfo: nil)
            } else {
                CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap,
                                  options: .defaultTap, eventsOfInterest: mask,
                                  callback: keyboardCallback, userInfo: nil)
                    ?? CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                         options: .defaultTap, eventsOfInterest: mask,
                                         callback: keyboardCallback, userInfo: nil)
            }

            guard let tap,
                  let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
                ready.signal()
                return
            }

            let rl = CFRunLoopGetCurrent()
            let shouldRun: Bool = box.lock.withLock {
                if box.timedOut { return false }
                box.tap = tap
                box.source = source
                box.rl = rl
                return true
            }
            guard shouldRun else {
                CFMachPortInvalidate(tap)
                return
            }
            CFRunLoopAddSource(rl, source, .commonModes)
            ready.signal()

            CFRunLoopRun()
        }
        thread.name = "io.github.anlvdt.leankeys.eventtap"
        thread.qualityOfService = .userInteractive
        thread.start()
        _ = ready.wait(timeout: .now() + 2.0)

        let started: (CFMachPort, CFRunLoopSource, CFRunLoop)? = box.lock.withLock {
            if let tap = box.tap, let source = box.source, let rl = box.rl {
                return (tap, source, rl)
            }
            box.timedOut = true
            return nil
        }
        guard let (tap, source, rl) = started else {
            return false
        }
        tapLock.withLock {
            eventTap = tap
            runLoopSource = source
            tapRunLoop = rl
            tapThread = thread
        }
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func installDefaultsObserver() {
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { _ in
            HotPathState.syncFromDefaults()
        }
    }

    func stopDedicatedEventTap() {
        let (tap, src, rl) = tapLock.withLock { () -> (CFMachPort?, CFRunLoopSource?, CFRunLoop?) in
            let current = (eventTap, runLoopSource, tapRunLoop)
            eventTap = nil
            runLoopSource = nil
            tapRunLoop = nil
            tapThread = nil
            return current
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let src, let rl {
            CFRunLoopRemoveSource(rl, src, .commonModes)
        }
        if let rl {
            CFRunLoopStop(rl)
        }
        if let obs = defaultsObserver {
            NotificationCenter.default.removeObserver(obs)
            defaultsObserver = nil
        }
    }

    /// Verifies the active CGEventTap is still valid and enabled; recreates it if macOS invalidated it
    /// (e.g. across sleep/wake, screen lock/unlock, or tap timeout).
    func verifyOrRecreateTap(reason: String) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.verifyOrRecreateTap(reason: reason) }
            return
        }
        guard isRunning else { return }
        guard let tap = getTap() else {
            Log.info("\(reason): event tap missing → recreating")
            restart()
            return
        }
        if !CFMachPortIsValid(tap) {
            Log.info("\(reason): event tap invalidated → recreating")
            restart()
            return
        }
        if !CGEvent.tapIsEnabled(tap: tap) {
            CGEvent.tapEnable(tap: tap, enable: true)
            Log.info("\(reason): event tap was disabled, re-enabled")
        }
    }
}

/// Bounded UTF-16 word-restore helper: strictly gated on GoNhanh + AXCircuitBreaker, reads ONLY the last <= 32
/// UTF-16 code units via `kAXStringForRangeParameterizedAttribute` (never full `kAXValueAttribute`).
private func getWordToRestoreBounded() -> String? {
    if IsSecureEventInputEnabled() { return nil }
    guard EngineRouter.shared.active == .gonhanh else { return nil }
    let bundleID = DetectionCache.bundleID ?? HotPathState.frontmostBundleID
    guard AXCircuitBreaker.shared.shouldAllow(bundleID: bundleID) else { return nil }

    let sysWide = axSystemWideBounded()
    var focusedRef: CFTypeRef?
    guard AXUIElementCopyAttributeValue(sysWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
          let focusedObj = focusedRef else {
        AXCircuitBreaker.shared.recordFailure(bundleID: bundleID)
        return nil
    }
    let element = focusedObj as! AXUIElement

    var rangeRef: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
          let rv = rangeRef else {
        AXCircuitBreaker.shared.recordFailure(bundleID: bundleID)
        return nil
    }
    var selRange = CFRange(location: 0, length: 0)
    guard AXValueGetValue(rv as! AXValue, .cfRange, &selRange),
          let window = WordRestoreWindow.queryRange(cursorUTF16: selRange.location) else {
        AXCircuitBreaker.shared.recordSuccess(bundleID: bundleID)
        return nil
    }

    var cfWindowRange = CFRange(location: window.location, length: window.length)
    guard let axWindowRange = AXValueCreate(.cfRange, &cfWindowRange) else { return nil }
    var windowTextRef: CFTypeRef?
    guard AXUIElementCopyParameterizedAttributeValue(
        element,
        kAXStringForRangeParameterizedAttribute as CFString,
        axWindowRange,
        &windowTextRef
    ) == .success,
          let windowText = windowTextRef as? String else {
        AXCircuitBreaker.shared.recordFailure(bundleID: bundleID)
        return nil
    }

    AXCircuitBreaker.shared.recordSuccess(bundleID: bundleID)
    return WordRestoreWindow.extractWord(fromWindow: windowText)
}

/// Circuit-breaker-gated AX focused-element query for `detectMethod()`.
private func queryFocusedElementBounded(frontBundleId: String?) -> (role: String?, bundleId: String?, focusedElement: AXUIElement?) {
    guard AXCircuitBreaker.shared.shouldAllow(bundleID: frontBundleId) else {
        return (nil, nil, nil)
    }
    let sysWide = axSystemWideBounded()
    var focusedRef: CFTypeRef?
    let axStart = CFAbsoluteTimeGetCurrent()
    let focusStatus = AXUIElementCopyAttributeValue(sysWide, kAXFocusedUIElementAttribute as CFString, &focusedRef)
    let axMs = (CFAbsoluteTimeGetCurrent() - axStart) * 1000
    var detectedRole: String?
    var detectedBundle: String?
    var detectedElement: AXUIElement?

    if focusStatus == .success, let el = focusedRef {
        let axEl = el as! AXUIElement
        detectedElement = axEl

        var roleVal: CFTypeRef?
        let roleStatus = AXUIElementCopyAttributeValue(axEl, kAXRoleAttribute as CFString, &roleVal)
        detectedRole = roleVal as? String

        var pid: pid_t = 0
        if AXUIElementGetPid(axEl, &pid) == .success,
           let app = NSRunningApplication(processIdentifier: pid) {
            detectedBundle = app.bundleIdentifier
        }
        // Both queries stalled the tap: count their total time, and a role query the app could not answer
        // (cannotComplete: it is busy or hung), not only the focus query (audit 2026-12-07).
        let totalMs = (CFAbsoluteTimeGetCurrent() - axStart) * 1000
        let roleAnswered = roleStatus != .cannotComplete && roleStatus != .apiDisabled
        AXCircuitBreaker.shared.record(bundleID: detectedBundle ?? frontBundleId, succeeded: roleAnswered, elapsedMs: totalMs)
    } else if focusStatus == .cannotComplete || focusStatus == .apiDisabled || focusStatus == .failure || axMs > AXCircuitBreaker.slowCallMs {
        AXCircuitBreaker.shared.recordFailure(bundleID: frontBundleId)
    }
    if Log.isEnabled, axMs > 30 {
        Log.info("AX detect slow: \(Int(axMs))ms app=\(detectedBundle ?? frontBundleId ?? "nil")")
    }
    return (detectedRole, detectedBundle, detectedElement)
}

/// Unified passthrough & compatibility profile resolution backed by `AppCompatibilityRegistry`.
private func resolveRegistryProfile(
    bundleId: String,
    role: String?,
    focusedElement: AXUIElement?
) -> (InjectionMethod, (UInt32, UInt32, UInt32), String) {
    if bundleId == "com.apple.ScreenContinuity" {
        return (.passthrough, (0, 0, 0), "pass:iphone")
    }
    let axStart = CFAbsoluteTimeGetCurrent()
    var anyAXFailed = false
    let (why, reasonFailed) = KeyPassthrough.reasonWithAXStatus(bundleID: bundleId, focused: focusedElement)
    if reasonFailed { anyAXFailed = true }
    if let why {
        if focusedElement != nil {
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - axStart) * 1000
            if anyAXFailed || elapsedMs > AXCircuitBreaker.slowCallMs {
                AXCircuitBreaker.shared.record(bundleID: bundleId, succeeded: !anyAXFailed, elapsedMs: elapsedMs)
            }
        }
        return (.passthrough, (0, 0, 0), "pass:" + why)
    }

    let isOptInRemote = AppCompatibilityRegistry.remoteBundleIDs.contains(bundleId)
        && KeyPassthrough.vietnameseRemotes().contains(bundleId)

    var isProseMirror = false
    if role == "AXTextArea", let el = focusedElement,
       AppCompatibilityRegistry.browsers.contains(bundleId) || BrowserEditorInjection.isElectronAppCached(bundleID: bundleId) {
        let (classes, domFailed) = BrowserEditorInjection.domClassesWithStatus(of: el)
        if domFailed { anyAXFailed = true }
        isProseMirror = BrowserEditorInjection.isProseMirror(role: role, domClasses: classes)
    }

    if focusedElement != nil {
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - axStart) * 1000
        if anyAXFailed || elapsedMs > AXCircuitBreaker.slowCallMs {
            AXCircuitBreaker.shared.record(bundleID: bundleId, succeeded: !anyAXFailed, elapsedMs: elapsedMs)
        }
    }

    let profile = AppCompatibilityRegistry.profile(
        bundleID: bundleId,
        role: role,
        isProseMirror: isProseMirror,
        isOptInRemote: isOptInRemote,
        browserEditorMethod: BrowserEditorInjection.method()
    )
    let mappedMethod: InjectionMethod = switch profile.strategy {
    case .fast: .fast
    case .slow: .slow
    case .charByChar: .charByChar
    case .selection: .selection
    case .axDirect: .axDirect
    case .emptyCharPrefix: .emptyCharPrefix
    case .syncProxy: .syncProxy
    case .clipboard: .clipboard
    case .passthrough: .passthrough
    }
    return (mappedMethod, profile.delays, profile.name)
}
// LEANKEYS-HOOK-END
