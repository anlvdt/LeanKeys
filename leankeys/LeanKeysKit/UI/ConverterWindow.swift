import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// "Chuyển mã": UniKey's converter as a window. Converts pasted text live, the clipboard, or whole files
/// (Word, Excel, PowerPoint, RTF, DOC, PDF, text), between Unicode and every legacy Vietnamese encoding.
public final class ConverterWindowController: NSObject, NSWindowDelegate {
    public static let shared = ConverterWindowController()
    private var window: NSWindow?
    let model = ConverterModel()

    public func show(files: [URL] = []) {
        if window == nil {
            let controller = NSHostingController(rootView: ConverterView(model: model))
            let window = NSWindow(contentViewController: controller)
            window.title = "Chuyển mã tiếng Việt"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 760, height: 520))
            window.contentMinSize = NSSize(width: 640, height: 440)
            window.isReleasedWhenClosed = false
            window.setFrameAutosaveName("LeanKeysConverter")
            window.center()
            window.delegate = self
            self.window = window
        }
        if !files.isEmpty { model.add(files); model.mode = .files }
        // A menu-bar app needs to become a regular app for its window to take keyboard focus.
        NSApp.setActivationPolicy(.regular)
        ensureMainMenu()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func ensureMainMenu() {
        guard NSApp.mainMenu == nil else { return }
        let mainMenu = NSMenu()
        let appMenu = NSMenu(title: "LeanKeys")
        let appItem = NSMenuItem(title: "LeanKeys", action: nil, keyEquivalent: "")
        appItem.submenu = appMenu
        appMenu.addItem(NSMenuItem(title: "Đóng cửa sổ", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        appMenu.addItem(NSMenuItem(title: "Thoát LeanKeys", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        mainMenu.addItem(appItem)

        let editMenu = NSMenu(title: "Sửa")
        let editItem = NSMenuItem(title: "Sửa", action: nil, keyEquivalent: "")
        editItem.submenu = editMenu
        editMenu.addItem(NSMenuItem(title: "Hoàn tác", action: Selector(("undo:")), keyEquivalent: "z"))
        editMenu.addItem(NSMenuItem(title: "Làm lại", action: Selector(("redo:")), keyEquivalent: "Z"))
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "Cắt", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Sao chép", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Dán", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Chọn tất cả", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu
    }

    public func windowWillClose(_ notification: Notification) {
        model.clearTextBuffers()
        // Go back to a menu-bar-only app unless another window (Settings…) is still open.
        DispatchQueue.main.async {
            let others = NSApp.windows.filter { $0 !== self.window && $0.isVisible && $0.styleMask.contains(.titled) }
            if others.isEmpty { NSApp.setActivationPolicy(.accessory) }
        }
    }
}

final class ConverterModel: ObservableObject {
    enum Mode: String, CaseIterable { case text = "Văn bản", files = "Tệp" }

    struct FileItem: Identifiable {
        enum State { case waiting, working(String? = nil), done(DocumentConverter.Output), failed(String) }
        let id = UUID()
        let url: URL
        var state: State = .waiting
    }

    @Published var mode: Mode = .text
    @Published var source: VietnameseConversion.Source = .auto { didSet { refresh(); resetFinishedFilesForReconvert() } }
    @Published var target: VietnameseCharset? { didSet { refresh(); resetFinishedFilesForReconvert() } }
    @Published var caseTool: VietnameseConversion.CaseTool = .keep { didSet { refresh(); resetFinishedFilesForReconvert() } }
    @Published var input = "" { didSet { refresh() } }
    @Published private(set) var output = ""
    @Published private(set) var status = ""
    @Published private(set) var lastDetectedSource: VietnameseCharset?
    @Published var files: [FileItem] = []
    @Published var outputFolder: URL?
    @Published private(set) var converting = false

    /// Only the newest text conversion runs: a queued one that a later edit replaced is skipped before the work,
    /// so pasting a large text and typing on does not pile up full conversions (audit 2026-12-07).
    private let requests = LatestRequest()
    private let cancelState = CancelFlag()
    private let textQueue = DispatchQueue(label: "LeanKeys.converter.text", qos: .userInitiated)
    private let fileQueue = DispatchQueue(label: "LeanKeys.converter.files", qos: .userInitiated)

    var conversion: VietnameseConversion { VietnameseConversion(source: source, target: target, caseTool: caseTool) }

    // MARK: Text

    func clearTextBuffers() {
        _ = requests.next()
        input = ""
        output = ""
        status = ""
        lastDetectedSource = nil
    }

    var outputCountsSummary: String? {
        guard !output.isEmpty else { return nil }
        let chars = output.count
        var words = 0
        var inWord = false
        for ch in output {
            if ch.isWhitespace || ch.isNewline {
                inWord = false
            } else if !inWord {
                words += 1
                inWord = true
            }
        }
        return "\(chars) ký tự · \(words) từ"
    }

    func refresh() {
        let gen = requests.next()
        let text = input
        let conversion = conversion
        guard !text.isEmpty else {
            output = ""
            status = ""
            lastDetectedSource = nil
            return
        }
        textQueue.async { [requests] in
            guard requests.isLatest(gen) else { return }
            let result = conversion.convert(text)
            var status: String
            switch (conversion.source, result.decodedFrom) {
            case (.auto, let from?): status = "Nhận ra \(from.shortName)"
            case (.auto, nil): status = VietnameseCharset.containsUnicodeVietnamese(text) ? "Chữ đã là Unicode" : "Chưa nhận ra bảng mã — hãy chọn ở ô \"Từ\""
            default: status = ""
            }
            if result.skippedUnicodeParts > 0 { status += (status.isEmpty ? "" : " · ") + "\(result.skippedUnicodeParts) đoạn đã đúng Unicode, giữ nguyên" }
            DispatchQueue.main.async {
                guard self.requests.isLatest(gen) else { return }
                self.lastDetectedSource = result.decodedFrom
                self.output = result.text
                self.status = status
            }
        }
    }

    func pasteFromClipboard() {
        if let s = NSPasteboard.general.string(forType: .string) { input = s }
    }

    func copyOutput() {
        guard !output.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(output, forType: .string)
        status = "Đã copy kết quả"
    }

    /// Swaps the direction: "TCVN3 → Unicode" becomes "Unicode → TCVN3" and back. When source is `.auto`, uses the last detected charset.
    func swap() {
        switch (source, target) {
        case let (.charset(c), nil): source = .unicode; target = c
        case let (.unicode, c?): source = .charset(c); target = nil
        case let (.auto, c?): source = .charset(c); target = nil
        case (.auto, nil):
            if let detected = lastDetectedSource {
                source = .unicode
                target = detected
            }
        default:
            break
        }
        if mode == .text, !output.isEmpty { input = output }
    }

    // MARK: Files

    func add(_ urls: [URL]) {
        let fm = FileManager.default
        var expanded: [URL] = []
        for url in urls {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                if let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
                    for case let fileURL as URL in enumerator where DocumentConverter.kind(of: fileURL) != nil {
                        expanded.append(fileURL)
                    }
                }
            } else {
                expanded.append(url)
            }
        }
        let known = Set(files.map(\.url))
        files += expanded.filter { !known.contains($0) }.map { FileItem(url: $0) }
    }

    private func resetFinishedFilesForReconvert() {
        guard !converting else { return }
        for idx in files.indices {
            switch files[idx].state {
            case .done, .failed: files[idx].state = .waiting
            default: break
            }
        }
    }

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = DocumentConverter.supportedExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.message = "Chọn tệp cần chuyển mã"
        if panel.runModal() == .OK { add(panel.urls) }
    }

    func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Lưu vào đây"
        if panel.runModal() == .OK { outputFolder = panel.url }
    }

    /// Files not converted yet (a finished file is not converted again).
    var pendingCount: Int { files.filter { if case .done = $0.state { return false }; return true }.count }

    func cancelConversion() {
        cancelState.cancel()
    }

    func convertFiles() {
        let conversion = conversion
        let folder = outputFolder
        let pending = files.indices.filter { if case .done = files[$0].state { return false }; return true }
        guard !pending.isEmpty else { return }
        cancelState.reset()
        converting = true
        for i in pending { files[i].state = .working(nil) }
        let items = pending.map { (files[$0].id, files[$0].url) }
        let total = items.count
        fileQueue.async { [cancelState] in
            for (index, (id, url)) in items.enumerated() {
                if cancelState.isCancelled {
                    DispatchQueue.main.async { self.applyFileResult(id: id, state: .failed("Đã huỷ")) }
                    continue
                }
                let prefix = total > 1 ? "Tệp \(index + 1)/\(total): " : ""
                DispatchQueue.main.async {
                    self.applyFileResult(id: id, state: .working(prefix + "Đang chuyển…"))
                }
                let state: FileItem.State
                do {
                    let out = try DocumentConverter.convert(
                        url,
                        with: conversion,
                        outputFolder: folder,
                        shouldCancel: { cancelState.isCancelled },
                        onProgress: { note in
                            DispatchQueue.main.async {
                                self.applyFileResult(id: id, state: .working(prefix + note))
                            }
                        }
                    )
                    state = .done(out)
                } catch {
                    state = .failed(error.localizedDescription)
                }
                DispatchQueue.main.async {
                    self.applyFileResult(id: id, state: state)
                }
            }
            DispatchQueue.main.async { self.converting = false }
        }
    }

    func applyFileResult(id: UUID, state: FileItem.State) {
        if let idx = files.firstIndex(where: { $0.id == id }) {
            files[idx].state = state
        }
    }

    func reveal(_ item: FileItem) {
        if case let .done(out) = item.state { NSWorkspace.shared.activateFileViewerSelecting([out.url]) }
        else { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
    }
}

