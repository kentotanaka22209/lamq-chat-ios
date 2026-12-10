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

/// 推論エンジンのロード状態
enum EngineLoadState: Equatable {
    case idle
    case loading(ModelKind)
    case loaded(ModelKind)
    case failed(ModelKind, String)
}

/// チャット画面の状態・モデル切り替え・送受信ロジックを管理する ViewModel
@MainActor
final class ChatViewModel: ObservableObject {
    private static let selectedModelKey = "selectedModel"

    /// 現在選択中のモデル（UserDefaults に永続化）
    @Published var selectedModel: ModelKind {
        didSet {
            guard oldValue != selectedModel else { return }
            UserDefaults.standard.set(selectedModel.rawValue, forKey: Self.selectedModelKey)
            errorMessage = nil
        }
    }

    /// モデルごとのチャット履歴（メモリ内保持）
    @Published private var messagesByModel: [ModelKind: [Message]] = [:]
    @Published var isGenerating: Bool = false
    @Published var errorMessage: String?
    @Published private(set) var engineState: EngineLoadState = .idle

    /// 現在選択中モデルのメッセージ一覧
    var messages: [Message] {
        messagesByModel[selectedModel] ?? []
    }

    private enum LoadedEngine {
        case inkling(ChatEngine)
        case nanbeige(NanbeigeEngine)

        var kind: ModelKind {
            switch self {
            case .inkling:
                return .inkling
            case .nanbeige:
                return .nanbeige
            }
        }
    }

    /// メモリ節約のため同時に1つのエンジンのみ保持する
    private var loadedEngine: LoadedEngine?
    /// 履歴クリア・モデル切り替え後に古い生成結果が反映されるのを防ぐためのセッション識別子
    private var sessionID = UUID()

    init() {
        if let savedRaw = UserDefaults.standard.string(forKey: Self.selectedModelKey),
           let savedModel = ModelKind(rawValue: savedRaw) {
            self.selectedModel = savedModel
        } else {
            self.selectedModel = .inkling
        }
    }

    /// 現在ロードされているエンジン／セッションへの参照を解放する
    func unloadEngine() {
        sessionID = UUID()
        isGenerating = false
        loadedEngine = nil
        engineState = .idle
    }

    /// 指定モデルのエンジンをロードする（切り替え時は既存エンジンを先に解放する）
    func loadEngine(for kind: ModelKind, modelDirectory: URL) async {
        if loadedEngine?.kind == kind {
            engineState = .loaded(kind)
            return
        }

        // 先に既存エンジン／セッションを解放してメモリを空ける
        sessionID = UUID()
        isGenerating = false
        loadedEngine = nil
        engineState = .loading(kind)

        await Task.yield()

        do {
            try Task.checkCancellation()

            let newEngine: LoadedEngine
            switch kind {
            case .inkling:
                let engine = try await ChatEngine(modelDirectory: modelDirectory)
                newEngine = .inkling(engine)
            case .nanbeige:
                let engine = try await NanbeigeEngine(modelDirectory: modelDirectory)
                newEngine = .nanbeige(engine)
            }

            try Task.checkCancellation()
            loadedEngine = newEngine
            engineState = .loaded(kind)
        } catch is CancellationError {
            // キャンセル時は新しいロードタスク側で状態を更新する
        } catch {
            loadedEngine = nil
            engineState = .failed(kind, error.localizedDescription)
        }
    }

    /// ユーザーメッセージを送信し、選択中のモデルから応答を生成する
    func send(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isGenerating else {
            return
        }
        guard let engine = loadedEngine, engine.kind == selectedModel else {
            return
        }

        let targetModel = selectedModel
        errorMessage = nil
        messagesByModel[targetModel, default: []].append(Message(role: .user, content: trimmed))

        let activeSessionID = sessionID
        let history = (messagesByModel[targetModel] ?? []).map {
            (role: $0.role.rawValue, content: $0.content)
        }
        isGenerating = true

        Task { [weak self] in
            guard let self else { return }
            defer {
                if self.sessionID == activeSessionID {
                    self.isGenerating = false
                }
            }

            do {
                let replyText: String
                let statsText: String

                switch engine {
                case .inkling(let inklingEngine):
                    let result = try await inklingEngine.generate(history: history)
                    replyText = result.text.isEmpty ? "（応答がありませんでした）" : result.text
                    statsText = String(
                        format: "%.1f tok/s・TTFT %.1fs・ピーク %.2fGB",
                        result.tokensPerSecond,
                        result.timeToFirstToken,
                        result.peakGB
                    )

                case .nanbeige(let nanbeigeEngine):
                    let result = try await nanbeigeEngine.generate(userText: trimmed)
                    replyText = result.text.isEmpty ? "（応答がありませんでした）" : result.text
                    statsText = String(format: "所要時間 %.1fs", result.elapsedSeconds)
                }

                guard self.sessionID == activeSessionID, self.selectedModel == targetModel else {
                    return
                }

                self.messagesByModel[targetModel, default: []].append(
                    Message(role: .assistant, content: replyText, stats: statsText)
                )
            } catch {
                guard self.sessionID == activeSessionID, self.selectedModel == targetModel else {
                    return
                }
                self.errorMessage = "生成に失敗しました: \(error.localizedDescription)"
            }
        }
    }

    /// 現在選択中モデルの会話履歴をすべて消去する
    func clear() {
        sessionID = UUID()
        messagesByModel[selectedModel] = []
        errorMessage = nil
        isGenerating = false

        if case .nanbeige(let nanbeigeEngine) = loadedEngine, selectedModel == .nanbeige {
            nanbeigeEngine.resetSession()
        }
    }
}
