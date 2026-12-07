import AppKit
import Foundation

/// Pure snapshot driving the unified native status bar NSMenu.
public struct LeanMenuState: Equatable {
    public struct FrontApp: Equatable {
        public let name: String
        public let disabled: Bool

        public init(name: String, disabled: Bool) {
            self.name = name
            self.disabled = disabled
        }
    }

    public var vietnamese: Bool
    /// `0` = Telex, `1` = VNI (matching `InputMode.rawValue`).
    public var method: Int
    public var toggleShortcut: String?
    public var blocked: Bool
    public var blockingApp: String?
    public var frontApp: FrontApp?
    public var updatePhase: PopoverUpdateRow.Phase
    public var newVersion: String?
    public var canUndoTextTool: Bool
    public var hasTextToolkit: Bool

    public init(
        vietnamese: Bool,
        method: Int,
        toggleShortcut: String? = nil,
        blocked: Bool = false,
        blockingApp: String? = nil,
        frontApp: FrontApp? = nil,
        updatePhase: PopoverUpdateRow.Phase = .idle,
        newVersion: String? = nil,
        canUndoTextTool: Bool = false,
        hasTextToolkit: Bool = true
    ) {
        self.vietnamese = vietnamese
        self.method = method
        self.toggleShortcut = toggleShortcut
        self.blocked = blocked
        self.blockingApp = blockingApp
        self.frontApp = frontApp
        self.updatePhase = updatePhase
        self.newVersion = newVersion
        self.canUndoTextTool = canUndoTextTool
        self.hasTextToolkit = hasTextToolkit
    }

    /// Formats the update version only when an update is downloaded and ready.
    public static func displayedNewVersion(_ raw: String, ready: Bool) -> String? {
        guard ready, !raw.isEmpty, raw != "?" else { return nil }
        return raw
    }
}

/// Closures invoked by `LeanNativeMenuController`.
public struct LeanMenuActions {
    public var state: () -> LeanMenuState
    public var setVietnamese: (Bool) -> Void
    public var setMethod: (Int) -> Void
    public var toggleFrontApp: () -> Void
    public var runTextTool: ((TextToolCommand) -> Void)?
    public var tapUpdate: () -> Void
    public var openSettings: () -> Void
    public var quit: () -> Void

    public init(
        state: @escaping () -> LeanMenuState,
        setVietnamese: @escaping (Bool) -> Void,
        setMethod: @escaping (Int) -> Void,
        toggleFrontApp: @escaping () -> Void = {},
        runTextTool: ((TextToolCommand) -> Void)? = nil,
        tapUpdate: @escaping () -> Void = {},
        openSettings: @escaping () -> Void,
        quit: @escaping () -> Void
    ) {
        self.state = state
        self.setVietnamese = setVietnamese
        self.setMethod = setMethod
        self.toggleFrontApp = toggleFrontApp
        self.runTextTool = runTextTool
        self.tapUpdate = tapUpdate
        self.openSettings = openSettings
        self.quit = quit
    }
}

/// Click routing for the menu bar status item (Option A):
/// - Left-click or right-click opens the single unified native `NSMenu`.
/// - Option-click (or middle-click) toggles Vietnamese ⇄ English immediately.
public enum LeanStatusClickAction: Equatable {
    case openMenu
    case toggleLanguage

    public static func route(type: NSEvent.EventType, modifiers: NSEvent.ModifierFlags) -> LeanStatusClickAction {
        if type == .otherMouseUp {
            return .toggleLanguage
        }
        if type == .leftMouseUp && modifiers.contains(.option) {
            return .toggleLanguage
        }
        return .openMenu
    }
}

/// Builds and handles a single lightweight native `NSMenu` for the macOS menu bar.
public final class LeanNativeMenuController: NSObject, NSMenuDelegate {
    public let menu = NSMenu()
    private let actions: LeanMenuActions
    private var textToolActions: [Int: TextToolCommand] = [:]
    private var nextTag = 100

