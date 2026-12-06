import AppKit
import SwiftUI

/// Review images of the real Settings window, for design work. Launch the built binary with
/// `LEANKEYS_SNAPSHOT_DIR=<folder>`: the app renders each page offscreen in light and dark, writes PNGs there and quits,
/// before it starts the keyboard hook or shows any window. Without the variable this does nothing.
public enum SettingsSnapshot {
    public static let environmentKey = "LEANKEYS_SNAPSHOT_DIR"

    /// The folder to write into, or nil when no snapshot was asked for.
    public static var requestedDirectory: URL? {
        guard let path = ProcessInfo.processInfo.environment[environmentKey], !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// One image to take: a name for the file and the view that draws it at `size`.
    public struct Shot {
        public let name: String
        public let size: NSSize
        public let make: () -> NSView

        public init(name: String, size: NSSize, make: @escaping () -> NSView) {
            self.name = name
            self.size = size
            self.make = make
        }

        public init<V: View>(name: String, size: NSSize, view: @escaping () -> V) {
            self.init(name: name, size: size) { NSHostingView(rootView: view()) }
        }
    }

    /// Renders every shot in light and dark into `directory` as `<name>-light.png` / `<name>-dark.png` at 2x.
    @MainActor
    public static func render(_ shots: [Shot], into directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for shot in shots {
            for (label, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                guard let appearance = NSAppearance(named: name) else { continue }
                let url = directory.appendingPathComponent("\(shot.name)-\(label).png")
                try draw(shot.make(), size: shot.size, appearance: appearance, to: url)
            }
        }
    }

    /// Draws the real Preferences window, title bar and toolbar tabs included, once per tab, without showing it.
    /// Also writes `settings-window-sizes.txt` with each tab's content size, to check the per-tab height.
    @MainActor
    public static func renderWindow(_ window: NSWindow, tabs: SettingsTabController, into directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var sizes: [String] = []
        for (index, page) in SettingsPage.allCases.enumerated() {
            tabs.select(page)
            for (label, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                window.appearance = NSAppearance(named: name)
                for _ in 0 ..< 4 {
                    window.contentView?.layoutSubtreeIfNeeded()
                    RunLoop.main.run(until: Date().addingTimeInterval(0.15))
                }
                guard let frameView = window.contentView?.superview,
                      let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { continue }
                frameView.cacheDisplay(in: frameView.bounds, to: rep)
                if let data = rep.representation(using: .png, properties: [:]) {
                    try data.write(to: directory.appendingPathComponent("settings-window-\(index)-\(label).png"))
                }
            }
            let content = window.contentRect(forFrameRect: window.frame).size
            sizes.append("\(page.title): \(Int(content.width))x\(Int(content.height)) title=\(window.title)")
        }
        try sizes.joined(separator: "\n").write(to: directory.appendingPathComponent("settings-window-sizes.txt"),
                                               atomically: true, encoding: .utf8)
    }

    @MainActor
    private static func draw(_ view: NSView, size: NSSize, appearance: NSAppearance, to url: URL) throws {
        let window = KeyLookingWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                                      backing: .buffered, defer: false)
        defer { window.orderOut(nil) }
        window.appearance = appearance
        view.appearance = appearance
        view.frame = NSRect(origin: .zero, size: size)
        window.contentView = view
        // Let SwiftUI finish its first passes (onAppear, tables, scroll views) before drawing.
        for _ in 0 ..< 4 {
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        }
        view.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url, options: .atomic)
    }
}

/// Draws its controls as in a focused window (accent-coloured switches), without ever being shown.
private final class KeyLookingWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}
