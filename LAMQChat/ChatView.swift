import SwiftUI

/// メッセージ一覧と入力欄を備えたチャット画面
struct ChatView: View {
    @ObservedObject var viewModel: ChatViewModel
    @State private var inputText: String = ""
    @FocusState private var isInputFocused: Bool

    private let bottomAnchorID = "chat-bottom-anchor"

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                modelPickerBar

                Divider()

                if let errorMessage = viewModel.errorMessage {
                    errorBanner(errorMessage)
                }

                messageList

                Divider()

                inputBar
            }
            .navigationTitle("LAMQ Chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("履歴クリア") {
                        viewModel.clear()
                    }
                    .disabled(viewModel.messages.isEmpty || viewModel.isGenerating)
                }
            }
        }
    }

    // MARK: - サブビュー

    private var modelPickerBar: some View {
        Picker("モデル", selection: $viewModel.selectedModel) {
            ForEach(ModelKind.allCases) { kind in
                Text(kind.displayName).tag(kind)
            }
        }
        .pickerStyle(.segmented)
        .disabled(viewModel.isGenerating)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if viewModel.messages.isEmpty && !viewModel.isGenerating {
                    VStack(spacing: 8) {
                        Text("メッセージを入力して会話を始めましょう")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(viewModel.messages) { message in
                            MessageBubbleView(message: message)
                        }

                        if viewModel.isGenerating {
                            generatingIndicator
                        }

                        Color.clear
                            .frame(height: 1)
                            .id(bottomAnchorID)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages.count) { _, _ in
                scrollToBottom(proxy: proxy)
            }
            .onChange(of: viewModel.isGenerating) { _, _ in
                scrollToBottom(proxy: proxy)
            }
            .onChange(of: viewModel.selectedModel) { _, _ in
                scrollToBottom(proxy: proxy)
            }
        }
    }

    private var generatingIndicator: some View {
        HStack(spacing: 8) {
            ProgressView()
            Text("生成中…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.vertical, 4)
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("メッセージを入力…", text: $inputText, axis: .vertical)
                .lineLimit(1...5)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .focused($isInputFocused)
                .disabled(viewModel.isGenerating)

            Button {
                sendCurrentInput()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 32))
            }
            .disabled(!canSend)
            .accessibilityLabel("送信")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(.caption)
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                viewModel.errorMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel("エラーを閉じる")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.red.opacity(0.1))
    }

    // MARK: - アクション

    private var canSend: Bool {
        !viewModel.isGenerating && !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendCurrentInput() {
        let text = inputText
        inputText = ""
        isInputFocused = false
        viewModel.send(text: text)
    }

    private func scrollToBottom(proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo(bottomAnchorID, anchor: .bottom)
        }
    }
}

/// 1件のチャットメッセージを表示する吹き出しビュー
private struct MessageBubbleView: View {
    let message: Message

    private var isUser: Bool {
        message.role == .user
    }

    var body: some View {
        HStack {
            if isUser {
                Spacer(minLength: 48)
            }

            VStack(alignment: isUser ? .trailing : .leading, spacing: 4) {
                Text(message.content)
                    .font(.body)
                    .foregroundStyle(isUser ? Color.white : Color.primary)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(isUser ? Color.accentColor : Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                // 統計情報がある場合は本文の下に小さく表示する
                if let stats = message.stats, !stats.isEmpty {
                    Text(stats)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
            }

            if !isUser {
                Spacer(minLength: 48)
            }
        }
    }
}
