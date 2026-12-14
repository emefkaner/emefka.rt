import Foundation
import Photos
import PhotosUI
import UIKit
import AVFoundation

enum Access {
    case notDetermined, denied, limited, full
}

/// Zugriff auf die Fotomediathek ueber PhotoKit.
final class Library: @unchecked Sendable {
    static let shared = Library()

    private let manager = PHCachingImageManager()
    private let thumbCache = NSCache<NSString, UIImage>()

    private init() {
        thumbCache.countLimit = 600
    }

    // MARK: Zugriff

    var access: Access { Self.map(PHPhotoLibrary.authorizationStatus(for: .readWrite)) }

    static func map(_ s: PHAuthorizationStatus) -> Access {
        switch s {
        case .authorized: return .full
        case .limited: return .limited
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    func requestAccess() async -> Access {
        Self.map(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
    }

    // MARK: Auflisten

    func fetchAll() -> (items: [MediaItem], assets: [String: PHAsset]) {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opts.predicate = NSPredicate(format: "mediaType == %d || mediaType == %d",
                                     PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        let result = PHAsset.fetchAssets(with: opts)
        var items: [MediaItem] = []
        items.reserveCapacity(result.count)
        var assets: [String: PHAsset] = [:]
        assets.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            let date = asset.creationDate ?? asset.modificationDate ?? Date()
            items.append(MediaItem(
                id: asset.localIdentifier,
                date: date,
                isVideo: asset.mediaType == .video,
                duration: asset.duration,
                isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                isScreenRecording: asset.mediaSubtypes.contains(.videoScreenRecording),
                isBurst: asset.representsBurst,
                isFavorite: asset.isFavorite,
                width: asset.pixelWidth,
                height: asset.pixelHeight,
                monthKey: Day.monthKey(date),
                dayKey: Day.key(date)
            ))
            assets[asset.localIdentifier] = asset
        }
        return (items, assets)
    }

    /// Dateigroesse aller Bestandteile, auch des Videos eines Live Photos.
    func fileSize(_ asset: PHAsset) -> Int64 {
        var total: Int64 = 0
        for r in PHAssetResource.assetResources(for: asset)
        where r.type == .photo || r.type == .video || r.type == .pairedVideo || r.type == .fullSizePhoto {
            total += (r.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0
        }
        return total
    }

    // MARK: Bilder und Videos

    /// Liefert ein Bild genau einmal (keine Zwischenstufen).
    func image(_ asset: PHAsset, side: CGFloat, fill: Bool) async -> UIImage? {
        let key = "\(asset.localIdentifier)|\(Int(side))|\(fill)" as NSString
        if let hit = thumbCache.object(forKey: key) { return hit }
        let opts = PHImageRequestOptions()
        opts.deliveryMode = .highQualityFormat
        opts.resizeMode = .fast
        opts.isNetworkAccessAllowed = true
        opts.isSynchronous = false
        let image: UIImage? = await withCheckedContinuation { cont in
            manager.requestImage(for: asset,
                                 targetSize: CGSize(width: side, height: side),
                                 contentMode: fill ? .aspectFill : .aspectFit,
                                 options: opts) { img, _ in
                cont.resume(returning: img)
            }
        }
        if let image, side <= 600 { thumbCache.setObject(image, forKey: key) }
        return image
    }

    func playerItem(_ asset: PHAsset) async -> AVPlayerItem? {
        let opts = PHVideoRequestOptions()
        opts.isNetworkAccessAllowed = true
        opts.deliveryMode = .automatic
        return await withCheckedContinuation { cont in
            manager.requestPlayerItem(forVideo: asset, options: opts) { item, _ in
                cont.resume(returning: item)
            }
        }
    }

    /// Fingerabdruck fuer die Suche nach aehnlichen Fotos.
    func hash(_ asset: PHAsset) async -> DHash? {
        let opts = PHImageRequestOptions()
        opts.deliveryMode = .fastFormat
        opts.resizeMode = .fast
        opts.isNetworkAccessAllowed = false
        let image: UIImage? = await withCheckedContinuation { cont in
            manager.requestImage(for: asset, targetSize: CGSize(width: 64, height: 64),
                                 contentMode: .aspectFill, options: opts) { img, _ in
                cont.resume(returning: img)
            }
        }
        guard let cg = image?.cgImage else { return nil }
        var px = [UInt8](repeating: 0, count: 81)
        let ok: Bool = px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: 9, height: 9, bitsPerComponent: 8,
                                      bytesPerRow: 9, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 9, height: 9))
            return true
        }
        guard ok else { return nil }
        var h: UInt64 = 0
        var v: UInt64 = 0
        for y in 0..<8 {
            for x in 0..<8 {
                let bit = UInt64(1) << UInt64(y * 8 + x)
                if px[y * 9 + x] > px[y * 9 + x + 1] { h |= bit }
                if px[y * 9 + x] > px[(y + 1) * 9 + x] { v |= bit }
            }
        }
        return DHash(h: h, v: v)
    }

    // MARK: Aendern

    /// iOS fragt selbst nach. Geloeschtes liegt 30 Tage unter "Zuletzt geloescht".
    func delete(_ ids: [String]) async throws {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        guard assets.count > 0 else { return }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets)
        }
    }

    func setFavorite(_ ids: [String], _ value: Bool) async {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        guard assets.count > 0 else { return }
        try? await PHPhotoLibrary.shared().performChanges {
            assets.enumerateObjects { asset, _, _ in
                PHAssetChangeRequest(for: asset).isFavorite = value
            }
        }
    }

    @MainActor
    func presentLimitedPicker() {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard var vc = scene?.keyWindow?.rootViewController else { return }
        while let presented = vc.presentedViewController { vc = presented }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: vc)
    }
}

/// Meldet Aenderungen der Fotomediathek an die App.
final class LibraryWatcher: NSObject, PHPhotoLibraryChangeObserver, @unchecked Sendable {
    private let onChange: @Sendable () -> Void

    init(_ onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
        super.init()
        PHPhotoLibrary.shared().register(self)
    }

    deinit { PHPhotoLibrary.shared().unregisterChangeObserver(self) }

    func photoLibraryDidChange(_ changeInstance: PHChange) { onChange() }
}
