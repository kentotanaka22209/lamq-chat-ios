import Combine
import Foundation

/// モデルファイルのダウンロードとローカル保存状態を管理するストア
@MainActor
final class ModelStore: ObservableObject {
    /// モデルの準備状態
    enum State: Equatable {
        case notDownloaded
        case downloading(Double)
        case verifying
        case ready
        case failed(String)
    }

    @Published var state: State = .notDownloaded
    /// ダウンロード済みの総バイト数
    @Published var downloadedBytes: Int64 = 0
    /// 全モデルファイルの総バイト数
    @Published var totalBytes: Int64 = 0
    /// ダウンロード完了後のモデル格納ディレクトリ
    @Published var modelDirectory: URL?
    /// 現在ダウンロード中のファイル名
    @Published var currentFileName: String = ""

    private static let apiURLString =
        "https://huggingface.co/api/models/shinmegamiboson/Inkling-2-Mini-LookAtMyQuant-3.9-5.6GB?blobs=true"
    private static let resolveBaseURLString =
        "https://huggingface.co/shinmegamiboson/Inkling-2-Mini-LookAtMyQuant-3.9-5.6GB/resolve/main/"
    private static let excludedFiles: Set<String> = [".gitattributes", "README.md"]

    private var downloadTask: Task<Void, Never>?

    init() {
        checkExistingModel()
    }

    /// 起動時に既存のモデルファイルを確認し、すべて揃っていれば `.ready` にする
    func checkExistingModel() {
        guard let paths = try? storagePaths() else {
            state = .notDownloaded
            modelDirectory = nil
            return
        }

        guard let manifestData = try? Data(contentsOf: paths.manifestURL),
              let entries = try? JSONDecoder().decode([ManifestEntry].self, from: manifestData),
              !entries.isEmpty else {
            state = .notDownloaded
            modelDirectory = nil
            return
        }

        // マニフェストに記載されたすべてのファイルが存在し、サイズが一致するか確認する
        for entry in entries {
            guard let destURL = try? destinationURL(for: entry.rfilename, in: paths.modelDir),
                  isFileComplete(entry: entry, at: destURL) else {
                state = .notDownloaded
                modelDirectory = nil
                return
            }
        }

        let total = entries.reduce(Int64(0)) { $0 + $1.size }
        totalBytes = total
        downloadedBytes = total
        modelDirectory = paths.modelDir
        state = .ready
    }

    /// モデルのダウンロードを開始する
    func startDownload() {
        if case .downloading = state { return }
        if case .verifying = state { return }

        downloadTask?.cancel()
        downloadTask = Task { [weak self] in
            await self?.performDownload()
        }
    }

    /// ローカルに保存されたモデルファイルとマニフェストを削除する
    func deleteModel() {
        downloadTask?.cancel()
        downloadTask = nil

        do {
            let paths = try storagePaths()
            let fileManager = FileManager.default
            if fileManager.fileExists(atPath: paths.modelDir.path) {
                try fileManager.removeItem(at: paths.modelDir)
            }
            if fileManager.fileExists(atPath: paths.manifestURL.path) {
                try fileManager.removeItem(at: paths.manifestURL)
            }
            modelDirectory = nil
            downloadedBytes = 0
            totalBytes = 0
            currentFileName = ""
            state = .notDownloaded
        } catch {
            state = .failed("モデルの削除に失敗しました: \(error.localizedDescription)")
        }
    }

    // MARK: - ダウンロード処理