struct ConverterView: View {
    @ObservedObject var model: ConverterModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            options
            Picker("", selection: $model.mode) {
                ForEach(ConverterModel.Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 220)
            switch model.mode {
            case .text: textPane
            case .files: filesPane
            }
        }
        .padding(18)
    }

    // MARK: Options

    private var options: some View {
        HStack(spacing: 10) {
            Text("Từ").fixedSize()
            Picker("Từ", selection: $model.source) {
                Text("Tự nhận bảng mã").tag(VietnameseConversion.Source.auto)
                Text("Unicode").tag(VietnameseConversion.Source.unicode)
                Divider()
                ForEach(VietnameseCharset.decodeCommon + VietnameseCharset.rare, id: \.self) {
                    Text($0.decodeTitle).tag(VietnameseConversion.Source.charset($0))
                }
            }
            .labelsHidden()
            .frame(minWidth: 150, maxWidth: 200)
            Button(action: model.swap) { Image(systemName: "arrow.left.arrow.right") }
                .help("Đổi chiều chuyển")
                .accessibilityLabel(Text("Đổi chiều chuyển"))
            Text("Sang").fixedSize()
            Picker("Sang", selection: $model.target) {
                Text("Unicode").tag(VietnameseCharset?.none)
                Divider()
                ForEach(VietnameseCharset.encodeCommon + VietnameseCharset.rare, id: \.self) {
                    Text($0.title).tag(VietnameseCharset?.some($0))
                }
            }
            .labelsHidden()
            .frame(width: 200)
            Spacer()
            Picker("Kiểu chữ", selection: $model.caseTool) {
                ForEach(VietnameseConversion.CaseTool.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .frame(width: 200)
        }
    }

    // MARK: Text

    private var textPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                editor("Chữ cần chuyển", text: $model.input, editable: true)
                editor("Kết quả", text: .constant(model.output), editable: false)
            }
            HStack {
                Button("Dán từ bộ nhớ tạm", action: model.pasteFromClipboard)
                Button("Xoá") { model.input = "" }
                Text(model.status).font(.callout).foregroundColor(.secondary).lineLimit(1)
                Spacer()
                if let counts = model.outputCountsSummary {
                    Text(counts).font(.caption).foregroundColor(.secondary)
                }
                Button("Copy kết quả", action: model.copyOutput)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(model.output.isEmpty)
            }
        }
    }

    private func editor(_ title: String, text: Binding<String>, editable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            TextEditor(text: text)
                .font(.body)
                .padding(4)
                .background(Color(NSColor.textBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(NSColor.separatorColor)))
                .accessibilityLabel(Text(title))
                .opacity(editable ? 1 : 0.95)
        }
    }

    // MARK: Files

    @State private var dropTargeted = false

    private var filesPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6]))
                    .foregroundColor(dropTargeted ? .accentColor : Color(NSColor.separatorColor))
                if model.files.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "doc.on.doc").font(.system(size: 28)).foregroundColor(.secondary)
                        Text("Kéo thả tệp vào đây").font(.headline)
                        Text("Word, Excel, PowerPoint, RTF, DOC, PDF, TXT, CSV, HTML. Tệp gốc giữ nguyên; kết quả lưu thành tệp mới.")
                            .font(.callout).foregroundColor(.secondary).multilineTextAlignment(.center)
                        Button("Chọn tệp…", action: model.chooseFiles).padding(.top, 4)
                    }
                    .padding()
                } else {
                    List {
                        ForEach(model.files) { item in fileRow(item) }
                            .onDelete { offsets in
                                guard !model.converting else { return }
                                model.files.remove(atOffsets: offsets)
                            }
                    }
                    .padding(4)
                }
            }
            .onDrop(of: [UTType.fileURL], isTargeted: $dropTargeted) { providers in
                for provider in providers {
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        if let url { DispatchQueue.main.async { model.add([url]) } }
                    }
                }
                return true
            }
            HStack {
                Button("Thêm tệp…", action: model.chooseFiles)
                Button("Xoá danh sách") { model.files.removeAll() }.disabled(model.files.isEmpty || model.converting)
                Divider().frame(height: 16)
                Text("Lưu vào:")
                Text(model.outputFolder?.lastPathComponent ?? "cạnh tệp gốc").foregroundColor(.secondary)
                Button("Đổi…", action: model.chooseOutputFolder)
                if model.outputFolder != nil { Button("Cạnh tệp gốc") { model.outputFolder = nil } }
                Spacer()
                if model.converting {
                    ProgressView().controlSize(.small)
                    Button("Huỷ", action: model.cancelConversion)
                }
                Button(model.pendingCount == 0 && !model.files.isEmpty ? "Đã chuyển xong" : "Chuyển \(model.pendingCount) tệp",
                       action: model.convertFiles)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(model.pendingCount == 0 || model.converting)
            }
        }
    }

    private func fileRow(_ item: ConverterModel.FileItem) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.url.lastPathComponent).lineLimit(1)
                switch item.state {
                case .waiting:
                    Text("Chờ chuyển").font(.caption).foregroundColor(.secondary)
                case let .working(note):
                    Text(note ?? "Đang chuyển…").font(.caption).foregroundColor(.secondary)
                case let .done(out):
                    Text((["→ " + out.url.lastPathComponent] + out.notes).joined(separator: " · "))
                        .font(.caption).foregroundColor(.green).lineLimit(2)
                case let .failed(message):
                    Text(message).font(.caption).foregroundColor(.orange).lineLimit(2)
                }
            }
            Spacer()
            Button("Hiện trong Finder") { model.reveal(item) }.buttonStyle(.borderless).font(.caption)
        }
        .padding(.vertical, 2)
    }
}

/// Hands out request numbers and says whether one is still the newest. Thread-safe: numbers are taken on the main
/// thread and checked on a background queue.
final class LatestRequest {
    private let lock = NSLock()
    private var latest = 0

    func next() -> Int { lock.withLock { latest += 1; return latest } }
    func isLatest(_ request: Int) -> Bool { lock.withLock { request == latest } }
}

final class CancelFlag {
    private let lock = NSLock()
    private var cancelled = false

    func reset() { lock.withLock { cancelled = false } }
    func cancel() { lock.withLock { cancelled = true } }
    var isCancelled: Bool { lock.withLock { cancelled } }
}
