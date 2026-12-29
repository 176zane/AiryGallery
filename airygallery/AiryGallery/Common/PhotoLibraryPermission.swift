//
//  PhotoLibraryPermission.swift
//  litegallery
//
//  相册权限的集中管理：查询、请求、跳转系统设置；
//  以及 PhotoKit 资源集合变更监听（Limited 选图 / 增删照片后触发全量重扫）。
//

import UIKit
import Photos

enum PhotoLibraryPermission {

    /// 当前是否已获得读取权限（含 limited 受限访问）
    static var isAuthorized: Bool {
        switch currentStatus {
        case .authorized, .limited:
            return true
        default:
            return false
        }
    }

    /// 是否为有限访问
    static var isLimited: Bool {
        currentStatus == .limited
    }

    /// 当前授权状态（读写级别）
    static var currentStatus: PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    /// 请求相册权限，结果回主线程回调。
    /// 监听要在系统选图界面出现之前注册，否则「限制访问」选完照片时收不到变更，扫描也不会开始。
    static func request(_ completion: @escaping (Bool) -> Void) {
        PhotoLibraryMonitor.shared.start()
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
            let granted = (status == .authorized || status == .limited)
            DispatchQueue.main.async {
                if !granted {
                    PhotoLibraryMonitor.shared.stop()
                }
                completion(granted)
            }
        }
    }

    /// 跳转到系统设置中本 App 的权限页面
    static func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString),
              UIApplication.shared.canOpenURL(url) else { return }
        UIApplication.shared.open(url)
    }

    /// App 启动时若已授权，补注册变更监听
    static func startMonitoringIfAuthorized() {
        guard isAuthorized else { return }
        PhotoLibraryMonitor.shared.start()
    }
}

// MARK: - 相册资源集合监听

/// 通过 `PHPhotoLibraryChangeObserver` 监听可访问照片集合变化。
///
/// Limited Access 下「选图完成」有时不会以 insertedObjects 形式出现在 changeDetails 里，
/// 因此以「可读资源 id 集合是否变化」为准，而不是只看 incremental inserts。
final class PhotoLibraryMonitor: NSObject, PHPhotoLibraryChangeObserver {

    static let shared = PhotoLibraryMonitor()

    /// 基准和变更都在这条串行队列上处理。
    /// 建基准要把整个相册枚举一遍，照片多时要好几秒，放在主线程上启动后首页会一直卡。
    /// 串行队列保证变更回调一定排在基准之后，不会拿空基准去比。
    private let queue = DispatchQueue(label: "airygallery.photo-library-monitor", qos: .utility)

    /// 只在主线程读写。
    private var started = false
    // 下面这些只在 queue 上读写。
    /// 用于 diff 的基准 fetch
    private var assetFetchResult: PHFetchResult<PHAsset>?
    /// 上一轮可读资源 id，用于判断集合是否真的变了（忽略纯收藏等属性变更）
    private var lastAccessibleIds = Set<String>()
    /// 合并短时间内的多次变更回调
    private var pendingNotify: DispatchWorkItem?
    /// 在此时间之前只更新基准、不广播（app 内写相册，如分享页 Save）
    private var suppressNotifyUntil: Date?

    private override init() {
        super.init()
    }

    /// 在主线程调用。注册马上完成，限制访问的选图界面出现之前就能收到变更；基准在后台建。
    func start() {
        guard !started else { return }
        started = true
        // 只在第一次记下基准。授权回调里再刷一次会把「刚选完的照片」算成没变化。
        queue.async { [weak self] in
            self?.refreshFetchResult()
        }
        PHPhotoLibrary.shared().register(self)
    }

    func stop() {
        guard started else { return }
        started = false
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
        queue.async { [weak self] in
            guard let self else { return }
            self.pendingNotify?.cancel()
            self.pendingNotify = nil
            self.suppressNotifyUntil = nil
            self.assetFetchResult = nil
            self.lastAccessibleIds = []
        }
    }

    /// app 内主动写入相册时调用：仍同步可读集合基准，但不发 `photoLibraryDidChange`
    /// 要在写相册之前调用。排进串行队列后，一定先于这次写入的变更回调生效。
    /// - Parameter duration: 抑制窗口，需覆盖 PhotoKit 异步回调与合并延迟
    func suppressNotifications(for duration: TimeInterval = 2.0) {
        let until = Date().addingTimeInterval(max(0, duration))
        queue.async { [weak self] in
            guard let self else { return }
            if let current = self.suppressNotifyUntil {
                self.suppressNotifyUntil = max(current, until)
            } else {
                self.suppressNotifyUntil = until
            }
            self.pendingNotify?.cancel()
            self.pendingNotify = nil
        }
    }

