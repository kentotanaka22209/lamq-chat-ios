import SwiftUI

/// モデル未ダウンロード時に表示するダウンロード画面
struct DownloadView: View {
    @ObservedObject var modelStore: ModelStore

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "arrow.down.circle")
                .font(.system(size: 56))
                .foregroundStyle(Color.accentColor)

            Text("LAMQ Chat")
                .font(.largeTitle)
                .fontWeight(.bold)

            Text("Inkling-2-Mini（26.4B MoE）を端末上で動かします。モデルのダウンロードに約9.5GB必要です。Wi-Fi推奨。")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)

            statusSection
                .padding(.top, 8)

            Spacer()
        }
        .padding(24)
    }

    @ViewBuilder
    private var statusSection: some View {
        switch modelStore.state {
        case .notDownloaded:
            Button {
                modelStore.startDownload()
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
                    if modelStore.totalBytes > 0 {
                        Text("\(formatMB(modelStore.downloadedBytes)) / \(formatMB(modelStore.totalBytes))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    } else {
                        Text("ファイル一覧を取得中…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                if !modelStore.currentFileName.isEmpty {
                    Text(modelStore.currentFileName)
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
                    modelStore.startDownload()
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

    /// バイト数を MB 単位の文字列に整形する
    private func formatMB(_ bytes: Int64) -> String {
        let megabytes = Double(bytes) / 1_048_576.0
        return String(format: "%.1f MB", megabytes)
    }
}