    private func performDownload() async {
        state = .downloading(0)
        downloadedBytes = 0
        totalBytes = 0
        currentFileName = ""
        modelDirectory = nil

        do {
            let paths = try storagePaths()
            let fileManager = FileManager.default
            try fileManager.createDirectory(at: paths.modelDir, withIntermediateDirectories: true)

            // 1. Hugging Face API からファイル一覧とサイズを取得する
            guard let apiURL = URL(string: Self.apiURLString),
                  let resolveBaseURL = URL(string: Self.resolveBaseURLString) else {
                throw ModelStoreError.invalidURL
            }

            let (data, response) = try await URLSession.shared.data(from: apiURL)
            if let httpResponse = response as? HTTPURLResponse,
               !(200..<300).contains(httpResponse.statusCode) {
                throw ModelStoreError.httpError(statusCode: httpResponse.statusCode)
            }

            let modelInfo = try JSONDecoder().decode(HFModelInfo.self, from: data)
            let entries: [ManifestEntry] = modelInfo.siblings.compactMap { sibling in
                let name = sibling.rfilename.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, !Self.excludedFiles.contains(name) else {
                    return nil
                }
                return ManifestEntry(rfilename: name, size: sibling.expectedSize)
            }

            guard !entries.isEmpty else {
                throw ModelStoreError.emptyFileList
            }

            let total = entries.reduce(Int64(0)) { $0 + $1.size }
            totalBytes = total

            // 既にサイズ一致で存在するファイルのバイト数を先に集計する
            var completedBytes: Int64 = 0
            var pendingEntries: [(entry: ManifestEntry, destinationURL: URL)] = []

            for entry in entries {
                let destURL = try destinationURL(for: entry.rfilename, in: paths.modelDir)
                if isFileComplete(entry: entry, at: destURL) {
                    completedBytes += entry.size
                } else {
                    pendingEntries.append((entry, destURL))
                }
            }

            updateProgress(received: completedBytes, total: total)

            // 2. 不足ファイルを順番にダウンロードする
            for item in pendingEntries {
                try Task.checkCancellation()

                currentFileName = item.entry.rfilename
                let fileURL = resolveBaseURL.appendingPathComponent(item.entry.rfilename)
                let baseCompleted = completedBytes
                let expectedFileSize = item.entry.size

                let downloader = FileDownloader(destinationURL: item.destinationURL) { [weak self] written in
                    let clampedWritten = expectedFileSize > 0 ? min(written, expectedFileSize) : written
                    let currentTotal = baseCompleted + clampedWritten
                    Task { @MainActor [weak self] in
                        self?.updateProgress(received: currentTotal, total: total)
                    }
                }

                try await downloader.download(from: fileURL)

                let actualSize = localFileSize(at: item.destinationURL) ?? expectedFileSize
                completedBytes += expectedFileSize > 0 ? expectedFileSize : actualSize
                updateProgress(received: completedBytes, total: total)
            }

            // 3. 全ファイルの存在とサイズを検証する
            state = .verifying
            currentFileName = ""

            for entry in entries {
                try Task.checkCancellation()
                let destURL = try destinationURL(for: entry.rfilename, in: paths.modelDir)
                guard isFileComplete(entry: entry, at: destURL) else {
                    throw ModelStoreError.verificationFailed(entry.rfilename)
                }
            }

            // 検証通過後にマニフェストを保存して次回起動時に即座に確認できるようにする
            let manifestData = try JSONEncoder().encode(entries)
            try manifestData.write(to: paths.manifestURL, options: .atomic)

            downloadedBytes = total
            modelDirectory = paths.modelDir
            state = .ready
        } catch is CancellationError {
            currentFileName = ""
            state = .notDownloaded
        } catch let urlError as URLError where urlError.code == .cancelled {
            currentFileName = ""
            state = .notDownloaded
        } catch {
            currentFileName = ""
            state = .failed(error.localizedDescription)
        }
    }

    private func updateProgress(received: Int64, total: Int64) {
        let clampedReceived = total > 0 ? min(received, total) : received
        downloadedBytes = clampedReceived
        let fraction = total > 0 ? Double(clampedReceived) / Double(total) : 0
        state = .downloading(min(max(fraction, 0), 1))
    }

    // MARK: - ファイルシステム補助

    private struct StoragePaths {
        let baseDir: URL
        let modelDir: URL
        let manifestURL: URL
    }

    private func storagePaths() throws -> StoragePaths {
        let appSupport = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let baseDir = appSupport.appendingPathComponent("LAMQChat", isDirectory: true)
        let modelDir = baseDir.appendingPathComponent("Model", isDirectory: true)
        let manifestURL = baseDir.appendingPathComponent("manifest.json", isDirectory: false)
        return StoragePaths(baseDir: baseDir, modelDir: modelDir, manifestURL: manifestURL)
    }

    private func destinationURL(for rfilename: String, in modelDir: URL) throws -> URL {
        let normalizedBase = modelDir.standardizedFileURL.path
        let candidate = modelDir.appendingPathComponent(rfilename).standardizedFileURL
        guard candidate.path.hasPrefix(normalizedBase + "/") else {
            throw ModelStoreError.invalidFileName(rfilename)
        }
        return candidate
    }

