import AppKit
import ApplicationServices
import Foundation

/// Resolves the screen rectangle (in AppKit/Cocoa bottom-left screen coordinates) of the active text caret
/// so the 4A+ candidate bar can float right next to the user's cursor.
///
/// Safety:
/// - Never mutates `AXUIElementCreateSystemWide()` timeouts; uses `AXUIElementCreateApplication(pid)` bounded to 25 ms.
/// - Returns `nil` for secure fields, search boxes, combo/address bars, or non-zero selections.
public enum CaretLocator {
    static let axTimeout: Float = 0.025

    public struct CaretAnchor: Equatable {
        /// Screen rect in Cocoa coordinates (origin bottom-left of primary screen).
        public let rect: CGRect
        public let isFieldFallback: Bool
    }

    /// Converts a Quartz/AX global rect (origin top-left of primary screen, y down) to Cocoa screen coordinates.
    public static func cocoaRect(fromQuartz rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        guard rect.width >= 0, rect.height >= 0, primaryScreenHeight > 0 else { return .zero }
        let y = primaryScreenHeight - rect.origin.y - rect.height
        return CGRect(x: rect.origin.x, y: y, width: rect.width, height: rect.height)
    }

    public static var primaryScreenHeight: CGFloat {
        if let primary = NSScreen.screens.first(where: { $0.frame.origin == .zero }) {
            return primary.frame.height
        }
        return NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 0
    }

    /// Every display's frame in Quartz/AX coordinates (origin top-left of the primary screen, y down).
    public static func quartzScreenFrames(primaryScreenHeight h: CGFloat) -> [CGRect] {
        NSScreen.screens.map { CGRect(x: $0.frame.minX, y: h - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }
    }

    /// Fields at most this tall get the field-frame fallback when the app hides the caret. In a taller field (an
    /// editor, a terminal, a whole web page) the caret could be anywhere, so the list stays hidden instead of
    /// showing far from it.
    static let maxFallbackFieldHeight: CGFloat = 120

    /// Queries the frontmost application's focused element for caret bounds. Returns nil when disallowed or unavailable.
    public static func currentAnchor(pid: pid_t? = NSWorkspace.shared.frontmostApplication?.processIdentifier) -> CaretAnchor? {
        guard let pid else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, axTimeout)

        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let focusedRef, CFGetTypeID(focusedRef) == AXUIElementGetTypeID()
        else { return nil }

        let element = focusedRef as! AXUIElement
        AXUIElementSetMessagingTimeout(element, axTimeout)

        // Role, frame and selection in one round trip; the frame is needed to sanity-check the caret rect.
        // The DOM classes ride along (no extra round trip) to tell a web spreadsheet's cell editor.
        let names = [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXSelectedTextRangeAttribute,
                     "AXDOMClassList"] as CFArray
        var valuesRef: CFArray?
        let values: [AnyObject?]
        if AXUIElementCopyMultipleAttributeValues(element, names, AXCopyMultipleAttributeOptions(rawValue: 0), &valuesRef) == .success,
           let batch = valuesRef as? [AnyObject], batch.count == 5 {
            values = batch
        } else {
            // Apps that do not answer the batch call: one attribute at a time.
            values = (names as! [CFString]).map { name in
                var v: CFTypeRef?
                return AXUIElementCopyAttributeValue(element, name, &v) == .success ? v : nil
            }
        }

        let role = values[0] as? String
        if role == "AXSecureTextField" || role == "AXSearchField" || role == "AXComboBox" {
            return nil
        }
        // Google Sheets' cell editor: Tab and ↓ move between cells there (`Spreadsheets`).
        if let classes = values[4] as? [String], Spreadsheets.isWebCellEditor(domClasses: classes) {
            return nil
        }

        let screenH = primaryScreenHeight
        guard screenH > 0 else { return nil }

        var elementFrame: CGRect?
        var origin = CGPoint.zero
        var size = CGSize.zero
        if let pos = axValue(values[1], .cgPoint), AXValueGetValue(pos, .cgPoint, &origin),
           let sz = axValue(values[2], .cgSize), AXValueGetValue(sz, .cgSize, &size) {
            elementFrame = CGRect(origin: origin, size: size)
        }

        // 1. Standard AXSelectedTextRange -> AXBoundsForRange
        var rangeBounds: CGRect?
        if let rangeValue = axValue(values[3], .cfRange) {
            var range = CFRange()
            if AXValueGetValue(rangeValue, .cfRange, &range) {
                if range.length > 0 { return nil }
                var boundsRef: CFTypeRef?
                if AXUIElementCopyParameterizedAttributeValue(
                    element,
                    kAXBoundsForRangeParameterizedAttribute as CFString,
                    rangeValue,
                    &boundsRef
                ) == .success, let bounds = axValue(boundsRef, .cgRect) {
                    var quartz = CGRect.zero
                    if AXValueGetValue(bounds, .cgRect, &quartz) { rangeBounds = quartz }
                }
            }
        }

        // 2. WebKit / Chromium fallback: AXSelectedTextMarkerRange -> AXBoundsForTextMarkerRange (only asked when 1 fails).
        let markerBounds: () -> CGRect? = {
            var markerRangeRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, "AXSelectedTextMarkerRange" as CFString, &markerRangeRef) == .success,
                  let markerRangeRef
            else { return nil }
            var boundsRef: CFTypeRef?
            guard AXUIElementCopyParameterizedAttributeValue(
                element,
                "AXBoundsForTextMarkerRange" as CFString,
                markerRangeRef,
                &boundsRef
            ) == .success, let bounds = axValue(boundsRef, .cgRect) else { return nil }
            var quartz = CGRect.zero
            return AXValueGetValue(bounds, .cgRect, &quartz) ? quartz : nil
        }

