import AppKit

/// What the "Công cụ chữ" menu asks for.
public enum TextToolCommand: Hashable {
    case run(VietnameseTextToolkit.Action)
    case undo
    /// Opens the "Chuyển mã" window (text and whole files).
    case openConverter
}

/// Runs a text tool from the menu and says what happened in a small panel near the top of the screen, since
/// the popover closes as soon as the menu item is picked.
public enum TextToolRunner {
    private static let workQueue = DispatchQueue(label: "LeanKeys.textTool.clipboard", qos: .userInitiated)
    private static let backgroundPlainByteThreshold = 64 * 1024
    private static let backgroundAutoDetectThreshold = 16 * 1024

    public static func perform(_ command: TextToolCommand) {
        switch command {
        case .openConverter:
            ConverterWindowController.shared.show()
        case .undo:
            present(VietnameseTextToolkit.undoLastClipboardChange())
        case let .run(action):
            let pasteboard = NSPasteboard.general
            guard let plain = pasteboard.string(forType: .string), !plain.isEmpty else {
                present(.emptyClipboard)
                return
            }
            let rtfData = pasteboard.data(forType: .rtf)
            let isAutoDetect = action == .toUnicode(from: nil)
            let shouldRunInBackground = rtfData == nil && (
                plain.utf8.count > backgroundPlainByteThreshold
                || (isAutoDetect && plain.utf8.count > backgroundAutoDetectThreshold)
            )
            if !shouldRunInBackground {
                present(VietnameseTextToolkit.applyToClipboard(action, pasteboard: pasteboard))
                return
            }
            let expectedChangeCount = pasteboard.changeCount
            workQueue.async {
                let prepared = ClipboardTextTool.shared.prepare(action, plain: plain, rich: nil)
                DispatchQueue.main.async {
                    if pasteboard.changeCount != expectedChangeCount {
                        TextToolHUD.show("Bộ nhớ tạm đã thay đổi, giữ nguyên nội dung mới.", success: false)
                        return
                    }
                    let outcome = ClipboardTextTool.shared.commit(prepared, pasteboard: pasteboard, expectedChangeCount: expectedChangeCount)
                    present(outcome)
                }
            }
        }
    }

    private static func present(_ outcome: VietnameseTextToolkit.Outcome) {
        TextToolHUD.show(outcome.message, success: outcome.succeeded)
        if !outcome.succeeded { NSSound.beep() }
    }
}

/// A borderless, non-activating message panel that fades out by itself. It never takes focus, so the app the
/// user is pasting into stays in front.
enum TextToolHUD {
    private static var panel: NSPanel?
    private static var hideWork: DispatchWorkItem?
    private static var generation: UInt64 = 0

    static func show(_ message: String, success: Bool) {
        let work = {
            generation &+= 1
            let currentGen = generation
            let panel = Self.panel ?? makePanel()
            Self.panel = panel
            guard let label = panel.contentView?.viewWithTag(1) as? NSTextField,
                  let icon = panel.contentView?.viewWithTag(2) as? NSImageView else { return }
            label.stringValue = message
            icon.image = NSImage(systemSymbolName: success ? "checkmark.circle.fill" : "exclamationmark.circle.fill",
                                 accessibilityDescription: nil)
            icon.contentTintColor = success ? .systemGreen : .systemOrange
            label.preferredMaxLayoutWidth = 480
            let size = panel.contentView?.fittingSize ?? NSSize(width: 300, height: 44)
            let screen = NSScreen.main?.visibleFrame ?? .zero
            panel.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.maxY - size.height - 12,
                                  width: size.width, height: size.height), display: true)
            panel.alphaValue = 1
            panel.orderFrontRegardless()
            NSAccessibility.post(element: panel, notification: .announcementRequested,
                                 userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
            hideWork?.cancel()
            let hide = DispatchWorkItem {
                guard Self.generation == currentGen else { return }
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.3
                    panel.animator().alphaValue = 0
                }, completionHandler: {
                    if Self.generation == currentGen { panel.orderOut(nil) }
                })
            }
            hideWork = hide
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: hide)
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 44),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false

        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        background.layer?.masksToBounds = true

        let icon = NSImageView()
        icon.tag = 2
        icon.symbolConfiguration = .init(pointSize: 16, weight: .semibold)
        let label = NSTextField(wrappingLabelWithString: "")
        label.tag = 1
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .labelColor

        let stack = NSStackView(views: [icon, label])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 11, left: 14, bottom: 11, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            stack.topAnchor.constraint(equalTo: background.topAnchor),
            stack.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            label.widthAnchor.constraint(lessThanOrEqualToConstant: 480),
        ])
        panel.contentView = background
        return panel
    }
}
