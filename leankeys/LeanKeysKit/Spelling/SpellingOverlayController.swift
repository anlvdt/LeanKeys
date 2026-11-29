import AppKit
import Foundation

/// Red wavy underlines under the misspelled words of the focused text field (spec C).
///
/// After a typing pause a scan reads the field through Accessibility on a private queue, checks each word with
/// `SpellingChecker`, asks the app where each wrong word is, and draws the marks in click-through panels, one per
/// screen. Any key, scroll, click or app switch hides the marks at once and cancels the scan in flight (a token
/// per scan: a stale answer is dropped). Event monitors exist only while the feature is on. Nothing typed is
/// logged: the debug line carries counts only.
public final class SpellingOverlayController {
    public static let shared = SpellingOverlayController()

    /// Delay before a rescan after a click, scroll or app switch (the field needs a moment to settle).
    static let settleDelay: TimeInterval = 0.4
    /// A scan that spends longer than this on `AXBoundsForRange` draws nothing.
    static let boundsBudget: TimeInterval = 0.4

    /// The marks on screen now (main thread).
    public private(set) var marks: [SpellingMark] = []

    private let scanQueue = DispatchQueue(label: "leankeys.spelling.scan", qos: .userInitiated)
    private let lock = NSLock()
    private var token: UInt64 = 0
    private var enabled = false
    /// Bumped whenever the hover is reset or hidden: a hover lookup that returns later shows nothing.
    private var hoverToken: UInt64 = 0

    // Main thread only.
    private var started = false
    private var router: EngineRouter?
    private var inject: ((Int, [Character]) -> Void)?
    private var pendingScan: DispatchWorkItem?
    private var monitors: [Any] = []
    /// Only while marks are on screen: a global mouse-move monitor wakes the app on every move.
    private var moveMonitor: Any?
    private var appSwitchObserver: NSObjectProtocol?
    private var panels: [NSPanel] = []
    private var drawnField: SpellingField?
    private var hover = SpellingHover()
    private var hoverTimer: Timer?
    /// The clickable correction list (separate from the prediction panel's instance).
    private let hoverPanel = CandidatePanelController(hint: nil)  // clicks only: no key hint

    init() {}

    // MARK: - Lifecycle

