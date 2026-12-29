//
//  CleanScanEngine.swift
//  AiryGallery
//
//  整个相册的本地清理分析（相似 / 重复 / 模糊照片、大视频、截图）。
//  分析逻辑参考 TripAlbum 的清理模块实现：
//   - 阶段 1（分类 + 元数据重复检测）串行完成；
//   - 之后并发执行：相似照片(pHash) / 模糊照片(清晰度) / 大视频(阈值) / 截图列表；
//   - 每个单元完成后立即写入中间快照并广播，UI 通过 1s 轮询实时展示；
//   - 所有识别均在设备本地完成，照片数据不上传云端。
//

import UIKit
import Photos
import AVFoundation

final class CleanScanEngine {

    static let shared = CleanScanEngine()

    /// 大视频阈值：文件大于 10MB 视为大视频（依据需求文档）
    static let largeVideoThreshold: Int64 = 10 * 1024 * 1024
    /// 模糊阈值，与 CleanBlurMeter.blurThreshold 相同
    static var blurryVarianceThreshold: Double { CleanBlurMeter.blurThreshold }

    private init() {
        // 不在这里读磁盘。第一次碰到 shared 往往在切 Tab 的主线程上，
        // 整份快照解码会把切换动画卡住。预热放到分析队列里做。
        // 不监听 photoLibraryDidChange：app 内删除走 applyDeletion 即时同步缓存；
        // 外部相册变化由用户回前台时 onAppActive 触发重分析。
    }

    /// 在分析队列上读上一轮快照，只把单张体积灌进缓存。读失败不影响本轮扫描。
    private func primeByteCacheIfNeeded() {
        stateLock.lock()
        if didPrimeByteCache {
            stateLock.unlock()
            return
        }
        didPrimeByteCache = true
        stateLock.unlock()
        guard let cached = CleanSnapshotStore.load() else { return }
        Self.primeByteSizeCache(from: cached)
    }

    /// 用磁盘快照里能稳定取到的单资源 byteSize 预热全局缓存
    private static func primeByteSizeCache(from snapshot: CleanSnapshot) {
        var map: [String: Int64] = [:]
        for g in snapshot.similarPhotos where g.representativeByteSize > 0 {
            map[g.representativeIdentifier] = g.representativeByteSize
        }
        for g in snapshot.duplicatePhotos where g.representativeByteSize > 0 {
            map[g.representativeIdentifier] = g.representativeByteSize
        }
        for b in snapshot.blurryPhotos where b.byteSize > 0 { map[b.identifier] = b.byteSize }
        for v in snapshot.largeVideos where v.byteSize > 0 { map[v.identifier] = v.byteSize }
        for s in snapshot.screenshots where s.byteSize > 0 { map[s.identifier] = s.byteSize }
        CleanByteCache.shared.merge(map)
    }

    // MARK: - 状态（线程安全）

    private let stateLock = NSLock()
    private var _snapshot: CleanSnapshot = .empty
    private var inFlight = false
    /// 分析进行中又收到「必须重跑」请求时挂起，本轮结束后立刻再扫
    private var pendingRestart = false
    private var pendingResetResults = true
    /// 被系统收藏的 identifier 集合（分类阶段填充，不持久化）
    private var _favoriteIdentifiers = Set<String>()
    /// 被用户编辑过的 identifier 集合（分类阶段填充，不持久化）
    private var _editedIdentifiers = Set<String>()
    /// 本轮已经写出最终结果的分类。结束且没有数据时，只这一张回到空文案。
    private var settledKinds = Set<CleanKind>()
    /// 字节缓存只从磁盘预热一次。失败就当没有缓存，扫描照常进行。
    private var didPrimeByteCache = false
    /// 本轮体积汇总还没写完时删掉的资源。最终合计会剔掉它们，避免用旧合计把删除结果盖回去。
    private var deletedDuringByteScan = Set<String>()

    var snapshot: CleanSnapshot {
        stateLock.lock(); defer { stateLock.unlock() }
        return _snapshot
    }

    var favoriteIdentifiers: Set<String> {
        stateLock.lock(); defer { stateLock.unlock() }
        return _favoriteIdentifiers
    }

    var editedIdentifiers: Set<String> {
        stateLock.lock(); defer { stateLock.unlock() }
        return _editedIdentifiers
    }

    var isAnalyzing: Bool {
        stateLock.lock(); defer { stateLock.unlock() }
        return inFlight
    }

