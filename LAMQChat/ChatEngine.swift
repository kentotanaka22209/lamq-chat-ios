import Foundation
import LookAtMyQuantInkling
import Tokenizers

/// モデルのロードとテキスト生成を担当する推論エンジン
final class ChatEngine: @unchecked Sendable {
    private let model: Inkling2Model
    private let tokenizer: any Tokenizer

    private struct LoadedResources: @unchecked Sendable {
        let model: Inkling2Model
        let tokenizer: any Tokenizer
    }

    /// モデルディレクトリからトークナイザと推論モデルをバックグラウンドで読み込む
    init(modelDirectory: URL) async throws {
        let loaded = try await Task.detached(priority: .userInitiated) { () async throws -> LoadedResources in
            // スプリットストアのキャッシュ上限をロード前に設定する（routerModeOverride はデフォルト .auto のまま）
            InklingSplitStore.cacheBytesOverride = 256_000_000
            let tokenizer = try await AutoTokenizer.from(modelFolder: modelDirectory)
            let model = try Inkling2Model(directory: modelDirectory)
            return LoadedResources(model: model, tokenizer: tokenizer)
        }.value

        self.model = loaded.model
        self.tokenizer = loaded.tokenizer
    }

    /// 会話履歴からプロンプトを組み立て、バックグラウンドで応答を生成する
    func generate(
        history: [(role: String, content: String)],
        maxTokens: Int = 512
    ) async throws -> (text: String, tokensPerSecond: Double, timeToFirstToken: Double, peakGB: Double, generatedTokens: Int) {
        let promptString = Self.formatPrompt(history: history)
        let model = self.model
        let tokenizer = self.tokenizer

        // InklingRunner.generate は同期・ブロッキングAPIのため、必ずバックグラウンドスレッドで実行する
        return try await Task.detached(priority: .userInitiated) {
            let promptTokens = tokenizer.encode(text: promptString, addSpecialTokens: false)
            guard !promptTokens.isEmpty else {
                throw ChatEngineError.emptyPrompt
            }

            let result = InklingRunner.generate(
                target: model,
                prompt: promptTokens,
                maxTokens: maxTokens
            )

            let decoded = tokenizer.decode(tokens: result.tokenIds, skipSpecialTokens: true)
            let trimmed = decoded.trimmingCharacters(in: .whitespacesAndNewlines)

            return (
                text: trimmed,
                tokensPerSecond: result.decodeTokensPerSecond,
                timeToFirstToken: result.timeToFirstTokenS,
                peakGB: result.footprintPeakGB,
                generatedTokens: result.generatedTokens
            )
        }.value
    }

    /// Inkling-2-Mini のチャットテンプレート形式（tools なし）でプロンプト文字列を組み立てる
    static func formatPrompt(history: [(role: String, content: String)]) -> String {
        var prompt = ""
        var hasInsertedEffortLevel = false

        for message in history {
            if message.role == "system" {
                prompt += "<|message_system|><|content_text|>\(message.content)<|end_message|>"
                continue
            }

            // 最初の非 system メッセージの前に1回だけ推論努力レベルを宣言する
            if !hasInsertedEffortLevel {
                prompt += "<|message_system|><|content_text|>Thinking effort level: 0.9<|end_message|>"
                hasInsertedEffortLevel = true
            }

            switch message.role {
            case "user":
                prompt += "<|message_user|><|content_text|>\(message.content)<|end_message|>"
            case "assistant":
                prompt += "<|message_model|><|content_text|>\(message.content)<|end_message|><|content_model_end_sampling|>"
            default:
                prompt += "<|message_user|><|content_text|>\(message.content)<|end_message|>"
            }
        }

        if !hasInsertedEffortLevel {
            prompt += "<|message_system|><|content_text|>Thinking effort level: 0.9<|end_message|>"
        }

        // 生成開始マーカーを末尾に付与する
        prompt += "<|message_model|>"
        return prompt
    }
}

/// 推論エンジン固有のエラー
enum ChatEngineError: LocalizedError {
    case emptyPrompt

    var errorDescription: String? {
        switch self {
        case .emptyPrompt:
            return "プロンプトのトークン化に失敗しました。"
        }
    }
}
