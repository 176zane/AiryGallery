//
//  SkyScanEngine.swift
//  AiryGallery
//
//  按年份扫描本机照片和视频，用 Vision 图像分类把「像天空」的资源分进六类。
//  视频只取首帧，不看后面的画面。
//  调度在后台串行队列上。取图和 Vision 同时跑几张，结果仍按相册顺序写入。
//  滑动或离开页面时不再新开取图。首页自己定时来取结果，这里不按张发通知。
//

import UIKit
import Photos
import AVFoundation
import Vision

extension Notification.Name {
    /// 天空分类进度变化。userInfo 不含类别，首页按各类自己的结果决定展示。
    static let skyScanDidUpdate = Notification.Name("skyScanDidUpdate")
}

final class SkyScanEngine {

    static let shared = SkyScanEngine()

    private let lock = NSLock()
    /// 串行、utility 优先级。负责调度、按顺序写入分组和年份缓存，不跑 Vision。
    private let scanQueue = DispatchQueue(label: "com.airygallery.skyscan", qos: .utility)
    /// 只跑取图和 Vision。和 scanQueue 分开，扫描队列才不会被识别卡住。
    /// 路数见 classifyWidth。Neural Engine 可能再把多路请求排成队，所以不多开。
    /// 队列本身是 utility。整年首扫有弹窗挡着，派发时再单独提到 userInitiated。
    private let classifyQueue = DispatchQueue(
        label: "com.airygallery.skyscan.classify",
        qos: .utility,
        attributes: .concurrent
    )
    /// 整年首扫时同时进行的取图 + Vision 数量。再高容易和首页抢 CPU，也不一定更快。
    private static let classifyWidth = 3
    /// 已有缓存的年份在后台补扫时的路数。用户这时正在看、在滑首页，
    /// 多路识别会和滑动抢 CPU 和 Neural Engine，补扫慢一点也要先保证不卡。
    private static let catchUpClassifyWidth = 1
    /// 和首页缩略图的 PHCachingImageManager 分开，扫描取图不排进界面那条请求队列。
    private let imageManager = PHImageManager()
    private let calendar = Calendar.current
    private var generation = 0
    private var inFlight = false
    private var finished = false
    private var buckets: [SkyKind: [String]] = [:]
    /// 内存里这份分类结果属于哪一年。换年之后、新结果写进来之前，不能把它当成新年的名单。
    private var bucketsYear: Int?
    private var seen: [SkyKind: Set<String>] = [:]
    /// 照片 id → 命中的 Vision identifier。次级页格子上展示这份结果。
    private var labelMap: [String: [String]] = [:]
    private var availableYears: [Int] = []
    private(set) var year: Int = Calendar.current.component(.year, from: Date())
    /// 整年扫描时的进度，0...1。增量补扫不挡住首页。
    private(set) var progress: Float = 0
    /// 这一年还没扫过，首页显示菊花。
    private var blocking = false
    /// 用户正在拖首页。为 true 时扫描停在两张照片之间，不再碰 PhotoKit。
    private var scrolling = false
    /// 首页不在屏幕上（切到别的 Tab 或推进了次级页）。为 false 时同样停扫，把 PhotoKit 让给当前页。
    private var pageVisible = true
    /// 本进程里已经从相册删掉的 id。扫描收尾时不能再写回缓存。
    private var tombstones = Set<String>()
    private var disk = Disk()
    private var diskLoaded = false
    /// 这一轮已经分类成功、还没写进年份缓存文件的照片。只在 scanQueue 上改。
    private var checkpointYear: Int?
    private var checkpointSuccesses = Set<String>()
    private var checkpointLegacy = false
    private var checkpointLibrary = Set<String>()
    private var checkpointPending = Set<String>()
    private var checkpointDirty = false
    private var lastCheckpointSave = Date.distantPast
    /// 这一轮还在扫时，限制访问又多勾了照片。本轮结束后立刻再扫，不能把新增丢掉。
    private var needsRescan = false