    /// 整轮已经开始，且这一类的最终结果还没写完。
    /// 没数据的卡片都播加载动画；某一类自己拿到数据后由首页单独改展示。
    func isKindStillScanning(_ kind: CleanKind) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return inFlight && !settledKinds.contains(kind)
    }

    /// 这一类本轮最终结果是否已经写出。没扫过时为 false，首页初始不展示空文案。
    func isKindSettled(_ kind: CleanKind) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return settledKinds.contains(kind)
    }

    // MARK: - 即时删除同步

    /// 从当前快照立即剔除已删除资源，更新时间戳并广播。
    /// 删除后即时刷新首页与列表，全量重分析完成后由精确数据覆盖。
    /// - Parameters:
    ///   - identifiers: 已删除资源 localIdentifier
    ///   - removedPhotos / removedVideos / removedScreenshots: 删除前统计的媒体数量
    ///   - removedPhotoBytes / removedVideoBytes / removedScreenshotBytes: 删除前统计的占用字节，用于同步存储卡
    func applyDeletion(identifiers: Set<String>,
                       removedPhotos: Int = 0,
                       removedVideos: Int = 0,
                       removedScreenshots: Int = 0,
                       removedPhotoBytes: Int64 = 0,
                       removedVideoBytes: Int64 = 0,
                       removedScreenshotBytes: Int64 = 0) {
        guard !identifiers.isEmpty else { return }

        stateLock.lock()
        _snapshot.similarPhotos = _snapshot.similarPhotos.compactMap {
            Self.removingDeleted(identifiers, fromSimilarGroup: $0)
        }
        _snapshot.duplicatePhotos = _snapshot.duplicatePhotos.compactMap {
            Self.removingDeleted(identifiers, fromDuplicateGroup: $0)
        }
        _snapshot.blurryPhotos = _snapshot.blurryPhotos.filter { !identifiers.contains($0.identifier) }
        _snapshot.largeVideos = _snapshot.largeVideos.filter { !identifiers.contains($0.identifier) }
        _snapshot.screenshots = _snapshot.screenshots.filter { !identifiers.contains($0.identifier) }

        // 同步首页 Storage 概览。分类列表可能没收录这张图，不能靠列表长度反推。
        if removedPhotos > 0 {
            _snapshot.photoCount = max(0, _snapshot.photoCount - removedPhotos)
        }
        if removedVideos > 0 {
            _snapshot.videoCount = max(0, _snapshot.videoCount - removedVideos)
        }
        if removedScreenshots > 0 {
            _snapshot.screenshotCount = max(0, _snapshot.screenshotCount - removedScreenshots)
        }
        if removedPhotoBytes > 0 {
            _snapshot.photoBytes = max(0, _snapshot.photoBytes - removedPhotoBytes)
        }
        if removedVideoBytes > 0 {
            _snapshot.videoBytes = max(0, _snapshot.videoBytes - removedVideoBytes)
        }
        if removedScreenshotBytes > 0 {
            _snapshot.screenshotBytes = max(0, _snapshot.screenshotBytes - removedScreenshotBytes)
        }
        deletedDuringByteScan.formUnion(identifiers)
        _snapshot.totalAssets = _snapshot.photoCount + _snapshot.videoCount + _snapshot.screenshotCount
        _snapshot.lastUpdatedTimestamp = Date().timeIntervalSince1970

        // 收藏 / 已编辑保护集合也要剔除，避免详情页仍按「受保护」处理幽灵 id
        _favoriteIdentifiers.subtract(identifiers)
        _editedIdentifiers.subtract(identifiers)

        let snap = _snapshot
        stateLock.unlock()

        CleanSnapshotStore.save(snap)
        CleanByteCache.shared.remove(identifiers: identifiers)
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .cleanScanDidUpdate, object: nil)
        }
    }

    private static func removingDeleted(_ deleted: Set<String>,
                                        fromSimilarGroup group: SimilarCluster) -> SimilarCluster? {
        let kept = group.identifiers.filter { !deleted.contains($0) }
        guard kept.count >= 2 else { return nil }
        let ratio = Double(kept.count) / Double(group.identifiers.count)
        let newTotal = Int64(Double(group.totalByteSize) * ratio)
        let rep = kept.contains(group.representativeIdentifier) ? group.representativeIdentifier : kept[0]
        let newRepSize = (rep == group.representativeIdentifier)
            ? group.representativeByteSize
            : (newTotal / Int64(max(kept.count, 1)))
        let keptSet = Set(kept)
        let newDefault = group.defaultSelectedIdentifiers.filter { keptSet.contains($0) }
        return SimilarCluster(representativeIdentifier: rep, identifiers: kept,
                                 totalByteSize: newTotal, representativeByteSize: newRepSize,
                                 defaultSelectedIdentifiers: newDefault)
    }

    private static func removingDeleted(_ deleted: Set<String>,
                                        fromDuplicateGroup group: DuplicateCluster) -> DuplicateCluster? {
        let kept = group.identifiers.filter { !deleted.contains($0) }
        guard kept.count >= 2 else { return nil }
        let ratio = Double(kept.count) / Double(group.identifiers.count)
        let newTotal = Int64(Double(group.totalByteSize) * ratio)
        let rep = kept.contains(group.representativeIdentifier) ? group.representativeIdentifier : kept[0]
        let newRepSize = (rep == group.representativeIdentifier)
            ? group.representativeByteSize
            : (newTotal / Int64(max(kept.count, 1)))
        return DuplicateCluster(representativeIdentifier: rep, identifiers: kept,
                                   totalByteSize: newTotal, representativeByteSize: newRepSize)
    }

    // MARK: - 启动

    /// 启动一次完整分析。完成 / 阶段切换后广播 `.cleanScanDidUpdate`。
    /// - Parameter resetResults: 保留参数以兼容调用方。分类预览在启动时总会清空，
    ///   这样每张卡片都会先进入加载动画，再按自己拿到的数据单独切换展示。
    /// - Note: 若已在跑，会挂起一次重跑请求，本轮结束后按最新参数再扫（用于相册变更）。
    func start(resetResults: Bool = true) {
        stateLock.lock()
        if inFlight {
            pendingRestart = true
            pendingResetResults = resetResults
            stateLock.unlock()
            return
        }
        inFlight = true
        // 新一轮先清掉「已结束」标记，没数据的卡片会一起进入加载动画
        settledKinds.removeAll()
        _snapshot.isAnalyzing = true
        _snapshot.isCompleted = false
        _snapshot.processedAssets = 0
        // 无论是否从后台回来，都先清掉五类预览。没数据的卡片一起播加载动画。
        _snapshot.similarPhotos = []
        _snapshot.duplicatePhotos = []
        _snapshot.blurryPhotos = []
        _snapshot.largeVideos = []
        _snapshot.screenshots = []
        stateLock.unlock()
        broadcast()

        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.runFullAnalysis()
        }
    }

    // MARK: - 主流程（分类串行 + 分析并发）

    private func runFullAnalysis() {
        primeByteCacheIfNeeded()
        // 新一轮开始前清掉上一轮的删除记录。这一轮分类之后发生的删除会重新记进来。
        stateLock.lock()
        deletedDuringByteScan.removeAll()
        stateLock.unlock()
        // 重复检测包在分类阶段里，先清掉这一类的旧结果，避免加载动画下面还挂着上一轮图片
        updateSnapshot { $0.duplicatePhotos = [] }
        broadcast()

        // 设备存储概况（快速）
        let (total, used) = Self.deviceStorage()
        updateSnapshot { snap in
            snap.totalDeviceBytes = total
            snap.usedDeviceBytes = used
        }
        broadcast()

        // === 阶段 1：分类 + 元数据重复检测（串行）===
        let (screenshots, allPhotos, dupGroups, videos, favoriteIds, editedIds) = categorizeAllAssets()
        stateLock.lock()
        _favoriteIdentifiers = favoriteIds
        _editedIdentifiers = editedIds
        stateLock.unlock()
        let protectedIds = favoriteIds.union(editedIds)

        updateSnapshot { snap in
            snap.totalAssets = screenshots.count + allPhotos.count + videos.count
            snap.processedAssets = 0
            snap.photoCount = allPhotos.count
            snap.videoCount = videos.count
            snap.screenshotCount = screenshots.count
            // 这里只写重复结果。其他分类等自己的任务开始再清，避免一张卡片出结果时把其余卡片一起打回空态。
            snap.duplicatePhotos = dupGroups
        }
        settleKind(.duplicate)
        broadcast()
        // 重复检测在串行阶段已完成，通知分入口耗时埋点
        notifyCategoryFinished(.duplicate)

        // === 并发工作单元 ===
        let group = DispatchGroup()
        let workerQueue = DispatchQueue(label: "com.airygallery.cleanscan",
                                        qos: .utility, attributes: .concurrent)

        // A：相似 + 模糊照片—— 同一张照片只取一次图，两项判定共用，边算边推送
        group.enter()
        workerQueue.async { [self] in
            defer { group.leave() }
            updateSnapshot { snap in
                snap.similarPhotos = []
                snap.blurryPhotos = []
            }
            broadcast()
            let (simGroups, blurry) = analyzePhotoContent(
                allPhotos,
                protectedIds: protectedIds,
                onSimilarPartial: { [self] partial in
                    updateSnapshot { $0.similarPhotos = partial }
                    broadcast()
                },
                onBlurryPartial: { [self] partial in
                    updateSnapshot { $0.blurryPhotos = partial }
                    broadcast()
                }
            )
            updateSnapshot { snap in
                snap.similarPhotos = simGroups
                snap.blurryPhotos = blurry
                snap.processedAssets += allPhotos.count
            }
            settleKind(.similar)
            settleKind(.blurry)
            broadcast()
            notifyCategoryFinished(.similar)
            notifyCategoryFinished(.blurry)
        }

        // C：大视频（byteSize 阈值）—— 边算边推送，便于首页实时刷新
        group.enter()
        workerQueue.async { [self] in
            defer { group.leave() }
            updateSnapshot { $0.largeVideos = [] }
            broadcast()
            let large = analyzeLargeVideos(videos) { [self] partial in
                updateSnapshot { $0.largeVideos = partial }
                broadcast()
            }
            updateSnapshot { snap in
                snap.largeVideos = large
                snap.processedAssets += videos.count
            }
            settleKind(.largeVideo)
            broadcast()
            notifyCategoryFinished(.largeVideo)
        }

        // D：截图列表—— 边算边推送
        group.enter()
        workerQueue.async { [self] in
            defer { group.leave() }
            updateSnapshot { $0.screenshots = [] }
            broadcast()
            let list = buildScreenshotList(screenshots) { [self] partial in
                updateSnapshot { $0.screenshots = partial }
                broadcast()
            }
            updateSnapshot { snap in
                snap.screenshots = list
                snap.processedAssets += screenshots.count
            }
            settleKind(.screenshot)
            broadcast()
            notifyCategoryFinished(.screenshot)
        }

        // E：存储卡上的照片 / 视频 / 截图占用。
        // 全库读文件大小会拖慢取图，所以和图像分析并行，只在后台队列跑，算完再刷卡片。
        group.enter()
        workerQueue.async { [self] in
            defer { group.leave() }
            let photoMap = measureByteSizes(allPhotos)
            let videoMap = measureByteSizes(videos)
            let screenshotMap = measureByteSizes(screenshots)
            stateLock.lock()
            _snapshot.photoBytes = settledByteTotal(photoMap)
            _snapshot.videoBytes = settledByteTotal(videoMap)
            _snapshot.screenshotBytes = settledByteTotal(screenshotMap)
            _snapshot.mediaBytesReady = true
            _snapshot.lastUpdatedTimestamp = Date().timeIntervalSince1970
            stateLock.unlock()
            broadcast()
        }

        group.wait()

        // === 完成 ===
        updateSnapshot { snap in
            snap.isAnalyzing = false
            snap.isCompleted = true
            snap.lastUpdatedTimestamp = Date().timeIntervalSince1970
        }
        CleanSnapshotStore.save(snapshot)

        stateLock.lock()
        inFlight = false
        let shouldRestart = pendingRestart
        let restartReset = pendingResetResults
        pendingRestart = false
        stateLock.unlock()
        broadcast()

        // 本轮期间若又收到重跑请求（相册增减等），立刻再开一轮
        if shouldRestart {
            start(resetResults: restartReset)
        }
    }

    // MARK: - 阶段实现

    /// 一次拉全相册资源：分流到 screenshots / allPhotos / videos，
    /// 顺带按 creationDate 毫秒 + byteSize 生成元数据重复组，并收集收藏 / 已编辑集合。
    private func categorizeAllAssets() -> (
        screenshots: [PHAsset],
        allPhotos: [PHAsset],
        dupGroups: [DuplicateCluster],
        videos: [PHAsset],
        favoriteIds: Set<String>,
        editedIds: Set<String>
    ) {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(with: opts)

        var screenshots: [PHAsset] = []
        var videos: [PHAsset] = []
        var allPhotos: [PHAsset] = []
        var photoBuckets: [Int64: [PHAsset]] = [:]
        var favoriteIds = Set<String>()
        var editedIds = Set<String>()

        screenshots.reserveCapacity(result.count / 8)
        videos.reserveCapacity(result.count / 8)
        allPhotos.reserveCapacity(result.count)

        // 这里只分流和按拍摄时间分桶，不读文件大小。
        // 全库逐张 PHAssetResource 会堵在取图前面，和 liteGallery 一样把体积查询留到真正要用的地方。
        result.enumerateObjects { asset, _, _ in
            if asset.isFavorite { favoriteIds.insert(asset.localIdentifier) }
            if Self.assetHasUserEdits(asset) { editedIds.insert(asset.localIdentifier) }
            switch asset.mediaType {
            case .video:
                videos.append(asset)
            case .image:
                if asset.mediaSubtypes.contains(.photoScreenshot) {
                    screenshots.append(asset)
                } else {
                    allPhotos.append(asset)
                    if let date = asset.creationDate {
                        let key = Int64(date.timeIntervalSince1970 * 1000)
                        photoBuckets[key, default: []].append(asset)
                    }
                }
            default:
                break
            }
        }

        // 同日期桶内再按 byteSize 二次分组：生成日期与资源大小都相同才视为重复
        // 结果按创建时间倒序，一级页取尾部 / 头部都能对齐「最新」
        var dupGroups: [(date: Date, group: DuplicateCluster)] = []
        for (_, bucket) in photoBuckets where bucket.count >= 2 {
            var sizeBuckets: [Int64: [PHAsset]] = [:]
            for asset in bucket {
                let size = Self.resourceByteSize(for: asset)
                guard size > 0 else { continue }
                sizeBuckets[size, default: []].append(asset)
            }
            for (size, groupAssets) in sizeBuckets where groupAssets.count >= 2 {
                let total = size * Int64(groupAssets.count)
                let date = groupAssets[0].creationDate ?? Date(timeIntervalSince1970: 0)
                dupGroups.append((date, DuplicateCluster(
                    representativeIdentifier: groupAssets[0].localIdentifier,
                    identifiers: groupAssets.map { $0.localIdentifier },
                    totalByteSize: total,
                    representativeByteSize: size
                )))
            }
        }
        dupGroups.sort { $0.date > $1.date }

        return (screenshots, allPhotos, dupGroups.map(\.group), videos, favoriteIds, editedIds)
    }

    private static func assetHasUserEdits(_ asset: PHAsset) -> Bool {
        if #available(iOS 15, *) { return asset.hasAdjustments }
        return false
    }

    /// 相似照片（全库 pHash 分桶）+ 模糊照片（|Laplacian| 真方差 < 280）。
    ///
    /// 两项判定所需的像素完全同源，因此合成一条流水线：
    /// 每张照片只向 PhotoKit 取一次图，一次算出 pHash / 灰度直方图 / 模糊方差，
    /// 之后的分桶与二次校验全部读预存特征，不再回源解码。
    /// 特征提取按小批并行（CPU 密集且彼此独立），分桶仍按相册顺序串行以保证结果稳定。
    private func analyzePhotoContent(_ assets: [PHAsset],
                                    protectedIds: Set<String>,
                                    onSimilarPartial: (([SimilarCluster]) -> Void)? = nil,
                                    onBlurryPartial: (([BlurryAsset]) -> Void)? = nil)
    -> (similar: [SimilarCluster], blurry: [BlurryAsset]) {
        guard !assets.isEmpty else { return ([], []) }

        let grouper = SimilarClusterBuilder(protectedIds: protectedIds)
        var blurry: [BlurryAsset] = []
        // Limited 下缩小批：边扫边出结果仍可用，同时避免一次喂入过多串行任务拖垮 UI 刷新节奏
        let chunkSize = PhotoLibraryPermission.isLimited
            ? Self.limitedFeatureChunkSize
            : Self.featureChunkSize

        for chunkStart in stride(from: 0, to: assets.count, by: chunkSize) {
            let chunkEnd = min(chunkStart + chunkSize, assets.count)
            let chunk = Array(assets[chunkStart..<chunkEnd])
            let features = Self.extractFeatures(for: chunk)

            var foundBlurry = false
            for (offset, feature) in features.enumerated() {
                guard let feature else { continue }
                let asset = chunk[offset]

                grouper.consume(asset: asset, feature: feature)

                // 收藏 / 已编辑不进模糊列表
                guard !protectedIds.contains(asset.localIdentifier), feature.isBlurry else { continue }
                blurry.append(BlurryAsset(
                    identifier: asset.localIdentifier,
                    byteSize: Self.resourceByteSize(for: asset),
                    sharpness: feature.blurVariance,
                    creationTimestamp: asset.creationDate?.timeIntervalSince1970 ?? 0
                ))
                foundBlurry = true
            }

            if foundBlurry, let cb = onBlurryPartial {
                cb(blurry.sorted { $0.creationTimestamp > $1.creationTimestamp })
            }
            if let groups = grouper.makeGroups(), let cb = onSimilarPartial {
                cb(groups)
            }
        }

        let similar = grouper.finalGroups()
        return (similar, blurry.sorted { $0.creationTimestamp > $1.creationTimestamp })
    }

    /// 特征提取批大小：批内并行、批间串行，兼顾多核吞吐与「边扫边出结果」。
    /// 现代 iPhone 均为 6-8 核，128 能更充分利用多核，减少线程调度开销。
    private static let featureChunkSize = 128
    /// Limited 下批大小：PhotoKit 对并发 `requestImage` 极不稳定（3303），缩小批次并串行取图
    private static let limitedFeatureChunkSize = 16

    /// 并行提取一批照片的分析特征；返回值与入参一一对应，取图失败处为 nil
    private static func extractFeatures(for assets: [PHAsset]) -> [CleanPhotoFeature?] {
        guard !assets.isEmpty else { return [] }
        if assets.count == 1 {
            return [CleanPhotoFeature.make(for: assets[0])]
        }

        // Limited Access：串行取图，避免多路同步 PHImage 请求互相抢沙盒扩展导致大量失败
        if PhotoLibraryPermission.isLimited {
            var results = [CleanPhotoFeature?]()
            results.reserveCapacity(assets.count)
            for asset in assets {
                autoreleasepool {
                    results.append(CleanPhotoFeature.make(for: asset))
                }
            }
            return results
        }

        var results = [CleanPhotoFeature?](repeating: nil, count: assets.count)
        // withUnsafeMutableBufferPointer：各迭代只写自己的下标，无需加锁
        results.withUnsafeMutableBufferPointer { buffer in
            let raw = buffer
            DispatchQueue.concurrentPerform(iterations: assets.count) { index in
                // autoreleasepool：逐张释放解码缓冲，避免扫整库时内存顶满
                autoreleasepool {
                    raw[index] = CleanPhotoFeature.make(for: assets[index])
                }
            }
        }
        return results
    }

    /// 大视频：byteSize 超阈值即收录，按大小降序；周期性回调中间结果供 UI 刷新
    private func analyzeLargeVideos(_ assets: [PHAsset],
                                    onPartial: (([LargeVideoAsset]) -> Void)? = nil) -> [LargeVideoAsset] {
        var results: [LargeVideoAsset] = []
        results.reserveCapacity(assets.count / 4)
        let batch = 10
        for (idx, a) in assets.enumerated() {
            let size = Self.resourceByteSize(for: a)
            if size >= Self.largeVideoThreshold {
                results.append(LargeVideoAsset(
                    identifier: a.localIdentifier,
                    byteSize: size,
                    duration: a.duration,
                    creationTimestamp: a.creationDate?.timeIntervalSince1970 ?? 0
                ))
            }
            if let cb = onPartial, (idx + 1) % batch == 0, !results.isEmpty {
                cb(results.sorted { $0.byteSize > $1.byteSize })
            }
        }
        results.sort { $0.byteSize > $1.byteSize }
        return results
    }

    /// 截图列表：计算每张 byteSize，按创建时间倒序；周期性回调中间结果
    private func buildScreenshotList(_ assets: [PHAsset],
                                     onPartial: (([ScreenshotAsset]) -> Void)? = nil) -> [ScreenshotAsset] {
        var results: [ScreenshotAsset] = []
        results.reserveCapacity(assets.count)
        let batch = 20
        for (idx, a) in assets.enumerated() {
            results.append(ScreenshotAsset(
                identifier: a.localIdentifier,
                byteSize: Self.resourceByteSize(for: a),
                creationTimestamp: a.creationDate?.timeIntervalSince1970 ?? 0
            ))
            if let cb = onPartial, (idx + 1) % batch == 0 {
                cb(results.sorted { $0.creationTimestamp > $1.creationTimestamp })
            }
        }
        results.sort { $0.creationTimestamp > $1.creationTimestamp }
        return results
    }

    // MARK: - 工具

    private func updateSnapshot(_ block: (inout CleanSnapshot) -> Void) {
        stateLock.lock()
        block(&_snapshot)
        _snapshot.lastUpdatedTimestamp = Date().timeIntervalSince1970
        stateLock.unlock()
    }

    private func broadcast() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .cleanScanDidUpdate, object: nil)
        }
    }

    /// 标记这一类的最终结果已经写入。必须在对应的 broadcast 之前调用。
    private func settleKind(_ kind: CleanKind) {
        stateLock.lock()
        settledKinds.insert(kind)
        stateLock.unlock()
    }

    /// 通知某一分类分析已完成（供分入口耗时埋点）
    private func notifyCategoryFinished(_ category: CleanKind) {
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: .cleanKindDidFinish,
                object: nil,
                userInfo: ["category": category.rawValue]
            )
        }
    }

    /// 逐张读取占用。已经在本轮删掉的资源直接跳过。必须在后台线程调用。
    private func measureByteSizes(_ assets: [PHAsset]) -> [String: Int64] {
        var map: [String: Int64] = [:]
        map.reserveCapacity(assets.count)
        for asset in assets {
            let id = asset.localIdentifier
            stateLock.lock()
            let removed = deletedDuringByteScan.contains(id)
            stateLock.unlock()
            if removed { continue }
            map[id] = Self.resourceByteSize(for: asset)
        }
        return map
    }

    /// 汇总时再剔一次：测量过程中被删掉的不再算进存储卡。调用方必须已持有 stateLock。
    private func settledByteTotal(_ map: [String: Int64]) -> Int64 {
        var sum: Int64 = 0
        for (id, size) in map where !deletedDuringByteScan.contains(id) {
            sum += max(size, 0)
        }
        return sum
    }

    /// 资源字节统一入口：优先读全局缓存，未命中再解析 PHAssetResource 并回填。
    /// - Important: 仅在后台线程调用。
    static func resourceByteSize(for asset: PHAsset) -> Int64 {
        CleanByteCache.shared.byteSize(for: asset)
    }

    /// 读取设备总存储 / 已用存储字节
    static func deviceStorage() -> (total: Int64, used: Int64) {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        do {
            let values = try url.resourceValues(forKeys: [
                .volumeTotalCapacityKey,
                .volumeAvailableCapacityForImportantUsageKey
            ])
            let total = Int64(values.volumeTotalCapacity ?? 0)
            let available = values.volumeAvailableCapacityForImportantUsage ?? 0
            let used = max(total - available, 0)
            return (total, used)
        } catch {
            return (0, 0)
        }
    }
}

