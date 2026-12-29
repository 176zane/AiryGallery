//
//  AssetImageLoader.swift
//  litegallery
//
//  PHAsset 图片加载封装：缩略图 / 大图请求 + 轻量内存缓存，供各页面 UI 复用。
//

import UIKit
import Photos
import AVFoundation
import SwifterKnife

final class AssetImageLoader {

    static let shared = AssetImageLoader()

    private let manager = PHCachingImageManager()
    private let thumbCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 500
        return c
    }()

    private init() {}

    /// 按 localIdentifier 取回 PHAsset
    func asset(for identifier: String) -> PHAsset? {
        PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject
    }

    /// 请求缩略图（带缓存）。回调在主线程执行，返回 requestID 用于取消。
    /// 缓存没命中时要在当前线程查一次 PHAsset。列表里已经拿到 PHAsset 的，改用下面按 asset 取的版本。
    @discardableResult
    func requestThumbnail(for identifier: String,
                          targetSize: CGSize,
                          completion: @escaping (UIImage?) -> Void) -> PHImageRequestID? {
        if let cached = thumbCache.object(forKey: Self.thumbKey(identifier, targetSize)) {
            completion(cached)
            return nil
        }
        guard let asset = asset(for: identifier) else {
            completion(nil)
            return nil
        }
        return requestThumbnail(for: asset, targetSize: targetSize, completion: completion)
    }

    /// 按已经取到的 PHAsset 请求缩略图，不再查相册数据库。大列表的格子用这个，主线程才不会逐张卡一下。
    @discardableResult
    func requestThumbnail(for asset: PHAsset,
                          targetSize: CGSize,
                          completion: @escaping (UIImage?) -> Void) -> PHImageRequestID? {
        let cacheKey = Self.thumbKey(asset.localIdentifier, targetSize)
        if let cached = thumbCache.object(forKey: cacheKey) {
            completion(cached)
            return nil
        }
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        let scale = UIScreen.main.scale
        let scaled = CGSize(width: targetSize.width * scale, height: targetSize.height * scale)
        return manager.requestImage(for: asset, targetSize: scaled,
                                    contentMode: .aspectFill, options: options) { [weak self] image, info in
            DispatchQueue.main.async {
                if let image = image {
                    // 仅缓存高清结果，避免缓存降级的模糊图
                    let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                    if !isDegraded { self?.thumbCache.setObject(image, forKey: cacheKey) }
                    completion(image)
                } else {
                    completion(nil)
                }
            }
        }
    }

    private static func thumbKey(_ identifier: String, _ size: CGSize) -> NSString {
        "\(identifier)-\(Int(size.width))x\(Int(size.height))" as NSString
    }

    /// 只要一次非降级原图，给涂鸦页当底图。失败、取消或不是照片时回调 nil。
    func requestOriginalImage(for identifier: String, completion: @escaping (UIImage?) -> Void) {
        guard let asset = asset(for: identifier), asset.mediaType == .image else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        var finished = false
        manager.requestImage(
            for: asset,
            targetSize: PHImageManagerMaximumSize,
            contentMode: .aspectFit,
            options: options
        ) { image, info in
            DispatchQueue.main.async {
                if finished { return }
                let cancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                let failed = info?[PHImageErrorKey] != nil
                if cancelled || failed {
                    finished = true
                    completion(nil)
                    return
                }
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if degraded { return }
                finished = true
                completion(image)
            }
        }
    }

    /// 请求详情页大图（不缓存）。不传尺寸时按屏幕像素取，详情页不能缩放，再大也看不出区别。
    /// 不能取原始尺寸：4800 万像素一张解码就接近 200MB，翻页或删除后重载几页就会被系统杀掉。
    @discardableResult
    func requestFullImage(for asset: PHAsset,
                          targetSize: CGSize? = nil,
                          completion: @escaping (UIImage?) -> Void) -> PHImageRequestID {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        let size = targetSize ?? Self.screenPixelSize
        return manager.requestImage(for: asset, targetSize: size,
                                    contentMode: .aspectFit, options: options) { image, _ in
            DispatchQueue.main.async { completion(image) }
        }
    }

    /// 屏幕长边对应的正方形像素尺寸。aspectFit 下横图竖图都能铺满屏幕。
    private static var screenPixelSize: CGSize {
        let bounds = UIScreen.main.bounds
        let side = max(bounds.width, bounds.height) * UIScreen.main.scale
        return CGSize(width: side, height: side)
    }

    func cancel(_ requestID: PHImageRequestID?) {
        guard let id = requestID else { return }
        manager.cancelImageRequest(id)
    }

    /// 请求视频 AVAsset（详情页播放用），回调在主线程。
    /// 返回请求号，卡片滑走时要用 `cancel` 取消，否则视频多了新请求会排在一堆旧请求（甚至 iCloud 下载）后面。
    /// 失败或被取消时回调 nil。
    @discardableResult
    func requestAVAsset(for asset: PHAsset, completion: @escaping (AVAsset?) -> Void) -> PHImageRequestID {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        return manager.requestAVAsset(forVideo: asset, options: options) { avAsset, _, info in
            let cancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            if let error = info?[PHImageErrorKey] as? Error, !cancelled {
                print("[AssetImageLoader] 视频资源读取失败 \(asset.localIdentifier): \(error.localizedDescription)")
            }
            DispatchQueue.main.async { completion(cancelled ? nil : avAsset) }
        }
    }
}
