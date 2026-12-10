import Combine
import Foundation

/// チャットの1メッセージを表すモデル
struct Message: Identifiable, Equatable {
    enum Role: String, Equatable {
        case user
        case assistant
    }

    let id: UUID
    let role: Role
    let content: String
    /// 生成速度やメモリピークなどの統計情報（アシスタント応答のみ）
    let stats: String?

    init(id: UUID = UUID(), role: Role, content: String, stats: String? = nil) {
        self.id = id
        self.role = role
        self.content = content
        self.stats = stats
    }
}

/// チャット画面の状態と送受信ロジックを管理する ViewModel
@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [Message] = []
    @Published var isGenerating: Bool = false
    @Published var errorMessage: String?

    private let engine: ChatEngine
    /// 履歴クリア後に古い生成結果が反映されるのを防ぐためのセッション識別子
    private var sessionID = UUID()

    init(engine: ChatEngine) {
        self.engine = engine
    }

    /// ユーザーメッセージを送信し、モデルから応答を生成する
    func send(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isGenerating else {
            return
        }

        errorMessage = nil
        messages.append(Message(role: .user, content: trimmed))

        let history = messages.map { (role: $0.role.rawValue, content: $0.content) }
        let activeSessionID = sessionID
        isGenerating = true

        Task { [weak self] in
            guard let self else { return }
            defer {
                if self.sessionID == activeSessionID {
                    self.isGenerating = false
                }
            }

            do {
                let result = try await self.engine.generate(history: history)
                guard self.sessionID == activeSessionID else { return }

                let statsText = String(
                    format: "%.1f tok/s・TTFT %.1fs・ピーク %.2fGB",
                    result.tokensPerSecond,
                    result.timeToFirstToken,
                    result.peakGB
                )
                let replyText = result.text.isEmpty ? "（応答がありませんでした）" : result.text
                self.messages.append(
                    Message(role: .assistant, content: replyText, stats: statsText)
                )
            } catch {
                guard self.sessionID == activeSessionID else { return }
                self.errorMessage = "生成に失敗しました: \(error.localizedDescription)"
            }
        }
    }

    /// 会話履歴をすべて消去する
    func clear() {
        sessionID = UUID()
        messages.removeAll()
        errorMessage = nil
        isGenerating = false
    }
}