// MARK: - 照片分析特征（一次取图算完，后续全部复用）

/// 单张照片的分析特征。相似分桶、二次校验、模糊判定都只读这里的预存值，
/// 不再反复向 PhotoKit 取图或重算 pHash。
private struct CleanPhotoFeature {
    let identifier: String
    /// 64 位 DCT 感知哈希
    let hash: UInt64
    /// RGB 各 16 bin 的归一化直方图（48 维），供分桶后的二次校验
    let histogram: [Double]
    /// |Laplacian| 真方差（0~255 灰度，长边归一到 ≤128）
    let blurVariance: Double
    /// 是否判为模糊（已排除低纹理 / 极暗过曝的假阳性）
    let isBlurry: Bool
    /// 宽高比（宽 / 高），用于挡掉「横竖不同」的误判
    let aspectRatio: Double

    /// 取一次分析用图，一次算出哈希、直方图和清晰度
    static func make(for asset: PHAsset) -> CleanPhotoFeature? {
        guard let image = CleanBlurMeter.requestAnalysisImageSync(for: asset),
              let features = CleanHashStore.shared.features(for: image),
              let blurMetrics = CleanBlurMeter.calculateBlurMetrics(for: image) else {
            return nil
        }
        let width = Double(asset.pixelWidth), height = Double(asset.pixelHeight)
        return CleanPhotoFeature(identifier: asset.localIdentifier,
                                    hash: features.hash,
                                    histogram: features.histogram,
                                    blurVariance: blurMetrics.variance,
                                    isBlurry: blurMetrics.isBlurry,
                                    aspectRatio: height > 0 ? width / height : 1.0)
    }
}

