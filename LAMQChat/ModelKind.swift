import Foundation

/// アプリで切り替え可能な推論モデルの種別
enum ModelKind: String, CaseIterable, Identifiable {
    case inkling
    case nanbeige

    var id: String { rawValue }

    /// セグメントコントロール等に表示する短い名前
    var displayName: String {
        switch self {
        case .inkling:
            return "Inkling"
        case .nanbeige:
            return "Nanbeige"
        }
    }

    /// モデル名と容量目安のサブタイトル
    var subtitle: String {
        switch self {
        case .inkling:
            return "Inkling-2-Mini 約9.5GB"
        case .nanbeige:
            return "Nanbeige4.3-3B 約3.2GB"
        }
    }

    /// ダウンロード画面に表示する説明文
    var downloadDescription: String {
        switch self {
        case .inkling:
            return "Inkling-2-Mini（26.4B MoE）を端末上で動かします。モデルのダウンロードに約9.5GB必要です。Wi-Fi推奨。"
        case .nanbeige:
            return "Nanbeige4.3-3B（MLX 4bit）を端末上で動かします。モデルのダウンロードに約3.2GB必要です。Wi-Fi推奨。"
        }
    }

    /// Hugging Face のリポジトリ ID
    var huggingFaceRepoID: String {
        switch self {
        case .inkling:
            return "shinmegamiboson/Inkling-2-Mini-LookAtMyQuant-3.9-5.6GB"
        case .nanbeige:
            return "barozp/Nanbeige4.3-3B-MLX-4bit"
        }
    }

    /// Hugging Face モデルファイル一覧取得 API URL
    var apiURLString: String {
        "https://huggingface.co/api/models/\(huggingFaceRepoID)?blobs=true"
    }

    /// Hugging Face 実ファイル取得のベース URL
    var resolveBaseURLString: String {
        "https://huggingface.co/\(huggingFaceRepoID)/resolve/main/"
    }

    /// Application Support/LAMQChat/Model 配下の保存先フォルダ名
    var folderName: String {
        switch self {
        case .inkling:
            return "Inkling"
        case .nanbeige:
            return "Nanbeige"
        }
    }
}
