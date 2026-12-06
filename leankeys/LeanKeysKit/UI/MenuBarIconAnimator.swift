import AppKit

/// Zero-lag menu bar icon updates: frequent actions (V <-> E, repeated 100+ times/day) never animate.
public enum MenuBarIconAnimator {
    static let key = "leankeys.icon"

    /// Always nil so V <-> E switches instantaneously with zero transition lag.
    public static func transition(reduceMotion _: Bool) -> CATransition? {
        nil
    }

    /// Clears any lingering animation on `button` before setting `button.image`.
    public static func prepare(
        _ button: NSStatusBarButton,
        reduceMotion _: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    ) {
        button.layer?.removeAnimation(forKey: key)
    }
}