// MARK: - pHash 分段倒排索引（分桶预筛）

/// 8 段 × 8 位的哈希索引，用来把「找可归入的桶」从全桶扫描降到常数级。
///
/// 依据：若两个 64 位哈希的汉明距离 ≤ 阈值，则至少有一段的差异 ≤1 位——
/// 反之若 8 段各差 ≥2 位，总差就 ≥16。因此按「段值 + 单比特翻转」共 9 个探针检索，
/// 一定能覆盖所有距离 ≤15 的桶，是精确的候选超集，不会漏配。
/// - Important: 阈值超过 15 时该保证不再成立，需同步调整分段数。
private struct HashBandIndex {

    private static let bandCount = 8
    private static let probesPerBand = 8

    private var bands = [[UInt8: [UInt64]]](repeating: [:], count: HashBandIndex.bandCount)

    mutating func insert(_ key: UInt64) {
        for band in 0..<Self.bandCount {
            bands[band][Self.bandValue(key, band), default: []].append(key)
        }
    }

    func candidateKeys(for hash: UInt64) -> Set<UInt64> {
        var candidates = Set<UInt64>()
        for band in 0..<Self.bandCount {
            let value = Self.bandValue(hash, band)
            if let keys = bands[band][value] { candidates.formUnion(keys) }
            for bit in 0..<Self.probesPerBand {
                if let keys = bands[band][value ^ (1 << bit)] { candidates.formUnion(keys) }
            }
        }
        return candidates
    }