    public init(actions: LeanMenuActions) {
        self.actions = actions
        super.init()
        menu.autoenablesItems = false
        menu.delegate = self
    }

    public func menuWillOpen(_ menu: NSMenu) {
        rebuild()
    }

    /// Rebuilds menu items synchronously from live state so unit tests and NSMenu tracking both see current items.
    public func rebuild() {
        let state = actions.state()
        menu.removeAllItems()
        textToolActions.removeAll()
        nextTag = 100

        if state.blocked {
            let text = state.blockingApp.map { "⚠︎ \($0) đang chặn gõ tiếng Việt" }
                ?? "⚠︎ Một ứng dụng đang chặn gõ tiếng Việt"
            let warningItem = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            warningItem.isEnabled = false
            menu.addItem(warningItem)
            menu.addItem(.separator())
        }

        let viTitle: String
        if let shortcut = state.toggleShortcut, !shortcut.isEmpty {
            viTitle = "Tiếng Việt (\(shortcut))"
        } else {
            viTitle = "Tiếng Việt"
        }
        let viItem = NSMenuItem(title: viTitle, action: #selector(selectVietnamese), keyEquivalent: "")
        viItem.target = self
        viItem.state = state.vietnamese ? .on : .off
        menu.addItem(viItem)

        let enItem = NSMenuItem(title: "English", action: #selector(selectEnglish), keyEquivalent: "")
        enItem.target = self
        enItem.state = state.vietnamese ? .off : .on
        menu.addItem(enItem)

        menu.addItem(.separator())

        let telexItem = NSMenuItem(title: "Telex", action: #selector(selectTelex), keyEquivalent: "")
        telexItem.target = self
        telexItem.state = state.method == 0 ? .on : .off
        menu.addItem(telexItem)

        let vniItem = NSMenuItem(title: "VNI", action: #selector(selectVNI), keyEquivalent: "")
        vniItem.target = self
        vniItem.state = state.method == 1 ? .on : .off
        menu.addItem(vniItem)

        menu.addItem(.separator())

        if let frontApp = state.frontApp {
            let frontItem = NSMenuItem(
                title: "Tắt trong \(frontApp.name)",
                action: #selector(toggleFrontApp),
                keyEquivalent: ""
            )
            frontItem.target = self
            frontItem.state = frontApp.disabled ? .on : .off
            menu.addItem(frontItem)
        }

        if state.hasTextToolkit, actions.runTextTool != nil {
            let toolsItem = NSMenuItem(title: "Công cụ chữ", action: nil, keyEquivalent: "")
            toolsItem.submenu = buildTextToolSubmenu(canUndo: state.canUndoTextTool)
            menu.addItem(toolsItem)
        }

        if state.updatePhase != .idle,
           let updateTitle = PopoverUpdateRow.line(state.updatePhase, newVersion: state.newVersion)
        {
            let updateItem = NSMenuItem(title: updateTitle, action: #selector(tapUpdate), keyEquivalent: "")
            updateItem.target = self
            updateItem.isEnabled = PopoverUpdateRow.tapAction(state.updatePhase) != nil
            menu.addItem(updateItem)
        }

        if state.frontApp != nil || (state.hasTextToolkit && actions.runTextTool != nil) || state.updatePhase != .idle {
            menu.addItem(.separator())
        }

        let settingsItem = NSMenuItem(title: "Cài đặt…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(title: "Thoát LeanKeys", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func buildTextToolSubmenu(canUndo: Bool) -> NSMenu {
        let submenu = NSMenu(title: "Công cụ chữ")
        submenu.autoenablesItems = false

        submenu.addItem(makeTextToolItem(title: "Mở bảng chuyển mã (văn bản và tệp)…", command: .openConverter))
        submenu.addItem(.separator())

        let autoUnicode = VietnameseTextToolkit.Action.toUnicode(from: nil)
        submenu.addItem(makeTextToolItem(title: autoUnicode.title, command: .run(autoUnicode)))
        for action in VietnameseTextToolkit.Action.normalizeTools {
            submenu.addItem(makeTextToolItem(title: action.title, command: .run(action)))
        }
        submenu.addItem(.separator())

        for action in VietnameseTextToolkit.Action.caseTools {
            submenu.addItem(makeTextToolItem(title: action.title, command: .run(action)))
        }
        submenu.addItem(.separator())

        let toUnicodeMenu = NSMenu(title: "Sang Unicode từ")
        for charset in VietnameseCharset.decodeCommon {
            toUnicodeMenu.addItem(makeTextToolItem(title: charset.decodeTitle, command: .run(.toUnicode(from: charset))))
        }
        toUnicodeMenu.addItem(.separator())
        let toOtherMenu = NSMenu(title: "Bảng mã khác")
        for charset in VietnameseCharset.rare {
            toOtherMenu.addItem(makeTextToolItem(title: charset.title, command: .run(.toUnicode(from: charset))))
        }
        let toOtherItem = NSMenuItem(title: "Bảng mã khác", action: nil, keyEquivalent: "")
        toOtherItem.submenu = toOtherMenu
        toUnicodeMenu.addItem(toOtherItem)
        let toUnicodeItem = NSMenuItem(title: "Sang Unicode từ", action: nil, keyEquivalent: "")
        toUnicodeItem.submenu = toUnicodeMenu
        submenu.addItem(toUnicodeItem)

        let fromUnicodeMenu = NSMenu(title: "Từ Unicode sang")
        for charset in VietnameseCharset.encodeCommon {
            fromUnicodeMenu.addItem(makeTextToolItem(title: charset.title, command: .run(.fromUnicode(to: charset))))
        }
        fromUnicodeMenu.addItem(.separator())
        let fromOtherMenu = NSMenu(title: "Bảng mã khác")
        for charset in VietnameseCharset.rare {
            fromOtherMenu.addItem(makeTextToolItem(title: charset.title, command: .run(.fromUnicode(to: charset))))
        }
        let fromOtherItem = NSMenuItem(title: "Bảng mã khác", action: nil, keyEquivalent: "")
        fromOtherItem.submenu = fromOtherMenu
        fromUnicodeMenu.addItem(fromOtherItem)
        let fromUnicodeItem = NSMenuItem(title: "Từ Unicode sang", action: nil, keyEquivalent: "")
        fromUnicodeItem.submenu = fromUnicodeMenu
        submenu.addItem(fromUnicodeItem)

        submenu.addItem(.separator())
        let undoItem = makeTextToolItem(title: "Hoàn tác lần đổi vừa rồi", command: .undo)
        undoItem.isEnabled = canUndo
        submenu.addItem(undoItem)

        return submenu
    }

    private func makeTextToolItem(title: String, command: TextToolCommand) -> NSMenuItem {
        let tag = nextTag
        nextTag += 1
        textToolActions[tag] = command
        let item = NSMenuItem(title: title, action: #selector(runTextToolItem(_:)), keyEquivalent: "")
        item.tag = tag
        item.target = self
        return item
    }

    @objc private func selectVietnamese() {
        actions.setVietnamese(true)
    }

    @objc private func selectEnglish() {
        actions.setVietnamese(false)
    }

    @objc private func selectTelex() {
        actions.setMethod(0)
    }

    @objc private func selectVNI() {
        actions.setMethod(1)
    }

    @objc private func toggleFrontApp() {
        actions.toggleFrontApp()
    }

    @objc private func runTextToolItem(_ sender: NSMenuItem) {
        guard let command = textToolActions[sender.tag] else { return }
        actions.runTextTool?(command)
    }

    @objc private func tapUpdate() {
        actions.tapUpdate()
    }

    @objc private func openSettings() {
        actions.openSettings()
    }

    @objc private func quit() {
        actions.quit()
    }
}
