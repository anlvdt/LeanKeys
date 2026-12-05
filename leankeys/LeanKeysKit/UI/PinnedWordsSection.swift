import AppKit
import SwiftUI

/// Compact deterministic "Từ giữ nguyên" card for Phím tắt & Gõ tắt: lets users pin words
/// that LeanKeys should never rewrite (technical terms, names, slang) without enabling automatic learning.
public struct PinnedWordsSection: View {
    static let title = "Từ giữ nguyên"
    static let subtitle = "Không đổi dấu hay tự sửa các từ này khi gõ"
    static let addButtonTitle = "Thêm từ…"
    static let emptyText = "Chưa có từ giữ nguyên nào."

    @ObservedObject private var model: UndoLearning
    @State private var showPinSheet = false
    @State private var pinText = ""
    @State private var pinResult: String?

    public init(model: UndoLearning = .shared) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.title).font(.system(size: 13))
                    Text(model.pinnedWords.isEmpty
                        ? Self.subtitle
                        : "\(model.pinnedWords.count) từ đang giữ nguyên")
                        .font(.system(size: 11))
                        .foregroundColor(Color(NSColor.secondaryLabelColor))
                        .lineLimit(1)
                }
                Spacer()
                Button(Self.addButtonTitle) { pinText = ""; showPinSheet = true }
                    .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            if let pinResult {
                Text(pinResult)
                    .font(.system(size: 11))
                    .foregroundColor(Color(NSColor.secondaryLabelColor))
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }

            if !model.pinnedWords.isEmpty {
                Divider().padding(.leading, 12)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(model.pinnedWords, id: \.self) { word in
                            HStack(spacing: 6) {
                                Image(systemName: "pin.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(Color(NSColor.secondaryLabelColor))
                                Text(word).font(.system(size: 12)).lineLimit(1)
                                Spacer()
                                Button {
                                    model.unpin(word)
                                    pinResult = nil
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundColor(Color(NSColor.tertiaryLabelColor))
                                }
                                .buttonStyle(.borderless)
                                .help(UndoLearningSection.unpinHelp)
                                .accessibilityLabel(Text("\(UndoLearningSection.unpinHelp) \(word)"))
                            }
                            .frame(height: 24)
                            .padding(.horizontal, 12)
                        }
                    }
                }
                .frame(height: min(CGFloat(model.pinnedWords.count) * 24, 144))
                .padding(.vertical, 4)
            }
        }
        .sheet(isPresented: $showPinSheet) {
            VStack(alignment: .leading, spacing: 10) {
                Text(UndoLearningSection.pinSheetTitle).font(.system(size: 13, weight: .medium))
                Text(UndoLearningSection.pinSheetHint)
                    .font(.system(size: 11))
                    .foregroundColor(Color(NSColor.secondaryLabelColor))
                    .lineLimit(1)
                    .help(UndoLearningSection.pinSheetHint)
                TextEditor(text: $pinText)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(width: 300, height: 140)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(NSColor.separatorColor)))
                HStack {
                    Spacer()
                    Button(UndoLearningSection.pinSheetCancel) { showPinSheet = false }
                        .keyboardShortcut(.cancelAction)
                    Button(UndoLearningSection.pinSheetAdd) {
                        let lines = pinText.split(whereSeparator: \.isNewline).map(String.init)
                        let result = model.pin(lines)
                        pinResult = UndoLearningSection.pinResultLine(added: result.added, skipped: result.skipped)
                        showPinSheet = false
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(pinText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(16)
        }
    }
}
