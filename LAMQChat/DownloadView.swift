import SwiftUI

/// 選択中のモデルが未ダウンロードのときに表示するダウンロード画面
struct DownloadView: View {
    @ObservedObject var modelStore: ModelStore
    @Binding var selectedModel: ModelKind

    private var currentStatus: ModelStore.ModelStatus {
        modelStore.status(for: selectedModel)
    }

    private var otherModels: [ModelKind] {
        ModelKind.allCases.filter { $0 != selectedModel }
    }

    var body: some View {
        VStack(spacing: 24) {
            Picker("モデル", selection: $selectedModel) {
                ForEach(ModelKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }
            .pickerStyle(.segmented)

            Spacer()

            Image(systemName: "arrow.down.circle")
                .font(.system(size: 56))
                .foregroundStyle(Color.accentColor)

            VStack(spacing: 6) {
                Text("LAMQ Chat")
                    .font(.largeTitle)
                    .fontWeight(.bold)

                Text(selectedModel.subtitle)
                    .font(.headline)
                    .foregroundStyle(.primary)
            }

            Text(selectedModel.downloadDescription)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)

            statusSection
                .padding(.top, 8)

            Spacer()

            otherModelsSection
        }
        .padding(24)
    }

    @ViewBuilder
    private var statusSection: some View {
        switch currentStatus.state {
        case .notDownloaded:
            Button {
                modelStore.startDownload(for: selectedModel)
            } label: {
                Text("モデルをダウンロード")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

        case .downloading(let progress):
            VStack(spacing: 12) {
                ProgressView(value: progress, total: 1.0)
                    .progressViewStyle(.linear)

                HStack {
                    Text(String(format: "%.1f%%", progress * 100))
                        .font(.headline)
                        .monospacedDigit()
                    Spacer()
                    if currentStatus.totalBytes > 0 {
                        Text("\(formatMB(currentStatus.downloadedBytes)) / \(formatMB(currentStatus.totalBytes))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    } else {
                        Text("ファイル一覧を取得中…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                if !currentStatus.currentFileName.isEmpty {
                    Text(currentStatus.currentFileName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

        case .verifying:
            VStack(spacing: 12) {
                ProgressView()
                Text("ダウンロードしたファイルを検証しています…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

        case .failed(let message):
            VStack(spacing: 16) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.red.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 10))

                Button {
                    modelStore.startDownload(for: selectedModel)
                } label: {
                    Text("再試行")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }

        case .ready:
            VStack(spacing: 12) {
                ProgressView()
                Text("モデルの準備が完了しました")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// 他のモデルの状態を小さく表示し、切り替えられるセクション
    private var otherModelsSection: some View {
        VStack(spacing: 8) {
            ForEach(otherModels) { other in
                let otherState = modelStore.state(for: other)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(other.subtitle)
                            .font(.caption)
                            .fontWeight(.medium)
                            .foregroundStyle(.primary)

                        Text(shortStatusText(for: otherState))
                            .font(.caption2)
                            .foregroundStyle(otherState == .ready ? Color.green : Color.secondary)
                    }

                    Spacer()

                    Button("切り替え") {
                        selectedModel = other
                    }
                    .font(.caption)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func shortStatusText(for state: ModelStore.State) -> String {
        switch state {
        case .notDownloaded:
            return "未ダウンロード"
        case .downloading(let progress):
            return String(format: "ダウンロード中 %.0f%%", progress * 100)
        case .verifying:
            return "検証中…"
        case .ready:
            return "ダウンロード済み（すぐに使えます）"
        case .failed:
            return "ダウンロード失敗"
        }
    }

    /// バイト数を MB 単位の文字列に整形する
    private func formatMB(_ bytes: Int64) -> String {
        let megabytes = Double(bytes) / 1_048_576.0
        return String(format: "%.1f MB", megabytes)
    }
}
