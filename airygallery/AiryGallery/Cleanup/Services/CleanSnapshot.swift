//
//  CleanSnapshot.swift
//  AiryGallery
//
//  相册清理分析（相似 / 重复 / 模糊照片、大视频、截图）的数据模型 + 持久化。
//  分析逻辑参考 TripAlbum 的清理模块实现。
//

import Foundation

// MARK: - 分组 / 单条结果模型

/// 相似照片 / 相似截图组（基于 pHash + 二次校验聚合）
struct SimilarCluster: Codable, Equatable {
    /// 代表图（保留的「最好」一张）的 localIdentifier
    let representativeIdentifier: String
    /// 组内所有资源的 localIdentifier（含代表图）
    let identifiers: [String]
    /// 组内所有资源总占用字节
    let totalByteSize: Int64
    /// 代表图占用字节
    let representativeByteSize: Int64
    /// 分析阶段推荐默认选中（建议删除）的 identifier 列表。
    /// 通常为除代表图与「收藏 / 已编辑」之外的所有资源。
    let defaultSelectedIdentifiers: [String]

    init(representativeIdentifier: String,
         identifiers: [String],
         totalByteSize: Int64,
         representativeByteSize: Int64,
         defaultSelectedIdentifiers: [String]? = nil) {
        self.representativeIdentifier = representativeIdentifier
        self.identifiers = identifiers
        self.totalByteSize = totalByteSize
        self.representativeByteSize = representativeByteSize
        self.defaultSelectedIdentifiers = defaultSelectedIdentifiers
            ?? identifiers.filter { $0 != representativeIdentifier }
    }

    enum CodingKeys: String, CodingKey {
        case representativeIdentifier, identifiers, totalByteSize, representativeByteSize
        case defaultSelectedIdentifiers
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // 先解码到局部常量，避免闭包在 self 未完成初始化时隐式捕获 self
        let repId = try c.decode(String.self, forKey: .representativeIdentifier)
        let ids = try c.decode([String].self, forKey: .identifiers)
        representativeIdentifier = repId
        identifiers = ids
        totalByteSize = try c.decode(Int64.self, forKey: .totalByteSize)
        representativeByteSize = try c.decode(Int64.self, forKey: .representativeByteSize)
        if let ds = try c.decodeIfPresent([String].self, forKey: .defaultSelectedIdentifiers) {
            defaultSelectedIdentifiers = ds
        } else {
            defaultSelectedIdentifiers = ids.filter { $0 != repId }
        }
    }
}

/// 重复照片组：基于元数据完全一致（byteSize + creationDate ms 精度）
struct DuplicateCluster: Codable, Equatable {
    let representativeIdentifier: String
    let identifiers: [String]
    let totalByteSize: Int64
    let representativeByteSize: Int64
}

/// 模糊照片条目（|Laplacian| 真方差低于阈值，对齐 TidyAlbums）
struct BlurryAsset: Codable, Equatable {
    let identifier: String
    let byteSize: Int64
    /// |Laplacian| 统计方差（越小越模糊；阈值 280）
    let sharpness: Double
    let creationTimestamp: TimeInterval
}

/// 大视频条目（仅按文件大小阈值筛选）
struct LargeVideoAsset: Codable, Equatable {
    let identifier: String
    let byteSize: Int64
    /// 视频时长（秒；获取失败时为 0）
    let duration: TimeInterval
    let creationTimestamp: TimeInterval
}

/// 单条资源信息（用于「截图」等无分组列表）
struct ScreenshotAsset: Codable, Equatable {
    let identifier: String
    let byteSize: Int64
    let creationTimestamp: TimeInterval
}

// MARK: - 总快照（线程安全由 CleanScanEngine 保证）

