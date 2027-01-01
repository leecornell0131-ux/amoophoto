import Photos
import TidyKit
import UIKit

/// 지금 맨 앞에 떠 있는 화면.
@MainActor func frontController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    var front = scenes.compactMap(\.keyWindow).first?.rootViewController
    while let next = front?.presentedViewController, !next.isBeingDismissed { front = next }
    return front
}

/// 아이폰 공유 창으로 원본 파일을 보낸다. 임시 파일은 창이 닫히면 지운다.
@MainActor
enum Sharing {
    static func share(_ assets: [PHAsset]) async -> Bool {
        let folder = FileManager.default.temporaryDirectory.appending(path: "share-" + UUID().uuidString)
        let files = await export(assets, to: folder)
        guard !files.isEmpty, let front = frontController() else { clean(folder); return false }
        let sheet = UIActivityViewController(activityItems: files, applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, _, _, _ in clean(folder) }
        front.present(sheet, animated: true)
        return true
    }

    nonisolated private static func clean(_ folder: URL) { try? FileManager.default.removeItem(at: folder) }

    nonisolated private static func export(_ assets: [PHAsset], to folder: URL) async -> [URL] {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var files: [URL] = []
        for (i, asset) in assets.enumerated() {
            let all = PHAssetResource.assetResources(for: asset)
            // 아이폰에서 편집한 사진이면 편집한 모습을 보낸다.
            let wanted: [PHAssetResourceType] = asset.mediaType == .video ? [.fullSizeVideo, .video] : [.fullSizePhoto, .photo]
            guard let pick = wanted.lazy.compactMap({ type in all.first { $0.type == type } }).first else { continue }
            let first = all.first { $0.type == .photo || $0.type == .video } ?? pick
            let stem = (first.originalFilename as NSString).deletingPathExtension, ext = (pick.originalFilename as NSString).pathExtension
            var file = folder.appending(path: stem + "." + ext)
            if FileManager.default.fileExists(atPath: file.path) { file = folder.appending(path: "\(stem)-\(i + 1).\(ext)") }
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true
            do {
                try await PHAssetResourceManager.default().writeData(for: pick, toFile: file, options: options)
                files.append(file)
            } catch { continue }
        }
        return files
    }
}