    private init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(onLibraryChange),
            name: .photoLibraryDidChange,
            object: nil)
    }

    /// 可读照片集合变了（含限制访问里新勾选的照片）。补扫当前年里还没分析过的，并重算年份滚轮。
    @objc private func onLibraryChange() {
        lock.lock()
        let year = self.year
        // 选图前的空相册可能已经把滚轮锁成「只有今年」。作废那次结果，下面按新照片重算。
        yearRefreshID += 1
        yearsReady = false
        lock.unlock()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.publishYearsIfCurrent()
        }
        start(year: year)
    }

    var isScanning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return inFlight
    }

    /// 整年扫描进行中。首页用它盖住分类区，显示进度条。
    var showsBlockingLoading: Bool {
        lock.lock()
        defer { lock.unlock() }
        return blocking
    }

    /// 这一年的结果是否已经可以展示。整年扫描结束，或命中了往年缓存，都算完成。
    var isSettled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return finished && !blocking
    }

    func count(for kind: SkyKind) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return buckets[kind]?.count ?? 0
    }

    func identifiers(for kind: SkyKind) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return buckets[kind] ?? []
    }

    /// 年鉴用：某一类在这一年扫到的天空照片。
    /// 正在看的这一年用内存里的最新结果；其他年份读磁盘缓存。收藏状态不在这里过滤。
    func skyIdentifiers(year: Int, kind: SkyKind, completion: @escaping ([String]) -> Void) {
        lock.lock()
        let useLive = bucketsYear == year && (inFlight || finished)
        let live = buckets[kind] ?? []
        lock.unlock()
        // 正在看的这一年直接读内存。不能排进扫描队列：天空页不在屏幕上时，扫描会睡在那条队列上，年鉴和列表的刷新就再也回不来。
        if useLive {
            DispatchQueue.main.async { completion(live) }
            return
        }
        scanQueue.async { [weak self] in
            guard let self else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            self.ensureDisk()
            self.lock.lock()
            let stillLive = self.bucketsYear == year && (self.inFlight || self.finished)
            let current = self.buckets[kind] ?? []
            self.lock.unlock()
            let ids = stillLive ? current : (self.disk.buckets(for: year)[kind] ?? [])
            DispatchQueue.main.async {
                completion(ids)
            }
        }
    }

    /// 这张照片命中的 Vision 标签，顺序和分类表一致。
    func labels(for identifier: String) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return labelMap[identifier] ?? []
    }

    func previewIdentifiers(for kind: SkyKind, limit: Int) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        let list = buckets[kind] ?? []
        if list.count <= limit { return list }
        return Array(list.prefix(limit))
    }

    /// 首页一次拿完展示需要的数据，避免每张卡片各锁一次、再把整份 id 拷回主线程。
    func homeState() -> SkyHomeState {
        lock.lock()
        defer { lock.unlock() }
        // 换年之后、新结果写进来之前，内存里还是上一年的分组。不能把它当成今年的。
        let showingThisYear = bucketsYear == year
        var counts: [SkyKind: Int] = [:]
        var previews: [SkyKind: [String]] = [:]
        for kind in SkyKind.allCases {
            let list = showingThisYear ? (buckets[kind] ?? []) : []
            counts[kind] = list.count
            let limit = kind.previewLimit
            previews[kind] = list.count <= limit ? list : Array(list.prefix(limit))
        }
        return SkyHomeState(
            year: year,
            showsBlockingLoading: blocking || (inFlight && !showingThisYear),
            isSettled: finished && !blocking && showingThisYear,
            counts: counts,
            previews: previews
        )
    }

    /// 首页出现或离开时调用。离开后停在两张照片之间，不再取图、也不再刷界面。
    func setPageVisible(_ visible: Bool) {
        lock.lock()
        pageVisible = visible
        lock.unlock()
    }

    /// 首页开始或结束拖动时调用。滑动期间扫描让路。
    func setScrolling(_ scrolling: Bool) {
        lock.lock()
        let changed = self.scrolling != scrolling
        self.scrolling = scrolling
        lock.unlock()
        if changed, !scrolling {
            broadcast(immediate: true)
        }
    }

    /// 年份范围算完后为 true。没算完时滚轮会先去相册里找最早的年份。
    private var yearsReady = false
    /// 相册成员变化时加一。正在算的那次如果对不上，结果丢掉，避免空相册的范围盖住选完的照片。
    private var yearRefreshID = 0

    /// 滚轮可选年份：从相册最早的照片年份到今年。没有照片时只有今年。
    func years() -> [Int] {
        lock.lock()
        defer { lock.unlock() }
        if !availableYears.isEmpty { return availableYears }
        let current = calendar.component(.year, from: Date())
        return [current]
    }

    /// 打开年份滚轮前调用。范围已经算过就直接返回，否则到后台扫一遍创建日期。
    func loadYears(_ completion: @escaping ([Int]) -> Void) {
        lock.lock()
        let ready = yearsReady
        let cached = availableYears
        lock.unlock()
        if ready {
            let current = calendar.component(.year, from: Date())
            DispatchQueue.main.async {
                completion(cached.isEmpty ? [current] : cached)
            }
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let refreshID = self.yearRefreshID
            self.lock.unlock()
            let list = self.collectYears()
            self.lock.lock()
            let stillCurrent = refreshID == self.yearRefreshID
            if stillCurrent {
                self.availableYears = list
                self.yearsReady = true
            }
            self.lock.unlock()
            // 算的过程中用户又改了可选照片，丢掉这次，按最新的相册再算一遍。
            if stillCurrent {
                DispatchQueue.main.async { completion(list) }
            } else {
                self.loadYears(completion)
            }
        }
    }

    /// 调用方不持有 lock。开始时记下刷新代号，算完代号变了就不要写回。
    private func publishYearsIfCurrent() {
        lock.lock()
        let refreshID = yearRefreshID
        lock.unlock()
        let list = collectYears()
        lock.lock()
        if refreshID == yearRefreshID {
            availableYears = list
            yearsReady = true
        }
        lock.unlock()
    }

    /// 开始查看某一年。读缓存、取图、分类都在扫描队列上，调用方立刻返回。
    func start(year: Int) {
        guard PhotoLibraryPermission.isAuthorized else {
            lock.lock()
            inFlight = false
            blocking = false
            finished = false
            progress = 0
            buckets = [:]
            bucketsYear = year
            seen = [:]
            labelMap = [:]
            self.year = year
            lock.unlock()
            broadcast(immediate: true)
            return
        }

        lock.lock()
        // 同一年已经在扫。记一笔，等这轮结束再扫，否则新勾选的照片会漏掉。
        if inFlight && self.year == year {
            needsRescan = true
            lock.unlock()
            return
        }
        needsRescan = false
        generation += 1
        let token = generation
        self.year = year
        inFlight = true
        lock.unlock()

        scanQueue.async { [weak self] in
            self?.performScan(year: year, token: token)
        }
    }

    /// 这些照片已从相册删除。各年份缓存和当前展示都去掉它们。
    func removeDeleted(identifiers: Set<String>) {
        guard !identifiers.isEmpty else { return }
        scanQueue.async { [weak self] in
            self?.applyRemoval(identifiers)
        }
    }

    // MARK: - 扫描

    /// 只在 scanQueue 上调用。
    /// 这一年有缓存就先原样展示，再和相册对 id：删掉的从缓存拿掉，只有没分析过的才做 Vision。
    private func performScan(year: Int, token: Int) {
        ensureDisk()
        guard isCurrent(token) else { return }

        let roster = disk.analyzedIds(for: year)
        let cachedBuckets = disk.buckets(for: year)
        let hasCachedPhotos = cachedBuckets.values.contains { !$0.isEmpty }
        // 只有「扫过且真有结果」才算这一年已经开始过。限制访问选图前的空扫描不能算。
        let known = disk.scannedYears.contains(year) && (hasCachedPhotos || !roster.isEmpty)
        lock.lock()
        if token == generation {
            if known {
                let loaded = disk.buckets(for: year)
                replaceBuckets(loaded)
                labelMap = disk.labels(among: loaded.values.flatMap { $0 })
                bucketsYear = year
                blocking = false
                finished = true
                progress = 1
            } else {
                buckets = [:]
                seen = [:]
                labelMap = [:]
                bucketsYear = year
                blocking = true
                finished = false
                progress = 0
            }
        }
        lock.unlock()
        broadcast(immediate: true)
        guard isCurrent(token) else { return }

        if !yearsReady {
            publishYearsIfCurrent()
        }

        let assets = fetchAssets(in: year, createdAfter: nil)
        // 限制访问的选图界面还没关时，相册是空的。这时不能把这一年记成已扫描，
        // 否则选完之后旧照片会被当成「上次已经扫过」而不再分析。
        if assets.isEmpty, PhotoLibraryPermission.isLimited, !known {
            lock.lock()
            if token == generation {
                inFlight = false
                blocking = false
                finished = false
                progress = 0
            }
            lock.unlock()
            broadcast(immediate: true)
            scheduleRescanIfNeeded(year: year, token: token)
            return
        }
        var libraryIds = Set<String>()
        libraryIds.reserveCapacity(assets.count)
        // 旧缓存只存了天空结果，没有「已分析」名单。不能因此把整年非天空照片再扫一遍。
        let legacyRoster = known && roster.isEmpty && hasCachedPhotos
        let cutoff = disk.lastScan
        var pending: [PHAsset] = []
        pending.reserveCapacity(known ? 16 : assets.count)
        for asset in assets {
            let id = asset.localIdentifier
            libraryIds.insert(id)
            if legacyRoster {
                // 旧缓存只扫过图片。视频从来没进过已分析名单，不能用上次扫描时间把它们跳过。
                if asset.mediaType == .video {
                    pending.append(asset)
                } else if cutoff > 0, let date = asset.creationDate, date.timeIntervalSince1970 > cutoff {
                    pending.append(asset)
                }
            } else if !roster.contains(id) {
                pending.append(asset)
            }
        }
        guard isCurrent(token) else { return }

        let removed = removeMissing(year: year, libraryIds: libraryIds, token: token)
        guard isCurrent(token) else { return }
        if removed {
            broadcast(immediate: true)
        }
        let pendingIds = Set(pending.map(\.localIdentifier))
        let newlyAnalyzed: Set<String>
        if pending.isEmpty {
            newlyAnalyzed = []
        } else {
            newlyAnalyzed = scanAssets(
                pending,
                year: year,
                token: token,
                insertAtFront: known,
                legacyRoster: legacyRoster,
                libraryIds: libraryIds,
                pendingIds: pendingIds
            )
        }
        guard isCurrent(token) else { return }
        finish(year: year, token: token, libraryIds: libraryIds,
               pendingIds: pendingIds, legacyRoster: legacyRoster, newlyAnalyzed: newlyAnalyzed)
        scheduleRescanIfNeeded(year: year, token: token)
    }

    /// 扫描过程中限制访问又多了照片时，这轮用的还是旧名单。结束后再开一轮。
    private func scheduleRescanIfNeeded(year: Int, token: Int) {
        lock.lock()
        let again = needsRescan && self.year == year && token == generation
        if again { needsRescan = false }
        lock.unlock()
        guard again else { return }
        start(year: year)
    }

    /// 缓存里这一年有、相册里已经没有的照片，从展示和磁盘拿掉。
    private func removeMissing(year: Int, libraryIds: Set<String>, token: Int) -> Bool {
        lock.lock()
        guard token == generation else {
            lock.unlock()
            return false
        }
        var changed = false
        for kind in SkyKind.allCases {
            let list = buckets[kind] ?? []
            let kept = list.filter { libraryIds.contains($0) }
            guard kept.count != list.count else { continue }
            buckets[kind] = kept
            seen[kind] = Set(kept)
            changed = true
        }
        let keptLabels = labelMap.filter { libraryIds.contains($0.key) }
        if keptLabels.count != labelMap.count {
            labelMap = keptLabels
            changed = true
        }
        lock.unlock()
        if disk.removeMissing(year: year, stillPresent: libraryIds) {
            changed = true
        }
        return changed
    }

    /// 只分类还没分析过的照片。返回这次 Vision 成功跑完的 id（含不是天空的）。
    /// 整年首扫同时最多跑 classifyWidth 张，后台补扫跑 catchUpClassifyWidth 张。
    /// 限制访问时改成一张一张取，避免多路请求全部失败。
    /// 写入仍按 pending 的顺序，分组顺序和以前逐张扫一致。
    private func scanAssets(_ assets: [PHAsset],
                            year: Int,
                            token: Int,
                            insertAtFront: Bool,
                            legacyRoster: Bool,
                            libraryIds: Set<String>,
                            pendingIds: Set<String>) -> Set<String> {
        checkpointYear = year
        checkpointLegacy = legacyRoster
        checkpointLibrary = libraryIds
        checkpointPending = pendingIds
        checkpointSuccesses = []
        checkpointDirty = false

        let outcomes = ClassificationSlots(count: assets.count)
        let group = DispatchGroup()
        var launched = 0
        var applied = 0
        // insertAtFront 为 true 说明这一年已有缓存：首页已经出图，这是后台补扫。
        // 补扫只开一路、用 utility；整年首扫有弹窗挡着，才开多路、用 userInitiated。
        let catchingUp = insertAtFront
        let classifyQoS: DispatchQoS = catchingUp ? .utility : .userInitiated
        #if DEBUG
        print("[SkyScan] \(year) 年待分析 \(assets.count) 张，\(catchingUp ? "后台补扫" : "整年首扫")")
        #endif

        while applied < assets.count {
            if !isCurrent(token) { break }
            waitWhileYielding(token: token)
            if !isCurrent(token) { break }

            let width: Int
            if PhotoLibraryPermission.isLimited {
                width = 1
            } else {
                width = catchingUp ? Self.catchUpClassifyWidth : Self.classifyWidth
            }
            while launched < assets.count && launched - applied < width {
                let index = launched
                let asset = assets[index]
                launched += 1
                group.enter()
                // enforceQoS：以这里给的优先级为准，不被派发线程的优先级抬高或压低。
                classifyQueue.async(qos: classifyQoS, flags: .enforceQoS) { [weak self] in
                    let outcome: PhotoClassification = autoreleasepool {
                        guard let self else { return .failed }
                        return self.classifyAsset(asset)
                    }
                    outcomes.set(outcome, at: index)
                    group.leave()
                }
            }

            if !waitForOutcome(at: applied, outcomes: outcomes, token: token) { break }
            guard let outcome = outcomes.value(at: applied) else { break }
            commitClassification(
                outcome,
                identifier: assets[applied].localIdentifier,
                year: year,
                token: token,
                insertAtFront: insertAtFront
            )
            applied += 1
            flushCheckpoint(force: false)
        }

        // 停掉之后，已经发出去的识别还是要收回来。不收回就写不进年份缓存，下次又会重跑。
        if launched > applied {
            group.wait()
            while applied < launched {
                guard let outcome = outcomes.value(at: applied) else { break }
                commitClassification(
                    outcome,
                    identifier: assets[applied].localIdentifier,
                    year: year,
                    token: token,
                    insertAtFront: insertAtFront
                )
                applied += 1
            }
        }
        flushCheckpoint(force: true)
        if checkpointDirty {
            // 刚才没写上。再试一次；还失败的话，这几张下次仍会重跑。
            print("[SkyScan] 年份缓存没写上，再试一次")
            lastCheckpointSave = .distantPast
            flushCheckpoint(force: true)
        }
        let done = checkpointSuccesses
        clearCheckpoint()
        return done
    }

    /// 把这一年标成已扫描并落盘。token 过期说明用户已经切走，不能覆盖新年份的结果。
    private func finish(year: Int,
                        token: Int,
                        libraryIds: Set<String>,
                        pendingIds: Set<String>,
                        legacyRoster: Bool,
                        newlyAnalyzed: Set<String>) {
        lock.lock()
        guard token == generation else {
            lock.unlock()
            return
        }
        let snapshot = buckets
        let labels = labelMap
        let buried = tombstones
        inFlight = false
        blocking = false
        finished = true
        progress = 1
        lock.unlock()

        disk.scannedYears.insert(year)
        disk.setBuckets(snapshot, year: year)
        disk.mergeLabels(labels)
        var analyzed: Set<String>
        if legacyRoster {
            // 旧缓存视为已经扫过当时相册里的照片。Vision 没跑完的留下次再试。
            let failed = pendingIds.subtracting(newlyAnalyzed)
            analyzed = libraryIds.subtracting(failed)
        } else {
            analyzed = disk.analyzedIds(for: year)
            analyzed.formUnion(newlyAnalyzed)
        }
        analyzed.subtract(buried)
        disk.setAnalyzed(analyzed, year: year)
        disk.lastScan = Date().timeIntervalSince1970
        disk.save()
        broadcast(immediate: true)
    }

    /// 只在 scanQueue 上调用。
    private func applyRemoval(_ identifiers: Set<String>) {
        ensureDisk()
        lock.lock()
        tombstones.formUnion(identifiers)
        for kind in SkyKind.allCases {
            let list = buckets[kind] ?? []
            let kept = list.filter { !identifiers.contains($0) }
            guard kept.count != list.count else { continue }
            buckets[kind] = kept
            seen[kind] = Set(kept)
        }
        labelMap = labelMap.filter { !identifiers.contains($0.key) }
        lock.unlock()
        disk.remove(identifiers)
        disk.save()
        broadcast(immediate: true)
    }

    /// 相册最早有拍摄日期的年份到今年。没有照片时只有今年。
    /// 全量访问只取一张最老的照片。限制访问不能用日期谓词，否则后来勾选的照片进不了滚轮。
    private func collectYears() -> [Int] {
        let current = calendar.component(.year, from: Date())
        let earliest = PhotoLibraryPermission.isLimited
            ? oldestLimitedPhotoYear(current: current)
            : oldestPhotoYear(current: current)
        guard earliest <= current else { return [current] }
        return Array(stride(from: current, through: earliest, by: -1))
    }

    /// 全量访问：图片和视频各取最早的一张，用更早的那个年份。
    private func oldestPhotoYear(current: Int) -> Int {
        let years = [PHAssetMediaType.image, .video].compactMap(oldestAssetYear(media:))
        guard let earliest = years.min() else { return current }
        return min(current, earliest)
    }

    /// 某一类资源里拍摄日期最早的年份。没有这种资源时返回 nil。
    private func oldestAssetYear(media: PHAssetMediaType) -> Int? {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        options.fetchLimit = 1
        options.predicate = NSPredicate(format: "creationDate != nil")
        guard let date = PHAsset.fetchAssets(with: media, options: options).firstObject?.creationDate else {
            return nil
        }
        return calendar.component(.year, from: date)
    }

    /// 限制访问：先取出全部可读图片和视频，再在内存里找最早的拍摄年份。
    /// 带 creationDate 的谓词会漏掉选图完成后新出现的资源，滚轮就一直只有今年。
    private func oldestLimitedPhotoYear(current: Int) -> Int {
        var earliest = current
        for media in [PHAssetMediaType.image, .video] {
            let options = PHFetchOptions()
            options.includeHiddenAssets = false
            let result = PHAsset.fetchAssets(with: media, options: options)
            result.enumerateObjects { [calendar] asset, _, _ in
                guard let date = asset.creationDate else { return }
                let year = calendar.component(.year, from: date)
                if year < earliest { earliest = year }
            }
        }
        return earliest
    }

    private func ensureDisk() {
        guard !diskLoaded else { return }
        disk = Disk.load()
        // 旧结果允许一张照片出现在多个类别。读出来就收成一个，并写回，避免下次再整理。
        if disk.collapseToSingleKind() {
            if !disk.save() {
                print("[SkyScan] 照片改成单类别后缓存没写上，下次打开会再整理")
            }
        }
        diskLoaded = true
    }

    /// 调用方已持有 lock。
    private func replaceBuckets(_ next: [SkyKind: [String]]) {
        buckets = next
        var index: [SkyKind: Set<String>] = [:]
        for (kind, ids) in next {
            index[kind] = Set(ids)
        }
        seen = index
    }

    /// 调用方已持有 lock。同一张照片在同一个分组里只进一次。
    private func insertLocked(_ id: String, into kind: SkyKind, atFront: Bool) -> Bool {
        var set = seen[kind] ?? []
        if !set.insert(id).inserted { return false }
        seen[kind] = set
        var list = buckets[kind] ?? []
        if atFront {
            list.insert(id, at: 0)
        } else {
            list.append(id)
        }
        buckets[kind] = list
        return true
    }

    /// 滑动或页面不可见时停在后台线程上，不再新开 PhotoKit 请求。
    /// 已经在跑的那几张会跑完。停下来之前先把已分析照片写进年份缓存。
    private func waitWhileYielding(token: Int) {
        var didFlushPause = false
        while true {
            lock.lock()
            let paused = (scrolling || !pageVisible) && token == generation
            lock.unlock()
            if !paused { return }
            if !didFlushPause {
                flushCheckpoint(force: true)
                didFlushPause = true
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
    }

    /// 等下一张按顺序可写的结果。换了当前年就返回 false，调用方改去收尾已经发出的请求。
    private func waitForOutcome(at index: Int, outcomes: ClassificationSlots, token: Int) -> Bool {
        while outcomes.value(at: index) == nil {
            if !isCurrent(token) { return false }
            outcomes.waitUntilPresent(at: index, timeout: 0.05)
        }
        return true
    }

    /// 只做取图和 Vision，不碰分组和年份缓存。可以同时在分类队列上跑。
    /// 视频用首帧，和照片走同一套分类。
    private func classifyAsset(_ asset: PHAsset) -> PhotoClassification {
        let identifier = asset.localIdentifier
        guard let cgImage = analysisCGImage(for: asset) else {
            return .failed
        }
        let request = VNClassifyImageRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            print("[SkyScan] 图像分类失败 \(identifier): \(error.localizedDescription)")
            return .failed
        }
        let observations = request.results as? [VNClassificationObservation] ?? []
        let match = SkyClassifier.match(for: observations)
        return PhotoClassification(success: true, kinds: match.kinds, labels: match.labels)
    }

    /// 只在 scanQueue 上调用。当前年还是这一年时才写内存分组；年份缓存两种情况都写。
    /// 取图或识别失败不记入已分析照片，下次还会再试。
    private func commitClassification(_ outcome: PhotoClassification,
                                      identifier: String,
                                      year: Int,
                                      token: Int,
                                      insertAtFront: Bool) {
        guard outcome.success else { return }
        lock.lock()
        let buried = tombstones.contains(identifier)
        let live = token == generation && bucketsYear == year && !buried
        if live, !outcome.kinds.isEmpty {
            var inserted = false
            for kind in outcome.kinds where insertLocked(identifier, into: kind, atFront: insertAtFront) {
                inserted = true
            }
            if inserted {
                labelMap[identifier] = outcome.labels
            }
        }
        lock.unlock()
        if buried { return }

        if !outcome.kinds.isEmpty {
            storeMatch(
                id: identifier,
                year: year,
                kinds: outcome.kinds,
                labels: outcome.labels,
                insertAtFront: insertAtFront
            )
        }
        checkpointSuccesses.insert(identifier)
        checkpointDirty = true
    }

    /// 命中写进这一年的年份缓存。顺序和内存分组一致，所以中途换年也不会把名单打乱。
    private func storeMatch(id: String,
                            year: Int,
                            kinds: [SkyKind],
                            labels: [String],
                            insertAtFront: Bool) {
        var stored = disk.buckets(for: year)
        var changed = false
        for kind in kinds {
            var list = stored[kind] ?? []
            if list.contains(id) { continue }
            if insertAtFront {
                list.insert(id, at: 0)
            } else {
                list.append(id)
            }
            stored[kind] = list
            changed = true
        }
        guard changed else { return }
        disk.setBuckets(stored, year: year)
        disk.mergeLabels([id: labels])
    }

    /// 已分析照片先留在内存里，最多每 0.5 秒写一次文件。
    /// 每张都重写整份 JSON 会比 Vision 还慢。换年、离开页面和这一轮结束会强制写。
    private func flushCheckpoint(force: Bool) {
        guard checkpointDirty, let year = checkpointYear else { return }
        if !force, Date().timeIntervalSince(lastCheckpointSave) < 0.5 { return }

        var analyzed: Set<String>
        if checkpointLegacy {
            // 旧缓存没有已分析名单。这一年里没进本次待扫队列的照片，视为当时已经扫过。
            analyzed = checkpointLibrary.subtracting(checkpointPending).union(checkpointSuccesses)
        } else {
            analyzed = disk.analyzedIds(for: year).union(checkpointSuccesses)
        }
        lock.lock()
        let buried = tombstones
        lock.unlock()
        analyzed.subtract(buried)
        disk.setAnalyzed(analyzed, year: year)
        if !checkpointSuccesses.isEmpty {
            disk.scannedYears.insert(year)
        }
        guard disk.save() else { return }
        checkpointDirty = false
        lastCheckpointSave = Date()
    }

    private func clearCheckpoint() {
        checkpointYear = nil
        checkpointSuccesses = []
        checkpointLegacy = false
        checkpointLibrary = []
        checkpointPending = []
        checkpointDirty = false
    }

    /// createdAfter 有值时只取这次时间之后新增的照片，避免每次打开都重扫整年。
    private func fetchAssets(in year: Int, createdAfter: TimeInterval?) -> [PHAsset] {
        var startParts = DateComponents()
        startParts.year = year
        startParts.month = 1
        startParts.day = 1
        var start = calendar.date(from: startParts) ?? Date()
        let end = calendar.date(byAdding: .year, value: 1, to: start) ?? start
        if let createdAfter {
            let after = Date(timeIntervalSince1970: createdAfter)
            if after > start { start = after }
        }
        let oldestFirst = createdAfter != nil

        // 限制访问时，带日期的谓词会漏掉后来才勾选进来的资源。先取出全部可读图片和视频，再按年份筛。
        if PhotoLibraryPermission.isLimited {
            let images = fetchLimitedMedia(.image, from: start, until: end, oldestFirst: oldestFirst)
            let videos = fetchLimitedMedia(.video, from: start, until: end, oldestFirst: oldestFirst)
            return mergeChronologically(images, videos, oldestFirst: oldestFirst)
        }

        let options = PHFetchOptions()
        // 整年扫描从新到旧追加；补扫从旧到新插到队首，新资源才会排在前面
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: oldestFirst)]
        options.predicate = NSPredicate(
            format: "(mediaType == %d OR mediaType == %d) AND creationDate >= %@ AND creationDate < %@",
            PHAssetMediaType.image.rawValue,
            PHAssetMediaType.video.rawValue,
            start as NSDate,
            end as NSDate
        )
        let result = PHAsset.fetchAssets(with: options)
        var assets: [PHAsset] = []
        assets.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }
        return assets
    }

    /// 把两份已经按时间排好的资源合成一份，顺序和单独查询时一致。
    private func mergeChronologically(_ left: [PHAsset], _ right: [PHAsset], oldestFirst: Bool) -> [PHAsset] {
        var merged: [PHAsset] = []
        merged.reserveCapacity(left.count + right.count)
        var leftIndex = 0
        var rightIndex = 0
        while leftIndex < left.count && rightIndex < right.count {
            let leftDate = left[leftIndex].creationDate ?? .distantPast
            let rightDate = right[rightIndex].creationDate ?? .distantPast
            let takeLeft = oldestFirst ? leftDate <= rightDate : leftDate >= rightDate
            if takeLeft {
                merged.append(left[leftIndex])
                leftIndex += 1
            } else {
                merged.append(right[rightIndex])
                rightIndex += 1
            }
        }
        if leftIndex < left.count {
            merged.append(contentsOf: left[leftIndex...])
        }
        if rightIndex < right.count {
            merged.append(contentsOf: right[rightIndex...])
        }
        return merged
    }

    /// 限制访问的某一类可读资源。不使用日期谓词，避免新勾选的照片或视频被系统查询丢掉。
    private func fetchLimitedMedia(_ media: PHAssetMediaType,
                                   from start: Date,
                                   until end: Date,
                                   oldestFirst: Bool) -> [PHAsset] {
        let options = PHFetchOptions()
        options.includeHiddenAssets = false
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: oldestFirst)]
        let result = PHAsset.fetchAssets(with: media, options: options)
        var assets: [PHAsset] = []
        assets.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            guard let date = asset.creationDate, date >= start, date < end else { return }
            assets.append(asset)
        }
        return assets
    }

    /// 分类用的画面。照片取缩略图，视频只取第 0 秒的首帧。取不到就返回 nil，这张下次还会再试。
    private func analysisCGImage(for asset: PHAsset) -> CGImage? {
        if asset.mediaType == .video {
            return requestVideoFirstFrame(for: asset)
        }
        return requestAnalysisImage(for: asset)?.cgImage
    }

    /// 视频首帧。全量访问不下载 iCloud 原片；限制访问允许下载，并避开 fastFormat 的 3303。
    private func requestVideoFirstFrame(for asset: PHAsset) -> CGImage? {
        let allowsNetwork = PhotoLibraryPermission.isLimited
        let modes: [PHVideoRequestOptionsDeliveryMode] = allowsNetwork
            ? [.highQualityFormat, .automatic]
            : [.fastFormat]
        for mode in modes {
            if let frame = requestVideoFirstFrame(for: asset, deliveryMode: mode, allowsNetwork: allowsNetwork) {
                return frame
            }
        }
        print("[SkyScan] 视频首帧失败 \(asset.localIdentifier)，这条下次还会再试")
        return nil
    }

    /// 在分类线程上等到系统把视频资源交出来，再抽第 0 秒。超时就取消，避免一条视频卡住后面的分类。
    private func requestVideoFirstFrame(for asset: PHAsset,
                                        deliveryMode: PHVideoRequestOptionsDeliveryMode,
                                        allowsNetwork: Bool) -> CGImage? {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = allowsNetwork
        options.deliveryMode = deliveryMode
        options.version = .current
        let semaphore = DispatchSemaphore(value: 0)
        var avAsset: AVAsset?
        var requestError: Error?
        let requestID = imageManager.requestAVAsset(forVideo: asset, options: options) { asset, _, info in
            if let error = info?[PHImageErrorKey] as? Error {
                requestError = error
            }
            let cancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
            if !cancelled {
                avAsset = asset
            }
            semaphore.signal()
        }
        let timeout = semaphore.wait(timeout: .now() + 20)
        if timeout == .timedOut {
            imageManager.cancelImageRequest(requestID)
            print("[SkyScan] 视频资源等待超时 \(asset.localIdentifier)")
            return nil
        }
        if let requestError {
            print("[SkyScan] 视频资源读取失败 \(asset.localIdentifier): \(requestError.localizedDescription)")
        }
        guard let avAsset else { return nil }
        return firstFrame(of: avAsset, identifier: asset.localIdentifier)
    }

    /// 第 0 秒、不容差，尽量就是文件开头那一帧。解码失败时再放宽到半秒内的最近一帧。
    private func firstFrame(of asset: AVAsset, identifier: String) -> CGImage? {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 256, height: 256)
        let start = CMTime(seconds: 0, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        do {
            return try generator.copyCGImage(at: start, actualTime: nil)
        } catch {
            generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
            do {
                return try generator.copyCGImage(at: start, actualTime: nil)
            } catch {
                print("[SkyScan] 视频首帧解码失败 \(identifier): \(error.localizedDescription)")
                return nil
            }
        }
    }

    /// 同步取图，回调留在调用它的分类线程上。异步请求会把每张照片的回调派回主线程，滑动就会卡。
    private func requestAnalysisImage(for asset: PHAsset) -> UIImage? {
        if PhotoLibraryPermission.isLimited {
            return requestLimitedAnalysisImage(for: asset)
        }
        return requestImageSync(
            for: asset,
            targetSize: CGSize(width: 256, height: 256),
            deliveryMode: .fastFormat,
            resizeMode: .fast,
            allowsNetwork: false
        )
    }

    /// 限制访问下 fastFormat 经常带 PHPhotosError 3303，新勾选的照片会一张都分析不成。
    /// 改走高清缩略图，并允许下载这张小图。同时只取一张，避免多路请求互相失败。
    private func requestLimitedAnalysisImage(for asset: PHAsset) -> UIImage? {
        let target = CGSize(width: 256, height: 256)
        if let image = requestImageSync(
            for: asset,
            targetSize: target,
            deliveryMode: .highQualityFormat,
            resizeMode: .fast,
            allowsNetwork: true
        ) {
            return image
        }
        if let image = requestImageSync(
            for: asset,
            targetSize: target,
            deliveryMode: .opportunistic,
            resizeMode: .fast,
            allowsNetwork: true
        ) {
            return image
        }
        if let image = requestImageDataSync(for: asset) {
            return image
        }
        print("[SkyScan] 限制访问下取图失败 \(asset.localIdentifier)，这张下次还会再试")
        return nil
    }

    /// 同步 requestImage。带错误或已取消的回调不能当成图，否则 3303 会把这张照片永远跳过。
    private func requestImageSync(for asset: PHAsset,
                                  targetSize: CGSize,
                                  deliveryMode: PHImageRequestOptionsDeliveryMode,
                                  resizeMode: PHImageRequestOptionsResizeMode,
                                  allowsNetwork: Bool) -> UIImage? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.deliveryMode = deliveryMode
        options.resizeMode = resizeMode
        options.isNetworkAccessAllowed = allowsNetwork
        options.version = .current
        var result: UIImage?
        imageManager.requestImage(
            for: asset,
            targetSize: targetSize,
            contentMode: .aspectFill,
            options: options
        ) { image, info in
            if info?[PHImageErrorKey] != nil { return }
            if let cancelled = info?[PHImageCancelledKey] as? Bool, cancelled { return }
            guard let image else { return }
            let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            if !degraded || result == nil {
                result = image
            }
        }
        return result
    }

    /// 缩略图都失败时，用原图数据再试一次。限制访问下这是新照片最后一条路。
    private func requestImageDataSync(for asset: PHAsset) -> UIImage? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.isNetworkAccessAllowed = true
        options.version = .current
        options.deliveryMode = .highQualityFormat
        var result: UIImage?
        imageManager.requestImageDataAndOrientation(for: asset, options: options) { data, _, _, info in
            if info?[PHImageErrorKey] != nil { return }
            if let cancelled = info?[PHImageCancelledKey] as? Bool, cancelled { return }
            guard let data, let image = UIImage(data: data) else { return }
            result = image
        }
        return result
    }

    private func isCurrent(_ token: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return token == generation
    }

    /// 只通知扫描开始、结束，以及滑动结束。命中一张不再通知，首页每 0.5 秒自己来取。
    private func broadcast(immediate: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if immediate {
                self.coalescedRefresh?.cancel()
                self.coalescedRefresh = nil
                NotificationCenter.default.post(name: .skyScanDidUpdate, object: nil)
                return
            }
            if self.coalescedRefresh != nil { return }
            let work = DispatchWorkItem { [weak self] in
                self?.coalescedRefresh = nil
                NotificationCenter.default.post(name: .skyScanDidUpdate, object: nil)
            }
            self.coalescedRefresh = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }

    private var coalescedRefresh: DispatchWorkItem?
}

