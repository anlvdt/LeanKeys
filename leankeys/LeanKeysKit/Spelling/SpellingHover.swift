import CoreGraphics
import Foundation

/// The hover rules of the red underlines (spec D), as a pure state machine: the mouse must rest on a marked word for
/// `dwell` before the correction list shows, and must stay off both the word and the list for `leave` before it hides.
/// Positions are Quartz (top-left origin), like `SpellingMark.rect`. The caller feeds `mouse` on each move and `tick`
/// from a timer; both return what to do now.
public struct SpellingHover {
    public enum Action: Equatable {
        case none
        case show(index: Int)
        case hide
    }

    public static let dwell: CFAbsoluteTime = 0.3
    public static let leave: CFAbsoluteTime = 0.3

    /// The word the list is showing for.
    private var shown: Int?
    /// A word the mouse is resting on, waiting for the dwell, and since when.
    private var pending: (index: Int, since: CFAbsoluteTime)?
    /// Since when the mouse is off both the shown word and the list.
    private var leaveSince: CFAbsoluteTime?

    public init() {}

    /// Whether a timer is worth running: a dwell or a leave countdown is waiting.
    public var isActive: Bool { pending != nil || shown != nil }

    /// Whether the list is (still) showing for word `index`.
    public func isShowing(_ index: Int) -> Bool { shown == index }

    public mutating func reset() {
        shown = nil
        pending = nil
        leaveSince = nil
    }

    public mutating func mouse(at p: CGPoint, now: CFAbsoluteTime, marks: [SpellingMark], overPanel: Bool) -> Action {
        let hit = marks.firstIndex { $0.rect.width > 0 && $0.rect.contains(p) }
        if shown != nil {
            if overPanel || hit == shown {
                leaveSince = nil
                pending = nil
                return .none
            }
            if leaveSince == nil { leaveSince = now }
        }
        if let hit, hit != shown {
            if pending?.index != hit { pending = (hit, now) }
        } else {
            pending = nil
        }
        return .none
    }

    public mutating func tick(now: CFAbsoluteTime) -> Action {
        if let p = pending, now - p.since >= Self.dwell {
            pending = nil
            shown = p.index
            leaveSince = nil
            return .show(index: p.index)
        }
        if shown != nil, let since = leaveSince, now - since >= Self.leave {
            shown = nil
            leaveSince = nil
            return .hide
        }
        return .none
    }
}