    private static func bandValue(_ hash: UInt64, _ band: Int) -> UInt8 {
        UInt8(truncatingIfNeeded: hash >> (band * 8))
    }
}

// MARK: - 相似照片分组器（增量喂入 + 按需产出）

/// 全库 pHash 分桶（无时间窗，对齐 TidyAlbums）。
/// 按相册顺序增量喂入，桶归属只依赖「候选中满足阈值的最小 key」，与遍历顺序无关。
private final class SimilarClusterBuilder {

    private struct Item {
        let asset: PHAsset
        let feature: CleanPhotoFeature
    }

    private let protectedIds: Set<String>
    private var buckets: [UInt64: [Item]] = [:]
    private var index = HashBandIndex()
    /// 上次产出分组时桶内成员数；成员数没变就不重建，避免重复的 Vision 评分
    private var builtMemberCounts: [UInt64: Int] = [:]
    /// 一个桶可能因链式传染拆出多个分组，故按桶存分组数组
    private var groupsByKey: [UInt64: [SimilarCluster]] = [:]
    /// 自上次产出以来成员有变化的桶
    private var dirtyKeys = Set<UInt64>()

    init(protectedIds: Set<String>) {
        self.protectedIds = protectedIds
    }

    func consume(asset: PHAsset, feature: CleanPhotoFeature) {
        let hash = feature.hash
        // 候选中取满足阈值的最小 key：与「全桶排序后取首个」等价，但省掉全量扫描
        let matched = index.candidateKeys(for: hash)
            .filter { CleanHashStore.shared.hammingDistance($0, hash) <= CleanSimilarity.hashBucketDistanceThreshold }
            .min()
        let bucketKey = matched ?? hash
        if matched == nil { index.insert(bucketKey) }

        buckets[bucketKey, default: []].append(Item(asset: asset, feature: feature))
        dirtyKeys.insert(bucketKey)
    }