/// 一张照片的 Vision 结果。失败时 success 为 false，不写入已分析照片。
private struct PhotoClassification {
    var success: Bool
    var kinds: [SkyKind]
    var labels: [String]

    static let failed = PhotoClassification(success: false, kinds: [], labels: [])
}

/// 分类队列写、扫描队列按顺序读。格子没结果时扫描队列会等一小会儿。
private final class ClassificationSlots {
    private var values: [PhotoClassification?]
    private let condition = NSCondition()

    init(count: Int) {
        values = Array(repeating: nil, count: count)
    }

    func set(_ value: PhotoClassification, at index: Int) {
        condition.lock()
        values[index] = value
        condition.signal()
        condition.unlock()
    }

    func value(at index: Int) -> PhotoClassification? {
        condition.lock()
        defer { condition.unlock() }
        guard values.indices.contains(index) else { return nil }
        return values[index]
    }

    /// 等到这一格有结果，或超时。超时后调用方再看要不要继续等。
    func waitUntilPresent(at index: Int, timeout: TimeInterval) {
        condition.lock()
        let deadline = Date().addingTimeInterval(timeout)
        while values.indices.contains(index), values[index] == nil {
            if !condition.wait(until: deadline) { break }
        }
        condition.unlock()
    }
}

/// 首页一次刷新要用的扫描结果。只含每张卡片上那几张预览，不是整组 id。
struct SkyHomeState {
    var year: Int
    var showsBlockingLoading: Bool
    var isSettled: Bool
    var counts: [SkyKind: Int]
    var previews: [SkyKind: [String]]
}