    /// 重新拉取当前可读资源，并更新 id 快照
    private func refreshFetchResult() {
        let opts = PHFetchOptions()
        opts.includeHiddenAssets = false
        let result = PHAsset.fetchAssets(with: opts)
        assetFetchResult = result
        lastAccessibleIds = Self.identifiers(in: result)
        #if DEBUG
        print("[PhotoMonitor] baseline refreshed: \(result.count) accessible assets")
        #endif
    }

    /// PhotoKit 在自己的后台线程回调。转到串行队列上，和建基准排在一起。
    func photoLibraryDidChange(_ changeInstance: PHChange) {
        queue.async { [weak self] in
            self?.handleChange(changeInstance)
        }
    }

    private func handleChange(_ changeInstance: PHChange) {
        // 基准为空只会出现在 stop 之后，此时排在队列里的回调直接丢掉。
        guard assetFetchResult != nil else { return }
        let previousIds = lastAccessibleIds

        if let before = assetFetchResult,
           let details = changeInstance.changeDetails(for: before) {
            // 优先用 PhotoKit 提供的变更后结果，保持观察连续性
            assetFetchResult = details.fetchResultAfterChanges
            lastAccessibleIds = Self.identifiers(in: details.fetchResultAfterChanges)
        } else {
            // Limited 选图等场景下 changeDetails 可能为 nil：直接重拉
            refreshFetchResult()
        }

        #if DEBUG
        print("[PhotoMonitor] library change: \(previousIds.count) -> \(lastAccessibleIds.count) accessible assets")
        #endif
        // 仅当可读资源成员集合变化时才广播（收藏心形等属性变更不触发）
        guard lastAccessibleIds != previousIds else { return }

        // app 内写相册（分享保存等）：基准已更新，跳过广播，避免食物页重扫
        if let until = suppressNotifyUntil, Date() < until {
            #if DEBUG
            print("[PhotoMonitor] suppress notify (app-initiated write)")
            #endif
            return
        }
        suppressNotifyUntil = nil

        let inserted = lastAccessibleIds.subtracting(previousIds)
        let removed = previousIds.subtracting(lastAccessibleIds)
        // 系统截屏会写入相册；纯截图增删不广播，避免食物页误触发重扫
        if Self.areAllScreenshots(inserted), Self.areAllScreenshots(removed) {
            #if DEBUG
            print("[PhotoMonitor] ignore screenshot-only change +\(inserted.count) -\(removed.count)")
            #endif
            return
        }
        scheduleNotify()
    }

    /// 给定 id 是否全部为系统截图；空集合视为 true；已删除取不到资源时返回 false（保守广播）
    private static func areAllScreenshots(_ ids: Set<String>) -> Bool {
        guard !ids.isEmpty else { return true }
        let result = PHAsset.fetchAssets(withLocalIdentifiers: Array(ids), options: nil)
        guard result.count == ids.count else { return false }
        var allScreenshots = true
        result.enumerateObjects { asset, _, stop in
            if !asset.mediaSubtypes.contains(.photoScreenshot) {
                allScreenshots = false
                stop.pointee = true
            }
        }
        return allScreenshots
    }

    /// 延迟广播，给 Limited 选图落库留一点时间
    private func scheduleNotify() {
        pendingNotify?.cancel()
        let work = DispatchWorkItem {
            NotificationCenter.default.post(name: .photoLibraryDidChange, object: nil)
        }
        pendingNotify = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private static func identifiers(in result: PHFetchResult<PHAsset>) -> Set<String> {
        var ids = Set<String>()
        ids.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            ids.insert(asset.localIdentifier)
        }
        return ids
    }
}

extension Notification.Name {
    /// 相册可访问资源集合发生变化，各模块应按 PhotoKit 现况重新全量扫描
    static let photoLibraryDidChange = Notification.Name("photoLibraryDidChange")
    /// app 内改了某张的收藏状态。上面的相册监听只看资源集合，收不到这种变化，年鉴靠它知道要重查。
    static let assetFavoriteDidChange = Notification.Name("assetFavoriteDidChange")
}
