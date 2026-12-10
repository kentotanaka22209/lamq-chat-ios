import SwiftUI

/// モデルの状態に応じてダウンロード画面・ロード画面・チャット画面を切り替えるルートビュー
struct ContentView: View {
    @StateObject private var modelStore = ModelStore()
    @StateObject private var viewModel = ChatViewModel()
    @State private var loadAttempt: Int = 0

    /// 選択モデル・準備完了状態・ディレクトリ・再試行回数を組み合わせてロード処理のトリガーにする
    private var loadTaskID: String {
        let model = viewModel.selectedModel
        let isReady = modelStore.state(for: model) == .ready
        let dirPath = modelStore.modelDirectory(for: model)?.path ?? "none"
        return "\(model.rawValue)-\(isReady)-\(dirPath)-\(loadAttempt)"
    }

    var body: some View {
        Group {
            if modelStore.state(for: viewModel.selectedModel) == .ready {
                readyContent
            } else {
                DownloadView(
                    modelStore: modelStore,
                    selectedModel: $viewModel.selectedModel
                )
            }
        }
        .task(id: loadTaskID) {
            await loadEngineIfNeeded()
        }
    }

    @ViewBuilder
    private var readyContent: some View {
        switch viewModel.engineState {
        case .loaded(let loadedModel) where loadedModel == viewModel.selectedModel:
            ChatView(viewModel: viewModel)

        case .failed(let failedModel, let message) where failedModel == viewModel.selectedModel:
            VStack(spacing: 16) {
                Picker("モデル", selection: $viewModel.selectedModel) {
                    ForEach(ModelKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .pickerStyle(.segmented)

                Spacer()

                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(.red)

                Text("モデルの読み込みに失敗しました")
                    .font(.headline)

                Text(viewModel.selectedModel.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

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
                    let target = viewModel.selectedModel
                    viewModel.unloadEngine()
                    modelStore.deleteModel(target)
                }
                .buttonStyle(.bordered)

                Spacer()
            }
            .padding(24)

        default:
            VStack(spacing: 16) {
                ProgressView()
                    .controlSize(.large)
                Text("モデルを読み込んでいます…")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text(viewModel.selectedModel.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
        }
    }

    /// 選択モデルが準備完了状態のときに推論エンジンを非同期でロードする
    @MainActor
    private func loadEngineIfNeeded() async {
        let targetModel = viewModel.selectedModel
        guard modelStore.state(for: targetModel) == .ready,
              let directory = modelStore.modelDirectory(for: targetModel) else {
            viewModel.unloadEngine()
            return
        }

        await viewModel.loadEngine(for: targetModel, modelDirectory: directory)
    }
}