/// 文档里的 Vision 标签。一张照片最多只进一个类别。
enum SkyClassifier {

    /// 标签按文档原文精确匹配，避免 sun 被算进 sunset。
    private static let table: [(labels: Set<String>, kind: SkyKind)] = [
        (["rainbow"], .rainbow),
        (["night_sky", "moon"], .night),
        (["sunset_sunrise"], .riseSet),
        (["cloudy"], .cloudy),
        (["sky", "blue_sky", "sun"], .clear),
        (["haze", "lightning", "storm", "thunderstorm", "blizzard", "snow", "aurora"], .others)
    ]

    /// 同时命中多类时只留更具体的那个。晴空的 sky / sun 最泛，放在最后。
    private static let priority: [SkyKind] = [
        .rainbow, .night, .riseSet, .others, .cloudy, .clear
    ]

    /// 置信度够的标签先按类归堆，再按优先级只取一类。没命中就哪一类都不进。
    static func match(for observations: [VNClassificationObservation]) -> (kinds: [SkyKind], labels: [String]) {
        var hitsByKind: [SkyKind: [String]] = [:]
        var labels: [String] = []
        for row in table {
            var hits: [String] = []
            for item in observations {
                let id = item.identifier.lowercased()
                guard row.labels.contains(id), item.confidence >= 0.1 else { continue }
                if !hits.contains(id) { hits.append(id) }
            }
            guard !hits.isEmpty else { continue }
            hitsByKind[row.kind] = hits
            labels.append(contentsOf: hits)
        }
        guard let winner = priority.first(where: { hitsByKind[$0] != nil }) else {
            return ([], [])
        }
        return ([winner], labels)
    }