struct CleanSnapshot: Codable {
    /// 分析已启动但尚未完成全部阶段
    var isAnalyzing: Bool = false
    /// 是否完成全部阶段（true = 最终结果；false = 中间结果）
    var isCompleted: Bool = false
    /// 最近一次写入快照的时间（用于轮询判断是否更新）
    var lastUpdatedTimestamp: TimeInterval = 0
    /// 资源总数（分类阶段后填充）
    var totalAssets: Int = 0
    /// 已分析数（进度估算，非精确）
    var processedAssets: Int = 0

    // 设备存储
    var totalDeviceBytes: Int64 = 0
    var usedDeviceBytes: Int64 = 0

    // 相册总量（张数）。删除同步和总数仍用张数。
    var photoCount: Int = 0
    var videoCount: Int = 0
    var screenshotCount: Int = 0

    /// 全部照片（不含截图）占用的字节。存储卡「照片」用这个，不用张数。
    var photoBytes: Int64 = 0
    /// 全部视频占用的字节。存储卡「视频」用这个，不是「大视频」子集。
    var videoBytes: Int64 = 0
    /// 全部截图占用的字节。
    var screenshotBytes: Int64 = 0
    /// 三类体积是否已经算完。没算完时存储卡显示「--」，避免先闪一排 0 KB。
    var mediaBytesReady: Bool = false

    // 分析结果
    var similarPhotos: [SimilarCluster] = []
    var duplicatePhotos: [DuplicateCluster] = []
    var blurryPhotos: [BlurryAsset] = []
    var largeVideos: [LargeVideoAsset] = []
    var screenshots: [ScreenshotAsset] = []

    init() {}

    // 体积字段是后加的。旧的 clean_snapshot.json 没有这几项，缺了就当 0，不能让整份快照解码失败。
    enum CodingKeys: String, CodingKey {
        case isAnalyzing, isCompleted, lastUpdatedTimestamp, totalAssets, processedAssets
        case totalDeviceBytes, usedDeviceBytes
        case photoCount, videoCount, screenshotCount
        case photoBytes, videoBytes, screenshotBytes, mediaBytesReady
        case similarPhotos, duplicatePhotos, blurryPhotos, largeVideos, screenshots
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isAnalyzing = try c.decodeIfPresent(Bool.self, forKey: .isAnalyzing) ?? false
        isCompleted = try c.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
        lastUpdatedTimestamp = try c.decodeIfPresent(TimeInterval.self, forKey: .lastUpdatedTimestamp) ?? 0
        totalAssets = try c.decodeIfPresent(Int.self, forKey: .totalAssets) ?? 0
        processedAssets = try c.decodeIfPresent(Int.self, forKey: .processedAssets) ?? 0
        totalDeviceBytes = try c.decodeIfPresent(Int64.self, forKey: .totalDeviceBytes) ?? 0
        usedDeviceBytes = try c.decodeIfPresent(Int64.self, forKey: .usedDeviceBytes) ?? 0
        photoCount = try c.decodeIfPresent(Int.self, forKey: .photoCount) ?? 0
        videoCount = try c.decodeIfPresent(Int.self, forKey: .videoCount) ?? 0
        screenshotCount = try c.decodeIfPresent(Int.self, forKey: .screenshotCount) ?? 0
        photoBytes = try c.decodeIfPresent(Int64.self, forKey: .photoBytes) ?? 0
        videoBytes = try c.decodeIfPresent(Int64.self, forKey: .videoBytes) ?? 0
        screenshotBytes = try c.decodeIfPresent(Int64.self, forKey: .screenshotBytes) ?? 0
        mediaBytesReady = try c.decodeIfPresent(Bool.self, forKey: .mediaBytesReady) ?? false
        similarPhotos = try c.decodeIfPresent([SimilarCluster].self, forKey: .similarPhotos) ?? []
        duplicatePhotos = try c.decodeIfPresent([DuplicateCluster].self, forKey: .duplicatePhotos) ?? []
        blurryPhotos = try c.decodeIfPresent([BlurryAsset].self, forKey: .blurryPhotos) ?? []
        largeVideos = try c.decodeIfPresent([LargeVideoAsset].self, forKey: .largeVideos) ?? []
        screenshots = try c.decodeIfPresent([ScreenshotAsset].self, forKey: .screenshots) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(isAnalyzing, forKey: .isAnalyzing)
        try c.encode(isCompleted, forKey: .isCompleted)
        try c.encode(lastUpdatedTimestamp, forKey: .lastUpdatedTimestamp)
        try c.encode(totalAssets, forKey: .totalAssets)
        try c.encode(processedAssets, forKey: .processedAssets)
        try c.encode(totalDeviceBytes, forKey: .totalDeviceBytes)
        try c.encode(usedDeviceBytes, forKey: .usedDeviceBytes)
        try c.encode(photoCount, forKey: .photoCount)
        try c.encode(videoCount, forKey: .videoCount)
        try c.encode(screenshotCount, forKey: .screenshotCount)
        try c.encode(photoBytes, forKey: .photoBytes)
        try c.encode(videoBytes, forKey: .videoBytes)
        try c.encode(screenshotBytes, forKey: .screenshotBytes)
        try c.encode(mediaBytesReady, forKey: .mediaBytesReady)
        try c.encode(similarPhotos, forKey: .similarPhotos)
        try c.encode(duplicatePhotos, forKey: .duplicatePhotos)
        try c.encode(blurryPhotos, forKey: .blurryPhotos)
        try c.encode(largeVideos, forKey: .largeVideos)
        try c.encode(screenshots, forKey: .screenshots)
    }
}

