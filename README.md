# LAMQChat

iOS / iPadOS 向けのオンデバイスLLMチャットアプリ。
[Inkling-2-Mini](https://huggingface.co/thinkingmachines/Inkling-2-Mini)（Thinking Machines Lab、26.4B MoE）の
[LookAtMyQuant](https://github.com/ShinMegamiBoson/lookatmyquant) 量子化ビルド
`Inkling-2-Mini-LookAtMyQuant-3.9-5.6GB`（RAM + flash split、ピーク約3.84GB）を端末上で動かす。

## 仕組み

- 初回起動時に Hugging Face からモデル一式（約9.5GB）を端末へダウンロードする
- 推論は同梱の Swift ランタイム `LookAtMyQuantInkling`（`Vendor/` 以下にベンダー済み、mlx-swift ベース）で完全オンデバイス実行
- iOS の `increased-memory-limit` / `extended-virtual-addressing` entitlement を使用

## ビルド

GitHub Actions（macos-15）で署名なしビルドを行い、成果物（.ipa）を artifact として取得できる。
ローカルでは XcodeGen でプロジェクトを生成する:

```sh
brew install xcodegen
xcodegen generate
open LAMQChat.xcodeproj
```

## 注意

- 動作には iOS 18 以降、約9.5GBの空き容量と、ピーク約3.84GBのメモリを使うため比較的新しい iPhone / iPad が必要
- 署名なし .ipa はそのままでは実機にインストールできない（SideStore 等での再署名を想定）