    /// 旧缓存里一张照片可能已经躺在多个类别。有标签就按标签重判，没有就按优先级留一个。
    static func preferred(among kinds: [SkyKind], labels: [String]) -> SkyKind? {
        let known = Set(kinds)
        guard !known.isEmpty else { return nil }
        let ids = Set(labels.map { $0.lowercased() })
        if !ids.isEmpty {
            for kind in priority {
                guard known.contains(kind),
                      let row = table.first(where: { $0.kind == kind }),
                      !row.labels.isDisjoint(with: ids) else { continue }
                return kind
            }
        }
        return priority.first { known.contains($0) }
    }
}

/// 已扫描年份、分类结果，以及每一年已经跑过 Vision 的照片 id（含不是天空的）。
/// 再次打开同一年时直接用分类结果，只对没分析过的新照片做 Vision。
private struct Disk: Codable {
    var lastScan: TimeInterval = 0
    var scannedYears: Set<Int> = []
    /// 年份 → 类别 rawValue → 照片 id，新的在前面
    var records: [String: [String: [String]]] = [:]
    /// 照片 id → 命中的 Vision identifier
    var labels: [String: [String]] = [:]
    /// 年份 → 已分析过的照片 id。旧缓存没有这份名单时，用当时的扫描时间补记，避免整年重扫。
    var analyzed: [String: [String]] = [:]

