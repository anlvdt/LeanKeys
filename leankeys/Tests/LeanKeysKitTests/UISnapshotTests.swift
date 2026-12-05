import AppKit
import Combine
import SwiftUI
import XCTest
@testable import LeanKeysKit

/// Writes review images to docs/ui/ when LEANKEYS_SNAPSHOTS=1. Otherwise it is skipped, so swift test writes nothing.
/// Rendering goes through NSHostingView and cacheDisplay: ImageRenderer draws AppKit-backed Toggle and Picker as placeholders.
final class UISnapshotTests: XCTestCase {
    private struct RenderError: Error {
        let message: String
    }

    @MainActor
    func testRenderReviewImages() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["LEANKEYS_SNAPSHOTS"] == "1",
            "Set LEANKEYS_SNAPSHOTS=1 to write review images to docs/ui/"
        )

        let outDir = Self.outDir()
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let appearances: [(label: String, appearance: NSAppearance.Name)] = [
            ("light", .aqua),
            ("dark", .darkAqua),
        ]
        for (label, name) in appearances {
            let appearance = try XCTUnwrap(NSAppearance(named: name))

            let typingPreview = VStack(alignment: .leading, spacing: LeanMetrics.sectionSpacing) {
                LeanSection("Gõ tiếng Việt") {
                    LeanRow {
                        Text("Kiểu gõ").font(.system(size: 13))
                        Spacer()
                        Picker("Kiểu gõ", selection: .constant(0)) {
                            Text("Telex").tag(0)
                            Text("VNI").tag(1)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                    LeanDivider()
                    LeanToggleRow("Gõ W thành Ư", isOn: .constant(true))
                }
                LeanSection("Phím tắt") {
                    LeanRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Chuyển Việt / Anh").font(.system(size: 13))
                            Text("Bấm để đổi phím tắt")
                                .font(.system(size: 11))
                                .foregroundColor(Color(NSColor.secondaryLabelColor))
                        }
                        Spacer()
                        HStack(spacing: 4) {
                            LeanKeyCap(text: "⌃")
                            LeanKeyCap(text: "Space")
                        }
                    }
                }
                LeanSection("Hệ thống") {
                    LeanToggleRow("Nhớ Việt / Anh theo từng ứng dụng", isOn: .constant(true))
                    LeanDivider()
                    LeanToggleRow("Mở LeanKeys khi đăng nhập", isOn: .constant(true))
                }
            }
            .padding(.horizontal, LeanMetrics.pageHorizontalPadding)
            .padding(.vertical, LeanMetrics.pageVerticalPadding)

            let badgePreview = HStack(spacing: 4) {
                Text("v1.17")
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 10.5))
                    .foregroundColor(.green)
                Text("Mới nhất")
            }
            .font(.system(size: 11))
            .foregroundColor(Color(NSColor.secondaryLabelColor))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.primary.opacity(0.03)))

            let settings = SettingsRootView(
                logo: Self.logo(),
                name: "LeanKeys",
                version: "1.17",
                badge: AnyView(badgePreview),
                typing: AnyView(typingPreview),
                snippets: AnyView(Text("Gõ tắt")),
                apps: AnyView(Text("Ứng dụng")),
                advanced: AnyView(Text("Nâng cao")),
                about: AnyView(Text("Giới thiệu")),
                requests: Empty<SettingsSecondaryAction, Never>().eraseToAnyPublisher()
            )
            try Self.render(
                settings, width: LeanMetrics.windowWidth, height: LeanMetrics.windowHeight, appearance: appearance,
                to: outDir.appendingPathComponent("settings-root-\(label).png")
            )
        }

        if let previewPath = ProcessInfo.processInfo.environment["LEANKEYS_MENUBAR_PREVIEW"] {
            try Self.renderMenuBarPreview(to: URL(fileURLWithPath: previewPath))
        }
    }

    /// 4C + 4D: the "Tự sửa và tự học" card with fake rules, a capitalisation rule and fake learned names (memory
    /// only, never the real stores).
    @MainActor
    func testRenderUndoLearningImages() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["LEANKEYS_SNAPSHOTS"] == "1",
            "Set LEANKEYS_SNAPSHOTS=1 to write review images to docs/ui/"
        )
        let outDir = Self.outDir()
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let model = UndoLearning.preview(
            records: [("its", "about"), ("cos", ""), ("cos", ""), ("cap:hà nội", "ở"), ("user", "new")],
            names: [("Hùng", "anh"), ("Hùng", "anh"), ("Thảo", nil), ("Thảo", nil), ("Thảo", nil)]
        )
        XCTAssertEqual(model.rules.count, 4)
        XCTAssertEqual(model.names.map(\.form), ["Thảo", "Hùng"])
        XCTAssertTrue(model.rules.contains { $0.text == "cap:hà nội" })
        for (label, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let appearance = try XCTUnwrap(NSAppearance(named: name))
            let card = UndoLearningSection(model: model)
                .padding(20)
                .background(Color(NSColor.windowBackgroundColor))
            let url = outDir.appendingPathComponent("settings-undo-learning-\(label).png")
            try? FileManager.default.removeItem(at: url)
            try Self.render(card, width: 520, height: nil, appearance: appearance, to: url)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "\(url.lastPathComponent) was not written")
        }
    }

    /// docs/ui/: this file is leankeys/Tests/LeanKeysKitTests/UISnapshotTests.swift, so four levels up is the repo root.
    private static func outDir() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("docs/ui", isDirectory: true)
    }

    /// A real app icon when available in the repo, with a crisp fallback for isolated test runs.
    private static func logo() -> NSImage {
        let iconURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Branding/AppIcon.icns")
        if let image = NSImage(contentsOf: iconURL) {
            return image
        }
        return NSImage(size: NSSize(width: 48, height: 48), flipped: false) { rect in
            NSColor.systemBlue.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10).fill()
            return true
        }
    }

    @MainActor
    private static func renderMenuBarPreview(to url: URL) throws {
        let strip = VStack(spacing: 12) {
            ForEach(["Light", "Dark"], id: \.self) { mode in
                let isDark = mode == "Dark"
                HStack(spacing: 18) {
                    Text(mode)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(isDark ? .white : .black)
                        .frame(width: 42, alignment: .leading)
                    ForEach(["V-1", "E-0", "Lock"], id: \.self) { kind in
                        let img: NSImage = switch kind {
                        case "V-1": MenuBarStatusIcon.image(text: "V", active: true)
                        case "E-0": MenuBarStatusIcon.image(text: "E", active: false)
                        default: MenuBarStatusIcon.secureInputImage()
                        }
                        Image(nsImage: Self.tinted(img, color: isDark ? .white : .black))
                            .interpolation(.none)
                            .scaleEffect(3)
                            .frame(width: 66, height: 48)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isDark ? Color(red: 0.13, green: 0.14, blue: 0.16) : Color(red: 0.93, green: 0.94, blue: 0.96))
                )
            }
        }
        .padding(14)
        .background(Color(NSColor.windowBackgroundColor))

        try Self.render(
            strip,
            width: 310,
            height: 164,
            appearance: NSAppearance(named: .aqua)!,
            to: url
        )
    }

    private static func tinted(_ template: NSImage, color: NSColor) -> NSImage {
        let copy = NSImage(size: template.size, flipped: false) { rect in
            template.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        copy.isTemplate = false
        return copy
    }

    /// Lays the view out in an offscreen window, then draws it at 2x into a PNG. A nil height fits the content.
    @MainActor
    private static func render<V: View>(
        _ view: V, width: CGFloat, height: CGFloat?, appearance: NSAppearance, to url: URL
    ) throws {
        let host = NSHostingView(rootView: view)
        host.appearance = appearance
        host.frame = NSRect(x: 0, y: 0, width: width, height: height ?? 1000)

        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        defer { window.orderOut(nil) }
        window.appearance = appearance
        window.contentView = host
        if height == nil {
            host.frame.size.height = ceil(host.fittingSize.height)
            window.setContentSize(host.frame.size)
        }
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()

        let size = host.bounds.size
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width * scale),
            pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw RenderError(message: "could not allocate bitmap for \(url.lastPathComponent)")
        }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)

        guard let data = rep.representation(using: .png, properties: [:]), !data.isEmpty else {
            throw RenderError(message: "could not encode \(url.lastPathComponent)")
        }
        try data.write(to: url, options: .atomic)
        try verifyPNG(at: url, pointWidth: width, pointHeight: size.height)
    }

    /// Reads the written PNG back and checks its size at 2x, and that it is not a single flat color.
    private static func verifyPNG(at url: URL, pointWidth: CGFloat, pointHeight: CGFloat) throws {
        let data = try Data(contentsOf: url)
        XCTAssertFalse(data.isEmpty, "\(url.lastPathComponent) is empty")
        let read = try XCTUnwrap(NSBitmapImageRep(data: data), "\(url.lastPathComponent) is not a readable PNG")
        XCTAssertEqual(read.pixelsWide, Int(pointWidth * 2), "\(url.lastPathComponent) width is not 2x")
        XCTAssertEqual(read.pixelsHigh, Int(pointHeight * 2), "\(url.lastPathComponent) height is not 2x")
        XCTAssertGreaterThan(read.pixelsHigh, 0, "\(url.lastPathComponent) has no height")

        // Sample a 24x24 grid; a blank or single-color render has no luminance spread.
        var low = 1.0
        var high = 0.0
        for row in 1...24 {
            for col in 1...24 {
                let x = read.pixelsWide * col / 25
                let y = read.pixelsHigh * row / 25
                guard let color = read.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let luminance = 0.2126 * Double(color.redComponent)
                    + 0.7152 * Double(color.greenComponent)
                    + 0.0722 * Double(color.blueComponent)
                low = min(low, luminance)
                high = max(high, luminance)
            }
        }
        XCTAssertGreaterThan(high - low, 0.1, "\(url.lastPathComponent) looks like a single flat color")
    }
}
