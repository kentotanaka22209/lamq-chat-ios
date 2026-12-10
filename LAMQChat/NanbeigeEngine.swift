import Foundation
import HuggingFace
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

/// mlx-swift-lm 3.x を用いて Nanbeige4.3-3B を推論するエンジン
final class NanbeigeEngine: @unchecked Sendable {
    private static let defaultParameters = GenerateParameters(
        maxTokens: 2048,
        temperature: 0.6,
        topP: 0.95
    )

    private let container: ModelContainer
    private let lock = NSLock()
    private var session: ChatSession

    /// ローカルのモデルディレクトリから mlx-swift-lm コンテナをロードし、セッションを初期化する
    init(modelDirectory: URL) async throws {
        let configuration = ModelConfiguration(directory: modelDirectory)
        let container = try await LLMModelFactory.shared.loadContainer(
            from: #hubDownloader(),
            using: #huggingFaceTokenizerLoader(),
            configuration: configuration
        )
        self.container = container
        self.session = ChatSession(container, generateParameters: Self.defaultParameters)
    }

    /// ユーザー発言を送信し、思考過程（`<think>...</think>`）を除去した応答と経過時間を返す
    func generate(userText: String) async throws -> (text: String, elapsedSeconds: Double) {
        let activeSession = currentSession()
        let start = CFAbsoluteTimeGetCurrent()
        let rawReply = try await activeSession.respond(to: userText)
        let elapsed = max(0, CFAbsoluteTimeGetCurrent() - start)
        let cleaned = Self.stripThinkingTags(from: rawReply)
        return (text: cleaned, elapsedSeconds: elapsed)
    }

    /// 会話履歴をリセットするため ChatSession を作り直す
    func resetSession() {
        lock.lock()
        session = ChatSession(container, generateParameters: Self.defaultParameters)
        lock.unlock()
    }

    private func currentSession() -> ChatSession {
        lock.lock()
        defer { lock.unlock() }
        return session
    }

    /// 応答に含まれる `<think>...</think>` ブロックを取り除く
    static func stripThinkingTags(from text: String) -> String {
        var result = text

        // 閉じた <think>...</think> ブロックを改行含めすべて除去する
        if let regex = try? NSRegularExpression(pattern: "<think>[\\s\\S]*?</think>", options: []) {
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "")
        }

        // テンプレート側で <think> が付与された場合に残る </think> 以前を除去する
        if let closeRange = result.range(of: "</think>", options: .backwards) {
            result = String(result[closeRange.upperBound...])
        }

        // トークン上限等で閉じられなかった末尾の <think>... を除去する
        if let openRange = result.range(of: "<think>") {
            result = String(result[..<openRange.lowerBound])
        }

        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