extension CleanSnapshot {

    static let empty = CleanSnapshot()

    // MARK: 冗余字节（保留 1 张代表项，其余可删部分）

    var similarPhotosRedundantBytes: Int64 {
        similarPhotos.reduce(Int64(0)) { $0 + max($1.totalByteSize - $1.representativeByteSize, 0) }
    }
    var duplicatePhotosRedundantBytes: Int64 {
        duplicatePhotos.reduce(Int64(0)) { $0 + max($1.totalByteSize - $1.representativeByteSize, 0) }
    }

    // MARK: 每类总占用（用于卡片展示）

    var similarPhotosTotalBytes: Int64 {
        similarPhotos.reduce(Int64(0)) { $0 + $1.totalByteSize }
    }
    var duplicatePhotosTotalBytes: Int64 {
        duplicatePhotos.reduce(Int64(0)) { $0 + $1.totalByteSize }
    }
    var blurryPhotosBytes: Int64 {
        blurryPhotos.reduce(Int64(0)) { $0 + $1.byteSize }
    }
    var largeVideosBytes: Int64 {
        largeVideos.reduce(Int64(0)) { $0 + $1.byteSize }
    }
    var screenshotsBytes: Int64 {
        screenshots.reduce(Int64(0)) { $0 + $1.byteSize }
    }

    // MARK: 各类文件数量

    var similarPhotosCount: Int {
        similarPhotos.reduce(0) { $0 + $1.identifiers.count }
    }
    var duplicatePhotosCount: Int {
        duplicatePhotos.reduce(0) { $0 + $1.identifiers.count }
    }
    var blurryPhotosCount: Int { blurryPhotos.count }
    var largeVideosCount: Int { largeVideos.count }
    var screenshotsListCount: Int { screenshots.count }
}

// MARK: - 持久化（单文件 JSON）

enum CleanSnapshotStore {
    private static var fileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("clean_snapshot.json")
    }

    static func save(_ snapshot: CleanSnapshot) {
        do {
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("[CleanSnapshotStore] save failed: \(error)")
        }
    }

    static func load() -> CleanSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(CleanSnapshot.self, from: data)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

// MARK: - 通知

extension Notification.Name {
    /// `CleanScanEngine` 在每个阶段结束 / 全部完成时发送
    static let cleanScanDidUpdate = Notification.Name("cleanScanDidUpdate")
    /// 某一清理分类分析完成；`userInfo["category"]` 为 `CleanKind.rawValue`
    static let cleanKindDidFinish = Notification.Name("cleanKindDidFinish")
}