        return anchor(role: role, rangeBounds: rangeBounds, markerBounds: markerBounds, elementFrame: elementFrame,
                      screens: quartzScreenFrames(primaryScreenHeight: screenH), primaryScreenHeight: screenH)
    }

    /// The decision behind `currentAnchor`, without AX: picks the first believable caret rect (all rects in Quartz
    /// coordinates), else a field-frame fallback for compact text fields, else nil (the list stays hidden).
    static func anchor(role: String?, rangeBounds: CGRect?, markerBounds: () -> CGRect?, elementFrame: CGRect?,
                       screens: [CGRect], primaryScreenHeight screenH: CGFloat) -> CaretAnchor? {
        if let r = rangeBounds, isPlausibleCaretRect(r, element: elementFrame, screens: screens) {
            return CaretAnchor(rect: cocoaRect(fromQuartz: r, primaryScreenHeight: screenH), isFieldFallback: false)
        }
        if let r = markerBounds(), isPlausibleCaretRect(r, element: elementFrame, screens: screens) {
            return CaretAnchor(rect: cocoaRect(fromQuartz: r, primaryScreenHeight: screenH), isFieldFallback: false)
        }
        guard role == "AXTextArea" || role == "AXTextField", let f = elementFrame else { return nil }
        // 3. Hidden input proxy (Monaco / VS Code-family editors, some web editors): a textarea of about a pixel kept
        //    at the caret. Its own wrapped text layout gives caret rects far away (Chrome: y 1322 for a 1×1 field at
        //    y 454), but the field itself is where the caret is.
        if f.width <= 4, f.height <= 40, f.origin.x != 0 || f.origin.y != 0, onSomeScreen(f, screens: screens) {
            let quartz = CGRect(x: f.minX, y: f.minY, width: 2, height: max(f.height, 18))
            return CaretAnchor(rect: cocoaRect(fromQuartz: quartz, primaryScreenHeight: screenH), isFieldFallback: true)
        }
        // 4. Field fallback when the caret is not exposed (e.g., some Electron/web views): just under a compact field's
        //    bottom-left. Not for AXWebArea (the whole page) or tall fields, where that can be far from the caret.
        guard f.width > 20, f.height > 10, f.height <= maxFallbackFieldHeight,
              onSomeScreen(f, screens: screens)
        else { return nil }
        let h = min(f.height, 20)
        let quartz = CGRect(x: f.minX + 12, y: f.maxY - h, width: 2, height: h)
        return CaretAnchor(rect: cocoaRect(fromQuartz: quartz, primaryScreenHeight: screenH), isFieldFallback: true)
    }

    /// A believable caret rect (Quartz coordinates): finite, caret-sized (not a whole line, field or window), inside
    /// the focused element when its frame is known, and on some display when the displays are known.
    static func isPlausibleCaretRect(_ r: CGRect, element: CGRect? = nil, screens: [CGRect] = []) -> Bool {
        guard !r.isNull, !r.isInfinite, r.height > 0, r.height < 400, r.width >= 0,
              r.width <= max(48, r.height * 2),
              r.origin.x != 0 || r.origin.y != 0
        else { return false }
        if let e = element, e.width > 0, e.height > 0 {
            // A caret at the end of a padded line can sit on the field's edge: allow about one caret height around it.
            let m = max(r.height, 8)
            let allowed = e.insetBy(dx: -m, dy: -m)
            guard r.minX >= allowed.minX, r.maxX <= allowed.maxX, r.minY >= allowed.minY, r.maxY <= allowed.maxY
            else { return false }
        }
        return screens.isEmpty || onSomeScreen(r, screens: screens)
    }

    static func onSomeScreen(_ r: CGRect, screens: [CGRect]) -> Bool {
        let p = CGPoint(x: r.midX, y: r.midY)
        return screens.isEmpty || screens.contains { $0.insetBy(dx: -1, dy: -1).contains(p) }
    }

    private static func axValue(_ ref: CFTypeRef?, _ type: AXValueType) -> AXValue? {
        guard let ref, CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
        let v = ref as! AXValue
        return AXValueGetType(v) == type ? v : nil
    }
}