    /// Called once from `PredictionController.start`. `inject` types the fallback of the replace action.
    public func start(router: EngineRouter, inject: @escaping (Int, [Character]) -> Void) {
        onMain {
            self.router = router
            self.inject = inject
            self.started = true
            if self.appSwitchObserver == nil {
                self.appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
                    forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
                ) { [weak self] _ in
                    guard let self, self.isEnabled else { return }
                    self.hide()
                    self.scheduleScan(after: Self.settleDelay)
                }
            }
            self.applyEnabled(PredictionController.shared.spellingEnabled)
        }
    }

    public func setEnabled(_ on: Bool) {
        onMain { self.applyEnabled(on) }
    }

    private func applyEnabled(_ on: Bool) {
        lock.withLock { enabled = on }
        if on && started {
            installMonitors()
        } else {
            removeMonitors()
            hide()
        }
    }

    private var isEnabled: Bool { lock.withLock { enabled } }

    /// Any key: hide the marks now, cancel a scan in flight, scan again once the typist pauses. Called from the key hook.
    public func keyPressed(pauseDelay: TimeInterval) {
        guard isEnabled else { return }
        bumpToken()
        onMain {
            guard self.isEnabled else { return }
            self.hide()
            self.scheduleScan(after: pauseDelay)
        }
    }

    public func hide() {
        onMain {
            self.bumpToken()
            self.pendingScan?.cancel()
            self.pendingScan = nil
            self.drawnField = nil
            self.marks = []
            self.resetHover()
            self.removeMoveMonitor()
            self.panels.forEach { $0.orderOut(nil) }
            self.panels = []
        }
    }

    // MARK: - Event monitors

    private func installMonitors() {
        guard monitors.isEmpty else { return }
        // Global monitors see events of other apps only and need no permission beyond Accessibility.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .rightMouseDown],
                                                     handler: { [weak self] _ in
            guard let self, self.isEnabled else { return }
            // A settle rescan is already waiting and nothing is drawn: only push it back (no panel or token work).
            if self.pendingScan != nil && self.marks.isEmpty {
                self.scheduleScan(after: Self.settleDelay)
                return
            }
            self.hide()
            self.scheduleScan(after: Self.settleDelay)
        }) {
            monitors.append(m)
        }
    }

    private func removeMonitors() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        removeMoveMonitor()
    }

    private func installMoveMonitor() {
        guard moveMonitor == nil else { return }
        moveMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in
            self?.mouseMoved()
        })
    }

    private func removeMoveMonitor() {
        if let m = moveMonitor { NSEvent.removeMonitor(m) }
        moveMonitor = nil
    }

    /// The caret list is showing rows: the hover list gives way (main thread or not).
    func caretListShown() {
        onMain {
            if self.hover.isActive || self.hoverPanel.isVisible { self.resetHover() }
        }
    }

    // MARK: - Hover and replace (spec D)

    /// Main thread. No Accessibility: only the marks' rects. The global monitor never sees events over our own list,
    /// so the timer re-reads the mouse position as well.
    private func mouseMoved() {
        guard isEnabled, !marks.isEmpty || hover.isActive else { return }
        feedHover()
        startHoverTimerIfNeeded()
    }

    private func feedHover() {
        let cocoa = NSEvent.mouseLocation
        let quartz = CGPoint(x: cocoa.x, y: CaretLocator.primaryScreenHeight - cocoa.y)
        let over = hoverPanel.containsScreenPoint(cocoa)
        let now = CFAbsoluteTimeGetCurrent()
        _ = hover.mouse(at: quartz, now: now, marks: marks, overPanel: over)
    }

    private func startHoverTimerIfNeeded() {
        guard hoverTimer == nil, hover.isActive else { return }
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            self?.hoverTick()
        }
    }

    private func hoverTick() {
        guard isEnabled else { resetHover(); return }
        feedHover()
        switch hover.tick(now: CFAbsoluteTimeGetCurrent()) {
        case .none: break
        case .hide:
            hoverToken &+= 1
            hoverPanel.hide()
        case .show(let index): showHover(index: index)
        }
        if !hover.isActive { stopHoverTimer() }
    }

    private func stopHoverTimer() {
        hoverTimer?.invalidate()
        hoverTimer = nil
    }

    /// Main thread: forgets the hover and hides the list.
    private func resetHover() {
        hoverToken &+= 1
        hover.reset()
        stopHoverTimer()
        hoverPanel.hide()
    }

    /// Re-reads the word under the mouse and looks up its corrections off the main thread, then shows the list.
    private func showHover(index: Int) {
        guard marks.indices.contains(index), let field = drawnField,
              let checker = PredictionController.shared.spellingChecker, let router else { return }
        let mark = marks[index]
        let context = PredictionController.shared.spellingContext(isVietnamese: router.currentVietnamese)
        let tokenNow = currentToken()
        let hoverNow = hoverToken
        scanQueue.async { [weak self] in
            guard let self, tokenNow == self.currentToken() else { return }
            // Text changed without the frame changing: drop the mark and scan again.
            guard AXElementTextAccess(element: field.element).string(in: mark.range) == mark.word else {
                DispatchQueue.main.async { [weak self] in
                    guard let self, tokenNow == self.currentToken() else { return }
                    self.hide()
                    self.rescanSoon()
                }
                return
            }
            let fixes = checker.corrections(for: mark.word, context: context) ?? []
            DispatchQueue.main.async { [weak self] in
                // The mouse may have left (or the caret list taken over) while the lookup ran.
                guard let self, tokenNow == self.currentToken(), hoverNow == self.hoverToken,
                      self.hover.isShowing(index) else { return }
                // A wrong word with no correction shows nothing.
                guard !fixes.isEmpty else { self.hoverPanel.hide(); return }
                let rows = fixes.enumerated().map { i, fix in
                    PredictionCandidate(id: "spell-\(i)", display: fix, insertion: fix, deleteCount: 0,
                                        kind: .correction, score: 0)
                }
                let anchor = CaretLocator.CaretAnchor(
                    rect: CaretLocator.cocoaRect(fromQuartz: mark.rect, primaryScreenHeight: CaretLocator.primaryScreenHeight),
                    isFieldFallback: false)
                self.hoverPanel.show(candidates: rows, anchor: anchor) { [weak self] row in
                    guard fixes.indices.contains(row) else { return }
                    self?.accept(fixes[row], for: mark, in: field)
                }
            }
        }
    }

    /// A row was clicked (main thread): marks and list vanish at once, the replace runs on the scan queue.
    private func accept(_ correction: String, for mark: SpellingMark, in field: SpellingField) {
        hide()
        // `hide` bumped the token: any later change (a key press bumps it too) means the user typed meanwhile.
        let acceptToken = currentToken()
        scanQueue.async { [weak self] in
            let outcome = SpellingReplacer.replace(mark, with: correction, access: AXElementTextAccess(element: field.element),
                                                   isStale: { self?.currentToken() != acceptToken }) { text in
                // The normal injection path types over the selected word. Synchronous so the caret restore comes after.
                // `inject` has no result, so a refusal (passthrough) is caught by the replacer's read-back instead.
                DispatchQueue.main.sync {
                    guard let inject = self?.inject else { return false }
                    inject(0, Array(text))
                    return true
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if DebugLog.isOn {
                    let line: String
                    switch outcome {
                    case .written: line = "[spell] replace ok"
                    case .typed: line = "[spell] replace=typed"
                    case .stale: line = "[spell] replace=stale role=\(field.role)"
                    case .failed: line = "[spell] replace=fail role=\(field.role)"
                    }
                    DebugLog.appendLine(line + "\n")
                }
                if outcome == .written || outcome == .typed {
                    // The text changed under Vikey: forget the word and drop the mirror's pending text (not learned).
                    self.router?.resetWordAfterPrediction(deleteCount: 0, inserted: [])
                    self.router?.mirror.discard()
                }
                self.rescanSoon()
            }
        }
    }

    private func rescanSoon() {
        guard isEnabled else { return }
        scheduleScan(after: Self.settleDelay)
    }

    // MARK: - Scan

    private func scheduleScan(after delay: TimeInterval, retried: Bool = false) {
        pendingScan?.cancel()
        let tokenNow = currentToken()
        let work = DispatchWorkItem { [weak self] in self?.beginScan(token: tokenNow, retried: retried) }
        pendingScan = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, delay), execute: work)
    }

    private func beginScan(token scanToken: UInt64, retried: Bool) {
        pendingScan = nil
        guard scanToken == currentToken(), isEnabled else { return }
        let controller = PredictionController.shared
        guard controller.spellingEnabled, let checker = controller.spellingChecker, let router else { return }
        let context = controller.spellingContext(isVietnamese: router.currentVietnamese)
        let primaryHeight = CaretLocator.primaryScreenHeight
        // Screens as Quartz rects, taken here: NSScreen belongs to the main thread.
        let screens = NSScreen.screens.map { screen -> CGRect in
            CGRect(x: screen.frame.minX, y: primaryHeight - screen.frame.maxY,
                   width: screen.frame.width, height: screen.frame.height)
        }
        scanQueue.async { [weak self] in
            guard let self, scanToken == self.currentToken() else { return }
            let started = CFAbsoluteTimeGetCurrent()
            guard let field = SpellingFieldReader.read(excluded: { controller.isSpellingExcluded($0) }) else { return }
            var found = SpellingScan.wrongWords(in: field.text, offset: field.textOffset, caret: field.caret,
                                                checker: checker, context: context)
            let words = SpellingScan.wordCount(in: field.text)
            let wrong = found.count
            var overBudget = false
            var wrapped = Set<Int>()
            for i in found.indices {
                if scanToken != self.currentToken() { return }
                if CFAbsoluteTimeGetCurrent() - started > Self.boundsBudget { overBudget = true; break }
                let ns = found[i].word as NSString
                let firstLen = ns.rangeOfComposedCharacterSequence(at: 0).length
                let lastRange = ns.rangeOfComposedCharacterSequence(at: ns.length - 1)
                let first = SpellingFieldReader.bounds(for: NSRange(location: found[i].range.location, length: firstLen),
                                                       in: field)
                let last = SpellingFieldReader.bounds(for: NSRange(location: found[i].range.location + lastRange.location,
                                                                   length: lastRange.length), in: field)
                let whole = SpellingFieldReader.bounds(for: found[i].range, in: field)
                guard let first, let last, let whole else { continue }  // rect stays .zero: implausible
                if SpellingScan.isWrapped(first: first, last: last) { wrapped.insert(i); continue }
                found[i].rect = whole
            }
            // A wrapped word has no single line for a wave: dropped, and not counted as a bad answer.
            found = found.enumerated().filter { !wrapped.contains($0.offset) }.map(\.element)
            let drawable = overBudget ? [] : SpellingScan.plausible(found, elementFrame: field.frame, screens: screens)
            let ms = (CFAbsoluteTimeGetCurrent() - started) * 1000
            if DebugLog.isOn {
                DebugLog.appendLine(Self.logLine(words: words, wrong: wrong, ms: ms, role: field.role) + "\n")
            }
            // Still the same field, in the same place? Checked here, off the main thread (bounded AX calls).
            let unchanged = scanToken == self.currentToken() && SpellingFieldReader.isStillFocused(field)
                && SpellingFieldReader.currentFrame(of: field).map { Self.sameFrame($0, field.frame) } == true
            DispatchQueue.main.async { [weak self] in
                self?.finishScan(token: scanToken, field: field, marks: drawable, unchanged: unchanged, retried: retried)
            }
        }
    }

    /// Main thread, no Accessibility: compares tokens and draws. `unchanged` is the scan queue's last look at the field.
    private func finishScan(token scanToken: UInt64, field: SpellingField, marks drawable: [SpellingMark],
                            unchanged: Bool, retried: Bool) {
        guard scanToken == currentToken(), isEnabled, PredictionController.shared.spellingEnabled else { return }
        guard unchanged else {
            // The field moved, resized or lost focus since the scan: scan again once, never draw the stale rects.
            if !retried { scheduleScan(after: 0, retried: true) }
            return
        }
        guard !drawable.isEmpty else { return }
        draw(drawable, field: field)
    }

    // MARK: - Drawing

    private func draw(_ drawable: [SpellingMark], field: SpellingField) {
        panels.forEach { $0.orderOut(nil) }
        panels = []
        marks = drawable
        drawnField = field
        installMoveMonitor()
        let primaryHeight = CaretLocator.primaryScreenHeight
        let cocoaRects = drawable.map { CaretLocator.cocoaRect(fromQuartz: $0.rect, primaryScreenHeight: primaryHeight) }
        for screen in NSScreen.screens {
            let local = cocoaRects.filter { $0.intersects(screen.frame) }
                .map { $0.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY) }
            guard !local.isEmpty else { continue }
            let panel = Self.makePanel(frame: screen.frame)
            let view = SquiggleView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.rects = local
            panel.contentView = view
            panel.orderFrontRegardless()
            panels.append(panel)
        }
    }

    private final class UnfocusablePanel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    private static func makePanel(frame: NSRect) -> NSPanel {
        let panel = UnfocusablePanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        return panel
    }

    /// Draws a red wave along the bottom of each rect.
    private final class SquiggleView: NSView {
        var rects: [NSRect] = []
        override var isFlipped: Bool { false }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.systemRed.setStroke()
            let amplitude: CGFloat = 1.5, half: CGFloat = 2
            for r in rects {
                let path = NSBezierPath()
                path.lineWidth = 1.5
                path.lineCapStyle = .round
                let base = r.minY + 1.5 + amplitude
                var x = r.minX
                path.move(to: NSPoint(x: x, y: base))
                var up = true
                while x < r.maxX {
                    x = min(x + half, r.maxX)
                    path.line(to: NSPoint(x: x, y: base + (up ? amplitude : -amplitude)))
                    up.toggle()
                }
                path.stroke()
            }
        }
    }

    // MARK: - Helpers

    private func bumpToken() { lock.withLock { token &+= 1 } }
    private func currentToken() -> UInt64 { lock.withLock { token } }

    private func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    static func sameFrame(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 1 && abs(a.minY - b.minY) < 1 && abs(a.width - b.width) < 1 && abs(a.height - b.height) < 1
    }

    /// `[spell] scan words=N wrong=M ms=X role=R`: counts and a role name, never a word.
    public static func logLine(words: Int, wrong: Int, ms: Double, role: String) -> String {
        String(format: "[spell] scan words=%d wrong=%d ms=%.1f role=%@", words, wrong, ms, role)
    }
}