    /// 旧文件没有 analyzed。多出来的字段忽略，避免整份缓存作废后重扫。
    private struct Legacy: Codable {
        var lastScan: TimeInterval = 0
        var scannedYears: Set<Int> = []
        var records: [String: [String: [String]]] = [:]
        var labels: [String: [String]] = [:]
    }

    func labels(among ids: [String]) -> [String: [String]] {
        var map: [String: [String]] = [:]
        for id in ids {
            if let value = labels[id] { map[id] = value }
        }
        return map
    }

    mutating func mergeLabels(_ incoming: [String: [String]]) {
        for (id, value) in incoming {
            labels[id] = value
        }
    }

    func analyzedIds(for year: Int) -> Set<String> {
        Set(analyzed[String(year)] ?? [])
    }

    mutating func setAnalyzed(_ ids: Set<String>, year: Int) {
        analyzed[String(year)] = Array(ids)
    }

    /// 这一年缓存里有、但相册里已经没有的 id 去掉。其他年份不动。
    mutating func removeMissing(year: Int, stillPresent: Set<String>) -> Bool {
        let key = String(year)
        let known = Set(analyzed[key] ?? []).union(records[key]?.values.flatMap { $0 } ?? [])
        let gone = known.subtracting(stillPresent)
        guard !gone.isEmpty else { return false }
        remove(gone, years: [key])
        return true
    }

