import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Foundation

/// What the scan reads from the focused text field: a window of its text and where it sits.
struct SpellingField {
    let element: AXUIElement
    let pid: pid_t
    let bundleID: String?
    let role: String
    /// Quartz coordinates (origin top-left of the primary screen).
    let frame: CGRect
    /// Part of the field's text (see `SpellingScan.window`), starting at `textOffset` UTF-16 units into the field.
    let text: String
    let textOffset: Int
    /// Caret position in the field, nil when there is a selection or Accessibility does not say.
    let caret: Int?
}

/// Thin Accessibility layer for the red underlines. Thread-safe (no state): each call is a few bounded AX queries.
enum SpellingFieldReader {
    static let axTimeout: Float = 0.05
    static let roles: Set<String> = ["AXTextArea", "AXTextField"]
    static let maxValueLength = 20_000

    /// The focused field of the frontmost app, or nil: Secure Input, an excluded app, a password field, a role that
    /// is not a text field, no text. `excluded` is the app exclusion test (`PredictionController`'s list).
    static func read(excluded: (String?) -> Bool) -> SpellingField? {
        guard !IsSecureEventInputEnabled(),
              let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let bundleID = app.bundleIdentifier
        guard !excluded(bundleID) else { return nil }
        let pid = app.processIdentifier
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, axTimeout)
        guard let element = copyElement(appElement, kAXFocusedUIElementAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(element, axTimeout)
        let role = string(element, kAXRoleAttribute) ?? ""
        let subrole = string(element, kAXSubroleAttribute)
        guard subrole != (kAXSecureTextFieldSubrole as String), role != "AXSecureTextField" else { return nil }
        guard roles.contains(role) || bool(element, "AXEditable") == true else { return nil }
        guard let frame = frame(of: element), frame.width > 0, frame.height > 0 else { return nil }

        let selection = range(element, kAXSelectedTextRangeAttribute)
        let caret = selection.flatMap { $0.length == 0 ? $0.location : nil }
        let count = number(element, "AXNumberOfCharacters")
        let value = count == nil || count! < maxValueLength ? string(element, kAXValueAttribute) : nil
        let length = count ?? value.map { ($0 as NSString).length }
        guard let length, length > 0 else { return nil }
        let visible = range(element, "AXVisibleCharacterRange")
        let window = SpellingScan.window(textLength: length, visible: visible, caret: caret)
        guard window.length > 0 else { return nil }

        // The window by `AXStringForRange`; failing that `AXValue`, but only a short one (a long value is slow to copy).
        let text: String
        if let part = stringForRange(element, window) {
            text = part
        } else if let value, (value as NSString).length < maxValueLength, (value as NSString).length >= NSMaxRange(window) {
            text = (value as NSString).substring(with: window)
        } else {
            return nil
        }
        return SpellingField(element: element, pid: pid, bundleID: bundleID, role: role, frame: frame,
                             text: text, textOffset: window.location, caret: caret)
    }

    /// Whether `field`'s element is still the focused one of its app.
    static func isStillFocused(_ field: SpellingField) -> Bool {
        let appElement = AXUIElementCreateApplication(field.pid)
        AXUIElementSetMessagingTimeout(appElement, axTimeout)
        guard let focused = copyElement(appElement, kAXFocusedUIElementAttribute) else { return false }
        return CFEqual(focused, field.element)
    }

    /// The field's frame now, for the check just before drawing.
    static func currentFrame(of field: SpellingField) -> CGRect? {
        AXUIElementSetMessagingTimeout(field.element, axTimeout)
        return frame(of: field.element)
    }

    /// `AXBoundsForRange` for `range` of the field, Quartz coordinates; nil when the app does not answer.
    static func bounds(for range: NSRange, in field: SpellingField) -> CGRect? {
        var cf = CFRange(location: range.location, length: range.length)
        guard let axRange = AXValueCreate(.cfRange, &cf) else { return nil }
        var ref: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(field.element, kAXBoundsForRangeParameterizedAttribute as CFString,
                                                         axRange, &ref) == .success,
              let ref, CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(ref as! AXValue, .cgRect, &rect) else { return nil }
        return rect
    }

    // MARK: - Attribute helpers

    private static func copyElement(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &ref) == .success,
              let ref, CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
        return (ref as! AXUIElement)
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &ref) == .success else { return nil }
        return ref as? String
    }

    private static func bool(_ element: AXUIElement, _ attribute: String) -> Bool? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &ref) == .success else { return nil }
        return (ref as? NSNumber)?.boolValue
    }

    private static func number(_ element: AXUIElement, _ attribute: String) -> Int? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &ref) == .success else { return nil }
        return (ref as? NSNumber)?.intValue
    }

    private static func range(_ element: AXUIElement, _ attribute: String) -> NSRange? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &ref) == .success,
              let ref, CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
        var r = CFRange()
        guard AXValueGetValue(ref as! AXValue, .cfRange, &r), r.location >= 0, r.length >= 0 else { return nil }
        return NSRange(location: r.location, length: r.length)
    }

    private static func stringForRange(_ element: AXUIElement, _ range: NSRange) -> String? {
        var cf = CFRange(location: range.location, length: range.length)
        guard let axRange = AXValueCreate(.cfRange, &cf) else { return nil }
        var ref: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString,
                                                         axRange, &ref) == .success else { return nil }
        return ref as? String
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?, sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef,
              CFGetTypeID(posRef) == AXValueGetTypeID(), CFGetTypeID(sizeRef) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(posRef as! AXValue, .cgPoint, &point),
              AXValueGetValue(sizeRef as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }
}
