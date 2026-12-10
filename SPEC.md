# LAMQChat 実装仕様（SwiftUI / iOS 18）

このディレクトリに、オンデバイスLLMチャットアプリ「LAMQChat」の Swift ソースを実装する。
作成するのは `LAMQChat/` フォルダ内の Swift ファイルのみ。project.yml・entitlements・CI は既に用意済みなので触らない。

## 対象モデルとランタイム（確定情報）

- モデル: Hugging Face `shinmegamiboson/Inkling-2-Mini-LookAtMyQuant-3.9-5.6GB`（Inkling-2-Mini の RAM+flash split 版、合計約9.46GB、90ファイル）
- 推論ランタイム: ローカル Swift Package `LookAtMyQuantInkling`（`Vendor/LookAtMyQuantInkling`、import 名は `LookAtMyQuantInkling`）。公開API:
  - `Inkling2Model(directory: URL)` （throwing init。引数はモデルファイル一式が入ったディレクトリ）
  - `InklingRunner.generate(target: Inkling2Model, drafter: DSparkDrafter? = nil, prompt: [Int], maxTokens: Int, blockSize: Int? = nil, adaptive: Bool = true, eosIds: Set<Int> = [200_010, 200_006, 199_999], name: String = "inkling-2-mini") -> InklingGenerationResult`
    - 同期・ブロッキング・greedy 生成。必ずバックグラウンドで呼ぶこと。
    - 結果: `tokenIds: [Int]`（生成されたトークンID列）, `generatedTokens: Int`, `decodeTokensPerSecond: Double`, `timeToFirstTokenS: Double`, `footprintPeakGB: Double`
  - `InklingSplitStore.cacheBytesOverride: Int?`（ロード前に `256_000_000` を設定する）
  - `InklingSplitStore.routerModeOverride`（デフォルト `.auto` のまま触らない）
- トークナイザ: Swift Package `Tokenizers`（huggingface/swift-transformers、import 名は `Tokenizers`）
  - `AutoTokenizer.from(modelFolder: URL)` でモデルのディレクトリから読み込む（tokenizer.json 等が含まれている）
  - エンコードは特殊トークンを自動追加しない形（addSpecialTokens: false 相当）で行う
  - デコードは skipSpecialTokens: true

## チャットプロンプト形式（chat_template.jinja の要約、tools なしの場合）

文字列をこの順で連結する:
1. system メッセージがある場合: `<|message_system|><|content_text|>{内容}<|end_message|>`
2. 推論努力レベルの宣言（最初の非systemメッセージの前に1回だけ）: `<|message_system|><|content_text|>Thinking effort level: 0.9<|end_message|>`
3. user: `<|message_user|><|content_text|>{内容}<|end_message|>`
4. assistant（履歴）: `<|message_model|><|content_text|>{内容}<|end_message|><|content_model_end_sampling|>`
5. 最後に生成開始として `<|message_model|>` を付ける

## 作るファイル

### 1. `LAMQChat/LAMQChatApp.swift`
- `@main` の App エントリ。`ContentView` を表示するだけ。

### 2. `LAMQChat/ModelStore.swift`
- `ObservableObject`。モデルのダウンロード管理。
- 保存先: `FileManager` の Application Support 配下 `LAMQChat/Model` ディレクトリ。
- 状態: `enum State { case notDownloaded, downloading(Double), verifying, ready, failed(String) }` を `@Published` で公開。全体進捗（受信バイト数 / 総バイト数）も公開する。
- ダウンロード手順:
  1. `https://huggingface.co/api/models/shinmegamiboson/Inkling-2-Mini-LookAtMyQuant-3.9-5.6GB?blobs=true` を取得し、`siblings`（`rfilename` と `size`）からファイル一覧を作る。`.gitattributes` と `README.md` は除外する。
  2. 各ファイルを `https://huggingface.co/shinmegamiboson/Inkling-2-Mini-LookAtMyQuant-3.9-5.6GB/resolve/main/{rfilename}` から順番にダウンロードする。既に存在し、サイズが一致するファイルはスキップする。
  3. ダウンロードは `URLSession` の download task を使い、一時ファイルから保存先へ移動する。再開可能な実装にしすぎず、シンプルに保つ。
  4. 全ファイル揃ったら `.ready`。モデルのディレクトリ URL を `modelDirectory: URL?` として公開する。
- 起動時に既存ファイルを確認し、全部揃っていれば `.ready` で始める。
- モデル削除メソッド `deleteModel()` も用意する。

### 3. `LAMQChat/ChatEngine.swift`
- モデルのロードと生成を担当するクラス（`ObservableObject` でなくてよい）。
- 初期化: モデルディレクトリを受け取り、`AutoTokenizer.from(modelFolder:)` と `Inkling2Model(directory:)` をバックグラウンドでロードする。ロード前に `InklingSplitStore.cacheBytesOverride = 256_000_000` を設定する。
- `func generate(history: [(role: String, content: String)], maxTokens: Int = 512) async throws -> (text: String, tokensPerSecond: Double, timeToFirstToken: Double, peakGB: Double, generatedTokens: Int)`
  - 上記のプロンプト形式で文字列を組み立て、トークナイズし、`InklingRunner.generate` を `Task.detached` 等のバックグラウンドで実行する。
  - 返ってきた `tokenIds` をデコードしてテキスト化する。デコード結果の前後の空白は trim する。

### 4. `LAMQChat/ChatViewModel.swift`
- `@MainActor final class ChatViewModel: ObservableObject`
- `@Published var messages: [Message]`（`Message` は `Identifiable` な struct、role は user/assistant、本文と任意の統計情報を持つ）
- `@Published var isGenerating: Bool`、`@Published var errorMessage: String?`
- `send(text:)` : user メッセージを追加し、ChatEngine で生成、assistant メッセージ（本文＋「xx tok/s・TTFT x.xs・ピーク x.xxGB」の統計文字列）を追加する。
- `clear()` : 履歴を消す。

### 5. `LAMQChat/ChatView.swift`
- メッセージ一覧（スクロール）、下部にテキスト入力欄と送信ボタン。生成中はインジケータと「生成中…」表示、送信ボタン無効化。
- ナビゲーションタイトルは「LAMQ Chat」。右上に履歴クリアボタン。
- 統計情報があるメッセージは本文の下に小さく表示する。

### 6. `LAMQChat/DownloadView.swift`
- モデル未ダウンロード時の画面。説明文（「Inkling-2-Mini（26.4B MoE）を端末上で動かします。モデルのダウンロードに約9.5GB必要です。Wi-Fi推奨。」）、ダウンロードボタン、ダウンロード中はプログレスバーと進捗％とMB表示、失敗時はエラー表示と再試行ボタン。

### 7. `LAMQChat/ContentView.swift`
- `ModelStore` を `@StateObject` で持ち、状態に応じて `DownloadView` か（ロード中表示を挟んで）`ChatView` を表示する。
- モデルが ready になったら ChatEngine のロードを開始し、ロード完了後に ChatView を出す。ロード中は「モデルを読み込んでいます…」とスピナー。ロード失敗時はエラーと再試行。

## 制約
- Swift 5 言語モード、iOS 18、SwiftUI のみ。追加ライブラリは使わない（依存は LookAtMyQuantInkling と Tokenizers のみ）。
- UI テキストは日本語。
- ネットワークやファイル操作の失敗パスで force unwrap しない。
- 生成はブロッキングAPIなので UI スレッドで絶対に呼ばない。
- コードには適度に日本語コメントを付ける。