    /// 这些照片已删除：所有年份的分类、已分析名单和标签都去掉。
    mutating func remove(_ identifiers: Set<String>) {
        guard !identifiers.isEmpty else { return }
        remove(identifiers, years: Array(records.keys) + Array(analyzed.keys))
    }

    private mutating func remove(_ identifiers: Set<String>, years: [String]) {
        for year in Set(years) {
            if var rows = records[year] {
                for (kind, ids) in rows {
                    let kept = ids.filter { !identifiers.contains($0) }
                    if kept.count != ids.count { rows[kind] = kept }
                }
                records[year] = rows
            }
            if let ids = analyzed[year] {
                let kept = ids.filter { !identifiers.contains($0) }
                if kept.count != ids.count { analyzed[year] = kept }
            }
        }
        for id in identifiers {
            labels.removeValue(forKey: id)
        }
    }

    /// 每个年份里，同一张照片如果进了多个类别，只留优先级最高的那个，其余名单删掉。
    /// 名单里原来的顺序不动。没有重复时返回 false。
    mutating func collapseToSingleKind() -> Bool {
        var changed = false
        for year in Array(records.keys) {
            guard var rows = records[year] else { continue }
            var membership: [String: [SkyKind]] = [:]
            for (key, ids) in rows {
                guard let raw = Int(key), let kind = SkyKind(rawValue: raw) else { continue }
                for id in ids {
                    membership[id, default: []].append(kind)
                }
            }
            var drop: [SkyKind: Set<String>] = [:]
            for (id, kinds) in membership where kinds.count > 1 {
                guard let winner = SkyClassifier.preferred(among: kinds, labels: labels[id] ?? []) else { continue }
                for kind in kinds where kind != winner {
                    drop[kind, default: []].insert(id)
                }
            }
            guard !drop.isEmpty else { continue }
            for (kind, ids) in drop {
                let key = String(kind.rawValue)
                rows[key] = (rows[key] ?? []).filter { !ids.contains($0) }
            }
            records[year] = rows
            changed = true
        }
        return changed
    }