    /// 重建有变化的桶；有分组内容变化时返回当前全部分组（按桶 key 排序，顺序稳定），否则返回 nil
    /// - Parameter force: 为 false 时大桶按增量比例延后重建，避免每多一张就重跑一次 O(n²) 拆分
    @discardableResult
    func makeGroups(force: Bool = false) -> [SimilarCluster]? {
        var changed = false
        var deferredKeys = Set<UInt64>()

        for key in dirtyKeys {
            guard let items = buckets[key], items.count >= 2 else { continue }
            let builtCount = builtMemberCounts[key] ?? 0
            if builtCount == items.count { continue }
            if !force, items.count < builtCount + max(1, builtCount / 8) {
                deferredKeys.insert(key)
                continue
            }
            builtMemberCounts[key] = items.count

            let groups = buildGroups(from: items)
            if groups.isEmpty {
                if groupsByKey.removeValue(forKey: key) != nil { changed = true }
            } else {
                groupsByKey[key] = groups
                changed = true
            }
        }
        dirtyKeys = deferredKeys
        guard changed else { return nil }
        return orderedGroups()
    }

    func finalGroups() -> [SimilarCluster] {
        makeGroups(force: true)
        return orderedGroups()
    }

    private func orderedGroups() -> [SimilarCluster] {
        groupsByKey.keys.sorted().flatMap { groupsByKey[$0] ?? [] }
    }

