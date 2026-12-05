import AppKit
import SwiftUI

/// "Từ giữ nguyên" inside the `Gõ tắt` tab: one field to add words, then the list. A grouped `Form`, no sheet.
public struct PinnedWordsSection: View {
    static let title = "Từ giữ nguyên"
    static let placeholder = "vd: mix, beer, react"
    static let addButtonTitle = "Thêm"
    static let emptyText = "Từ thêm ở đây luôn ra đúng như gõ, không bị đổi dấu hay tự sửa."

    @ObservedObject private var model: UndoLearning
    @State private var inputText = ""
    @State private var feedback: String?

    public init(model: UndoLearning = .shared) {
        self.model = model
    }

    public var body: some View {
        Form {
            Section {
                HStack(spacing: 8) {
                    TextField(Self.title, text: $inputText, prompt: Text(Self.placeholder))
                        .labelsHidden()
                        .onSubmit(addWords)
                    Button(Self.addButtonTitle, action: addWords)
                        .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } footer: {
                Text(feedback ?? Self.emptyText).leanSecondary()
            }

            if !model.pinnedWords.isEmpty {
                Section {
                    ForEach(model.pinnedWords, id: \.self) { word in
                        HStack {
                            Text(word)
                            Spacer()
                            Button {
                                model.unpin(word)
                                feedback = nil
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                            .help(UndoLearningSection.unpinHelp)
                            .accessibilityLabel(Text("\(UndoLearningSection.unpinHelp) \(word)"))
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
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
