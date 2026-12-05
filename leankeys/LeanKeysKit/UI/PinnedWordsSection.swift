import AppKit
import SwiftUI

/// Inline deterministic "Từ giữ nguyên" workspace inside the `Gõ tắt` tab — zero nested sheets.
public struct PinnedWordsSection: View {
    static let title = "Từ giữ nguyên"
    static let placeholder = "Nhập từ muốn giữ nguyên (vd: mix, beer, react)…"
    static let addButtonTitle = "Thêm"
    static let emptyText = "Chưa có từ nào. Các từ thêm ở đây sẽ không bị đổi dấu hay tự sửa."

    @ObservedObject private var model: UndoLearning
    @State private var inputText = ""
    @State private var feedback: String?

    public init(model: UndoLearning = .shared) {
        self.model = model
    }

    public var body: some View {
        LeanCard {
            HStack(spacing: 8) {
                TextField(Self.placeholder, text: $inputText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
                    .onSubmit(addWords)
                Button(Self.addButtonTitle, action: addWords)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, LeanMetrics.rowHorizontalPadding)
            .padding(.vertical, 10)

            if let feedback {
                HStack {
                    Text(feedback)
                        .font(.system(size: 11))
                        .foregroundColor(Color(NSColor.secondaryLabelColor))
                    Spacer()
                }
                .padding(.horizontal, LeanMetrics.rowHorizontalPadding)
                .padding(.bottom, 8)
            }

            Divider().opacity(0.65)

            if model.pinnedWords.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "pin")
                        .font(.system(size: 24))
                        .foregroundColor(Color(NSColor.tertiaryLabelColor))
                    Text(Self.emptyText)
                        .font(.system(size: 12))
                        .foregroundColor(Color(NSColor.secondaryLabelColor))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(model.pinnedWords, id: \.self) { word in
                        HStack(spacing: 8) {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 10))
                                .foregroundColor(Color(NSColor.secondaryLabelColor))
                            Text(word)
                                .font(.system(size: 12.5))
                            Spacer()
                            Button {
                                model.unpin(word)
                                feedback = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(Color(NSColor.tertiaryLabelColor))
                            }
                            .buttonStyle(.borderless)
                            .help(UndoLearningSection.unpinHelp)
                            .accessibilityLabel(Text("\(UndoLearningSection.unpinHelp) \(word)"))
                        }
                        .padding(.vertical, 2)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
    }

    private func addWords() {
        let tokens = inputText
            .split { $0 == "," || $0 == ";" || $0.isNewline }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return }
        let result = model.pin(tokens)
        feedback = UndoLearningSection.pinResultLine(added: result.added, skipped: result.skipped)
        inputText = ""
    }
}