    /// 把一个 hash 桶拆成若干真正互相相似的分组。
    ///
    /// 分桶用的是「与桶内首张距离 ≤ 阈值」，会出现 A~B、B~C 但 A≁C 的链式传染。
    /// 因此这里反复取剩余项的 medoid（到其余项平均距离最小的一张）作基准抽出一组，
    /// 未通过校验的照片留到下一轮继续互相组队，而不是被直接丢弃造成漏检。
    private func buildGroups(from items: [Item]) -> [SimilarCluster] {
        var groups: [SimilarCluster] = []
        var remaining = items

        while remaining.count >= 2 {
            let reference = remaining[Self.medoidIndex(of: remaining)]
            var members: [Item] = []
            var leftovers: [Item] = []
            for item in remaining {
                if Self.isSimilar(reference.feature, item.feature) {
                    members.append(item)
                } else {
                    leftovers.append(item)
                }
            }
            // 基准自身必然入组，因此 leftovers 每轮至少少一项，循环一定收敛
            if members.count >= 2, let group = makeGroup(from: members) {
                groups.append(group)
            }
            remaining = leftovers
        }
        return groups
    }

    /// 候选 medoid 的最大考察数量：超大桶只从前若干张里挑，避免 O(n²) 失控
    private static let medoidCandidateLimit = 64

    /// 桶内 medoid：到其余项汉明距离之和最小的一张。
    /// 比「取第一张」稳定得多，分组边界不再随相册遍历顺序漂移。
    private static func medoidIndex(of items: [Item]) -> Int {
        guard items.count > 2 else { return 0 }
        var bestIndex = 0
        var bestTotal = Int.max
        for i in 0..<min(items.count, medoidCandidateLimit) {
            let candidate = items[i]
            var total = 0
            for other in items {
                total += CleanHashStore.shared.hammingDistance(candidate.feature.hash, other.feature.hash)
            }
            if total < bestTotal {
                bestTotal = total
                bestIndex = i
            }
        }
        return bestIndex
    }

    /// 两张照片是否判为相似：距离分级 + 宽高比约束 + RGB 直方图校验
    private static func isSimilar(_ lhs: CleanPhotoFeature, _ rhs: CleanPhotoFeature) -> Bool {
        let dist = CleanHashStore.shared.hammingDistance(lhs.hash, rhs.hash)
        guard dist <= CleanSimilarity.hashBucketDistanceThreshold else { return false }
        // 距离足够近：内容几乎一致，直接同组
        if dist <= CleanSimilarity.strictDistanceThreshold { return true }
        // 宽松区间：要求构图方向一致 + 颜色分布吻合，挡掉纯色 / 夜景之类的误判
        guard CleanSimilarity.aspectRatiosMatch(lhs.aspectRatio, rhs.aspectRatio) else { return false }
        let correlation = CleanHashStore.shared.histogramCorrelation(lhs.histogram, rhs.histogram)
        return correlation > CleanHashStore.histogramSimilarityThreshold
    }

    private func makeGroup(from members: [Item]) -> SimilarCluster? {
        guard members.count >= 2 else { return nil }
        // 字节大小只对真正成组的照片解析，避免全库逐张读 PHAssetResource
        let sizes = members.map { CleanScanEngine.resourceByteSize(for: $0.asset) }
        let ids = members.map { $0.feature.identifier }
        // 轻量级选优：利用特征提取阶段已有的清晰度+分辨率，跳过 Vision 人脸检测，
        // 避免扫描期间对每个分组成员逐张跑 VNDetectFaceLandmarksRequest
        let bestIndex = Self.lightweightBestIndex(members: members, sizes: sizes)
        let defaultSelected = ids.filter { $0 != ids[bestIndex] && !protectedIds.contains($0) }

        return SimilarCluster(
            representativeIdentifier: ids[bestIndex],
            identifiers: ids,
            totalByteSize: sizes.reduce(0, +),
            representativeByteSize: sizes[bestIndex],
            defaultSelectedIdentifiers: defaultSelected
        )
    }