    func buckets(for year: Int) -> [SkyKind: [String]] {
        var result: [SkyKind: [String]] = [:]
        let rows = records[String(year)] ?? [:]
        for (key, ids) in rows {
            guard let raw = Int(key), let kind = SkyKind(rawValue: raw) else { continue }
            result[kind] = ids
        }
        return result
    }

    mutating func setBuckets(_ buckets: [SkyKind: [String]], year: Int) {
        var rows: [String: [String]] = [:]
        for (kind, ids) in buckets {
            rows[String(kind.rawValue)] = ids
        }
        records[String(year)] = rows
    }

    static func load() -> Disk {
        guard let data = try? Data(contentsOf: storeURL) else { return Disk() }
        let decoder = JSONDecoder()
        if let disk = try? decoder.decode(Disk.self, from: data) {
            return disk
        }
        // 旧缓存没有「已分析 id」。分类结果仍然能用，缺的名单等打开那一年再补。
        if let legacy = try? decoder.decode(Legacy.self, from: data) {
            var disk = Disk()
            disk.lastScan = legacy.lastScan
            disk.scannedYears = legacy.scannedYears
            disk.records = legacy.records
            disk.labels = legacy.labels
            return disk
        }
        print("[SkyScan] 读取扫描缓存失败，将重新扫描")
        return Disk()
    }

    @discardableResult
    func save() -> Bool {
        do {
            let folder = Self.storeURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(self)
            try data.write(to: Self.storeURL, options: .atomic)
            return true
        } catch {
            print("[SkyScan] 保存扫描缓存失败: \(error.localizedDescription)")
            return false
        }
    }

    private static var storeURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        // v3：每张照片带上命中的 Vision 标签。旧缓存没有这份数据。
        return base.appendingPathComponent("AiryGallery/sky_scan_v3.json")
    }
}
