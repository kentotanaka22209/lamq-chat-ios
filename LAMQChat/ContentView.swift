import SwiftUI

/// モデルの状態に応じてダウンロード画面・ロード画面・チャット画面を切り替えるルートビュー
struct ContentView: View {
    @StateObject private var modelStore = ModelStore()
    @State private var engineState: EngineLoadState = .idle
    @State private var loadAttempt: Int = 0

    private enum EngineLoadState {
        case idle
        case loading
        case loaded(ChatViewModel)
        case failed(String)
    }

    /// モデルディレクトリと再試行回数を組み合わせてロード処理のトリガーにする
    private var loadTaskID: String {
        "\(modelStore.modelDirectory?.path ?? "none")-\(loadAttempt)"
    }

    var body: some View {
        Group {
            if modelStore.state == .ready {
                readyContent
            } else {
                DownloadView(modelStore: modelStore)
            }
        }
        .task(id: loadTaskID) {
            await loadEngineIfNeeded()
        }
    }

    @ViewBuilder
    private var readyContent: some View {
        switch engineState {
        case .idle, .loading:
            VStack(spacing: 16) {
                ProgressView()
                    .controlSize(.large)
                Text("モデルを読み込んでいます…")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            .padding(24)

        case .loaded(let viewModel):
            ChatView(viewModel: viewModel)

        case .failed(let message):
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(.red)

                Text("モデルの読み込みに失敗しました")
                    .font(.headline)

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button("再試行") {
                    loadAttempt += 1
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button("モデルを削除してやり直す", role: .destructive) {
                    engineState = .idle
                    modelStore.deleteModel()
                }
                .buttonStyle(.bordered)
            }
            .padding(24)
        }
    }

    /// モデルが準備完了状態のときに ChatEngine を非同期でロードする
    @MainActor
    private func loadEngineIfNeeded() async {
        guard modelStore.state == .ready, let directory = modelStore.modelDirectory else {
            engineState = .idle
            return
        }

        engineState = .loading

        do {
            let engine = try await ChatEngine(modelDirectory: directory)
            try Task.checkCancellation()
            let viewModel = ChatViewModel(engine: engine)
            engineState = .loaded(viewModel)
        } catch is CancellationError {
            // キャンセル時は状態を維持する
        } catch {
            engineState = .failed(error.localizedDescription)
        }
    }
}