    /// 基于已提取特征的轻量评分选优（无额外 IO / Vision 开销）
    private static func lightweightBestIndex(members: [Item], sizes: [Int64]) -> Int {
        guard members.count > 1 else { return 0 }
        var bestIndex = 0
        var bestScore = -Double.infinity
        for (index, item) in members.enumerated() {
            let asset = item.asset
            let pixels = Double(asset.pixelWidth) * Double(asset.pixelHeight)
            let resolutionScore = min(pixels / 12_000_000.0, 1.0)
            let sharpnessScore = min(item.feature.blurVariance / 300.0, 1.0)
            let sizeScore: Double = sizes[index] > 0 ? 1.0 : 0.0
            let score = sharpnessScore * 0.45 + resolutionScore * 0.40 + sizeScore * 0.15
            if score > bestScore {
                bestScore = score
                bestIndex = index
            }
        }
        return bestIndex
    }
}

// MARK: - 相似判定辅助

private enum CleanSimilarity {

    /// 分桶与相似判定的汉明距离上限
    static let hashBucketDistanceThreshold: Int = 10
    /// 距离不超过该值时视为内容几乎一致，跳过后续校验
    static let strictDistanceThreshold: Int = 4
    /// 宽高比容差（对数尺度，约 ±13%）：横竖不同或裁切差异过大的不算同组
    static let aspectRatioLogTolerance: Double = 0.12

    static func aspectRatiosMatch(_ lhs: Double, _ rhs: Double) -> Bool {
        guard lhs > 0, rhs > 0 else { return true }
        return abs(log(lhs) - log(rhs)) <= aspectRatioLogTolerance
    }


}

// MARK: - 全局资源字节缓存（identifier -> byteSize，应用生命周期常驻）

final class CleanByteCache {

    static let shared = CleanByteCache()

    private let lock = NSLock()
    private var storage: [String: Int64] = [:]

    private init() {}

    /// 仅查询缓存，未命中返回 nil（绝不回源计算，避免主线程误触发耗时解析）
    func cachedByteSize(forIdentifier id: String) -> Int64? {
        lock.lock(); defer { lock.unlock() }
        return storage[id]
    }

    /// 优先读缓存，未命中则同步解析 PHAssetResource 并写回。必须在后台线程调用。
    func byteSize(for asset: PHAsset) -> Int64 {
        Self.computeByteSize(for: asset)
    }

    /// 批量补齐：命中缓存的直接返回，未命中的解析并回填。必须在后台线程调用。
    @discardableResult
    func prefetch(identifiers: [String]) -> [String: Int64] {
        guard !identifiers.isEmpty else { return [:] }
        var result: [String: Int64] = [:]
        var missing: [String] = []

        lock.lock()
        for id in identifiers {
            if let v = storage[id] { result[id] = v } else { missing.append(id) }
        }
        lock.unlock()

        guard !missing.isEmpty else { return result }
        let fetch = PHAsset.fetchAssets(withLocalIdentifiers: missing, options: nil)
        var newlyComputed: [String: Int64] = [:]
        fetch.enumerateObjects { asset, _, _ in
            let size = Self.rawComputeByteSize(for: asset)
            newlyComputed[asset.localIdentifier] = size
            result[asset.localIdentifier] = size
        }
        if !newlyComputed.isEmpty { merge(newlyComputed) }
        return result
    }

    func setByteSize(_ size: Int64, forIdentifier id: String) {
        lock.lock(); storage[id] = size; lock.unlock()
    }

    /// 批量合并，只接受 > 0 的值
    func merge(_ map: [String: Int64]) {
        guard !map.isEmpty else { return }
        lock.lock()
        for (k, v) in map where v > 0 { storage[k] = v }
        lock.unlock()
    }

    func remove(identifiers: Set<String>) {
        guard !identifiers.isEmpty else { return }
        lock.lock()
        for id in identifiers { storage.removeValue(forKey: id) }
        lock.unlock()
    }

    static func computeByteSize(for asset: PHAsset) -> Int64 {
        let id = asset.localIdentifier
        if let cached = shared.cachedByteSize(forIdentifier: id) { return cached }
        let size = rawComputeByteSize(for: asset)
        if size > 0 { shared.setByteSize(size, forIdentifier: id) }
        return size
    }

    /// 纯计算：解析 PHAssetResource 累加字节数，口径与系统相册「显示」一致。
    /// 编辑过的资源同时保留原始与编辑后两份，按槽位取「编辑后优先」避免翻倍。
    private static func rawComputeByteSize(for asset: PHAsset) -> Int64 {
        let resources = PHAssetResource.assetResources(for: asset)
        guard !resources.isEmpty else { return 0 }

        func rawFileSize(of resource: PHAssetResource) -> Int64 {
            if let n = resource.value(forKey: "fileSize") as? CLongLong { return Int64(n) }
            if let n = resource.value(forKey: "fileSize") as? Int64 { return n }
            if let n = resource.value(forKey: "fileSize") as? NSNumber { return n.int64Value }
            return 0
        }

        var originalPhoto: Int64 = 0, editedPhoto: Int64? = nil
        var originalVideo: Int64 = 0, editedVideo: Int64? = nil
        var originalPaired: Int64 = 0, editedPaired: Int64? = nil
        var others: Int64 = 0

        for res in resources {
            let size = rawFileSize(of: res)
            switch res.type {
            case .photo: originalPhoto = size
            case .fullSizePhoto: editedPhoto = size
            case .video: originalVideo = size
            case .fullSizeVideo: editedVideo = size
            case .pairedVideo: originalPaired = size
            case .fullSizePairedVideo: editedPaired = size
            case .adjustmentData: break
            default: others += size
            }
        }

        return (editedPhoto ?? originalPhoto)
             + (editedVideo ?? originalVideo)
             + (editedPaired ?? originalPaired)
             + others
    }
}
