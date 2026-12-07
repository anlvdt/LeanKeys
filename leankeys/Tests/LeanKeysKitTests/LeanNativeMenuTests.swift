import AppKit
import XCTest
@testable import LeanKeysKit

final class LeanNativeMenuTests: XCTestCase {
    func testClickRouting() {
        XCTAssertEqual(LeanStatusClickAction.route(type: .leftMouseUp, modifiers: []), .openMenu)
        XCTAssertEqual(LeanStatusClickAction.route(type: .rightMouseUp, modifiers: []), .openMenu)
        XCTAssertEqual(LeanStatusClickAction.route(type: .leftMouseUp, modifiers: [.option]), .toggleLanguage)
        XCTAssertEqual(LeanStatusClickAction.route(type: .otherMouseUp, modifiers: []), .toggleLanguage)
    }

    func testDisplayedNewVersion() {
        XCTAssertNil(LeanMenuState.displayedNewVersion("1.2", ready: false))
        XCTAssertNil(LeanMenuState.displayedNewVersion("?", ready: true))
        XCTAssertNil(LeanMenuState.displayedNewVersion("", ready: true))
        XCTAssertEqual(LeanMenuState.displayedNewVersion("1.2", ready: true), "1.2")
    }

    func testRebuildReflectsCheckmarksBlockedWarningFrontAppAndUpdateRow() {
        var state = LeanMenuState(
            vietnamese: true,
            method: 0,
            toggleShortcut: "⌃⇧Space",
            blocked: true,
            blockingApp: "1Password",
            frontApp: .init(name: "Cursor", disabled: true),
            updatePhase: .idle,
            canUndoTextTool: false,
            hasTextToolkit: true
        )
        var pickedLanguage: Bool?
        var pickedMethod: Int?
        var toggledFrontApp = false
        var textCommand: TextToolCommand?
        var tappedUpdate = false
        var openedSettings = false
        var didQuit = false

        let controller = LeanNativeMenuController(actions: LeanMenuActions(
            state: { state },
            setVietnamese: { pickedLanguage = $0 },
            setMethod: { pickedMethod = $0 },
            toggleFrontApp: { toggledFrontApp = true },
            runTextTool: { textCommand = $0 },
            tapUpdate: { tappedUpdate = true },
            openSettings: { openedSettings = true },
            quit: { didQuit = true }
        ))

        controller.rebuild()
        let items = controller.menu.items
        XCTAssertEqual(items.first?.title, "⚠︎ 1Password đang chặn gõ tiếng Việt")
        XCTAssertFalse(items.first?.isEnabled ?? true)

        let viItem = items.first { $0.title == "Tiếng Việt (⌃⇧Space)" }
        let enItem = items.first { $0.title == "English" }
        XCTAssertEqual(viItem?.state, .on)
        XCTAssertEqual(enItem?.state, .off)

        let telexItem = items.first { $0.title == "Telex" }
        let vniItem = items.first { $0.title == "VNI" }
        XCTAssertEqual(telexItem?.state, .on)
        XCTAssertEqual(vniItem?.state, .off)

        let frontItem = items.first { $0.title == "Tắt trong Cursor" }
        XCTAssertEqual(frontItem?.state, .on)

        let toolsItem = items.first { $0.title == "Công cụ chữ" }
        let subItems = toolsItem?.submenu?.items ?? []
        XCTAssertTrue(subItems.contains { $0.title == "Chuẩn hóa dấu kiểu mới (hoà, thuý)" })
        XCTAssertTrue(subItems.contains { $0.title == "Chuẩn hóa dấu kiểu cũ (hòa, thúy)" })
        XCTAssertTrue(subItems.contains { $0.title == "Dọn khoảng trắng & nối dòng" })
        let toUnicodeSub = subItems.first { $0.title == "Sang Unicode từ" }?.submenu?.items ?? []
        XCTAssertTrue(toUnicodeSub.contains { $0.title == "Bảng mã khác" && $0.submenu != nil })
        let undoItem = subItems.last
        XCTAssertEqual(undoItem?.title, "Hoàn tác lần đổi vừa rồi")
        XCTAssertFalse(undoItem?.isEnabled ?? true)

        XCTAssertFalse(items.contains { $0.title.contains("Cập nhật") || $0.title.contains("Đang kiểm tra") })

        // Invoke actions via NSMenu API to verify wiring.
        if let enItem, let action = enItem.action {
            _ = enItem.target?.perform(action, with: enItem)
        }
        if let vniItem, let action = vniItem.action {
            _ = vniItem.target?.perform(action, with: vniItem)
        }
        if let frontItem, let action = frontItem.action {
            _ = frontItem.target?.perform(action, with: frontItem)
        }
        if let settingsItem = items.first(where: { $0.title == "Cài đặt…" }), let action = settingsItem.action {
            _ = settingsItem.target?.perform(action, with: settingsItem)
        }
        if let quitItem = items.first(where: { $0.title == "Thoát LeanKeys" }), let action = quitItem.action {
            _ = quitItem.target?.perform(action, with: quitItem)
        }
        XCTAssertEqual(pickedLanguage, false)
        XCTAssertEqual(pickedMethod, 1)
        XCTAssertTrue(toggledFrontApp)
        XCTAssertTrue(openedSettings)
        XCTAssertTrue(didQuit)

        // Update state with non-idle update phase and undo enabled.
        state.vietnamese = false
        state.method = 1
        state.blocked = false
        state.canUndoTextTool = true
        state.updatePhase = .ready
        state.newVersion = "1.18"
        controller.rebuild()

        let updatedItems = controller.menu.items
        XCTAssertFalse(updatedItems.contains { $0.title.contains("⚠︎") })
        XCTAssertEqual(updatedItems.first(where: { $0.title == "English" })?.state, .on)
        XCTAssertEqual(updatedItems.first(where: { $0.title == "VNI" })?.state, .on)

        let readyItem = updatedItems.first { $0.title == PopoverUpdateRow.line(.ready, newVersion: "1.18") }
        XCTAssertNotNil(readyItem)
        XCTAssertTrue(readyItem?.isEnabled ?? false)
        if let readyItem, let action = readyItem.action {
            _ = readyItem.target?.perform(action, with: readyItem)
        }
        XCTAssertTrue(tappedUpdate)

        let enabledUndo = updatedItems.first(where: { $0.title == "Công cụ chữ" })?.submenu?.items.last
        XCTAssertTrue(enabledUndo?.isEnabled ?? false)
        if let enabledUndo, let action = enabledUndo.action {
            _ = enabledUndo.target?.perform(action, with: enabledUndo)
        }
        XCTAssertEqual(textCommand, .undo)

        // Checking update phase renders a disabled status line.
        state.updatePhase = .checking
        controller.rebuild()
        let checkingItem = controller.menu.items.first { $0.title == PopoverUpdateRow.line(.checking, newVersion: nil) }
        XCTAssertNotNil(checkingItem)
        XCTAssertFalse(checkingItem?.isEnabled ?? true)
    }
}