    private func localFileSize(at url: URL) -> Int64? {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let sizeNumber = attributes[.size] as? NSNumber else {
            return nil
        }
        return sizeNumber.int64Value
    }

    private func isFileComplete(entry: ManifestEntry, at url: URL) -> Bool {
        guard let existingSize = localFileSize(at: url) else {
            return false
        }
        if entry.size > 0 {
            return existingSize == entry.size
        }
        return true
    }
}

// MARK: - 内部型定義

private struct HFModelInfo: Decodable {
    let siblings: [HFSibling]
}

private struct HFSibling: Decodable {
    struct LFSInfo: Decodable {
        let size: Int64?
    }

    let rfilename: String
    let size: Int64?
    let lfs: LFSInfo?

    var expectedSize: Int64 {
        size ?? lfs?.size ?? 0
    }
}

private struct ManifestEntry: Codable {
    let rfilename: String
    let size: Int64
}

private enum ModelStoreError: LocalizedError {
    case invalidURL
    case emptyFileList
    case invalidFileName(String)
    case httpError(statusCode: Int)
    case verificationFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "ダウンロードURLの作成に失敗しました。"
        case .emptyFileList:
            return "モデルファイルの一覧を取得できませんでした。"
        case .invalidFileName(let name):
            return "不正なファイル名が含まれています: \(name)"
        case .httpError(let statusCode):
            return "サーバーエラーが発生しました（HTTP \(statusCode)）。"
        case .verificationFailed(let name):
            return "ファイルの検証に失敗しました: \(name)"
        }
    }
}

/// 1ファイルずつ URLSessionDownloadTask でダウンロードし、保存先へ移動するヘルパー
private final class FileDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destinationURL: URL
    private let onProgress: @Sendable (Int64) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var moveError: Error?
    private var session: URLSession?
    private var activeTask: URLSessionDownloadTask?
    private var isCancelled = false
    private var lastProgressUpdate = Date.distantPast

    init(destinationURL: URL, onProgress: @escaping @Sendable (Int64) -> Void) {
        self.destinationURL = destinationURL
        self.onProgress = onProgress
        super.init()
    }

    func download(from url: URL) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.lock()
                if isCancelled {
                    lock.unlock()
                    continuation.resume(throwing: CancellationError())
                    return
                }

                self.continuation = continuation

                let config = URLSessionConfiguration.default
                config.timeoutIntervalForRequest = 60
                config.timeoutIntervalForResource = 3600

                let queue = OperationQueue()
                queue.maxConcurrentOperationCount = 1

                let session = URLSession(configuration: config, delegate: self, delegateQueue: queue)
                self.session = session

                let task = session.downloadTask(with: url)
                self.activeTask = task
                lock.unlock()

                task.resume()
            }
        } onCancel: {
            self.cancel()
        }
    }

    private func cancel() {
        lock.lock()
        isCancelled = true
        let task = activeTask
        lock.unlock()
        task?.cancel()
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let now = Date()
        if now.timeIntervalSince(lastProgressUpdate) >= 0.1 || totalBytesWritten == totalBytesExpectedToWrite {
            lastProgressUpdate = now
            onProgress(totalBytesWritten)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let httpResponse = downloadTask.response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            moveError = ModelStoreError.httpError(statusCode: httpResponse.statusCode)
            return
        }

        // 一時ファイルはこのコールバック終了後に削除されるため同期的に移動する
        let fileManager = FileManager.default
        do {
            let parentDir = destinationURL.deletingLastPathComponent()
            try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.removeItem(at: destinationURL)
            }
            try fileManager.moveItem(at: location, to: destinationURL)
        } catch {
            moveError = error
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        defer {
            session.finishTasksAndInvalidate()
            lock.lock()
            self.session = nil
            self.activeTask = nil
            lock.unlock()
        }

        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        let cancelled = self.isCancelled
        lock.unlock()

        guard let continuation else { return }

        if cancelled {
            continuation.resume(throwing: CancellationError())
        } else if let error {
            continuation.resume(throwing: error)
        } else if let moveError {
            continuation.resume(throwing: moveError)
        } else {
            continuation.resume(returning: ())
        }
    }
}
