# LAMQChat アップデート仕様: 2モデル切り替え

既存アプリ（Inkling-2-Mini 専用）を、Inkling-2-Mini と Nanbeige4.3-3B を切り替えて使えるように改修する。
既存コードを読み、最小限の変更で以下を実装すること。UI文言は日本語。Swift 5.0 / iOS 18。

## モデル定義

```swift
enum ModelKind: String, CaseIterable, Identifiable {
    case inkling   // 表示名 "Inkling"  サブ "Inkling-2-Mini 約9.5GB"
    case nanbeige  // 表示名 "Nanbeige" サブ "Nanbeige4.3-3B 約3.2GB"
}
```

- inkling: 既存の通り Hugging Face `shinmegamiboson/Inkling-2-Mini-LookAtMyQuant-3.9-5.6GB` を
  ダウンロードし、vendored ランタイム `LookAtMyQuantInkling` + swift-transformers で推論。
- nanbeige: Hugging Face `barozp/Nanbeige4.3-3B-MLX-4bit`（総量約3.2GB、model.safetensors 1ファイル＋tokenizer類）を
  ダウンロードし、**mlx-swift-lm 3.33.0** で推論する。アーキテクチャ `nanbeige`（num_loops=2）は対応済み。

## 依存関係（project.yml は別途更新済み前提）

追加済みパッケージ:
- mlx-swift-lm 3.33.0: products `MLXLLM`, `MLXLMCommon`, `MLXHuggingFace`
- swift-huggingface: product `HuggingFace`
- swift-transformers: product `Tokenizers`（既存、1.3.0に更新済み）

Nanbeige のロードと生成は mlx-swift-lm 3.x の公式パターンを使う:

```swift
import MLXLLM
import MLXLMCommon
import MLXHuggingFace
import HuggingFace
import Tokenizers

let configuration = ModelConfiguration(directory: modelDirectoryURL)
let container = try await LLMModelFactory.shared.loadContainer(
    from: #hubDownloader(),
    using: #huggingFaceTokenizerLoader(),
    configuration: configuration
)
let session = ChatSession(container)
let reply = try await session.respond(to: userText)
```

- ローカルディレクトリ指定なので downloader は実際には使われない（自前のダウンロード管理を使うため）。
- `ChatSession` は会話履歴を内部保持する。モデル切り替え時はセッションを作り直す。
- 生成パラメータは `ChatSession(container, generateParameters: GenerateParameters(maxTokens: 2048, temperature: 0.6, topP: 0.95))`
  のように指定してよい（APIが合わない場合はデフォルトでよい）。
- 応答に `<think>...</think>` が含まれる場合は、表示前にその部分を取り除く（思考過程は表示しない）。

## ModelStore の改修

- モデルごとに状態を持つ: `state(for: ModelKind) -> State`（notDownloaded / downloading(Double) / verifying / ready / failed(String)）。
- 保存先: Application Support/LAMQChat/Model/Inkling と .../Model/Nanbeige。
  - 旧バージョンの保存先（Application Support/LAMQChat/Model 直下に Inkling のファイルがある場合）は、
    起動時に検出したら Inkling フォルダへ移動して再ダウンロードを避けること（可能な範囲でよい）。
- ダウンロード処理は既存の汎用ロジック（HF API `?blobs=true` でファイル一覧取得、.gitattributes/README.md 除外、
  サイズ一致ファイルはスキップ、逐次ダウンロード、進捗公開）をモデルごとに使えるよう一般化する。
- `deleteModel(_ kind: ModelKind)` を用意する。

## ChatEngine / ViewModel の改修

- 現在選択中のモデル `selectedModel: ModelKind` を保持し、UserDefaults に永続化する（デフォルト inkling）。
- エンジンは同時に1つだけロードする。切り替え時は現在のエンジン／セッションへの参照を解放してから
  次をロードする（メモリ節約）。ロード中は既存のローディング表示を使う。
- チャット履歴はモデルごとに別々に保持する（メモリ内のみでよい）。切り替えても各履歴は残る。
  - Inkling 側は既存通り履歴からプロンプトを組み立てる。
  - Nanbeige 側は ChatSession が履歴を持つので、ユーザー発言だけを渡す。
    ただし履歴表示用にメッセージ配列は ViewModel 側でも保持する。
- 送信・生成中表示・エラー表示は既存の挙動を維持する。
- 統計表示: Inkling は既存通り。Nanbeige は経過時間のみでよい。

## UI の改修

- チャット画面上部（ナビゲーションバー内またはその直下）にモデル切り替えのセグメントコントロールを置く:
  「Inkling」「Nanbeige」。
- 選択モデルが未ダウンロードなら、そのモデルのダウンロード画面（モデル名・サイズ・ダウンロードボタン・進捗）を表示する。
  ダウンロード完了後は自動でロードしてチャット画面へ。
- ダウンロード画面には他モデルの状態も小さく表示し、切り替えられるようにする（任意だが望ましい）。
- 生成中はセグメントを無効化する。

## 注意

- 既存の Inkling 推論コード（プロンプト組み立て、InklingRunner 呼び出し、統計）は壊さないこと。
- コンパイルが通ることを最優先する。不確かなAPIは公式ドキュメントのパターンに寄せ、最小構成にする。
- 変更したファイルの一覧と、設計判断（特に mlx-swift-lm API の使い方）を最後に報告すること。
