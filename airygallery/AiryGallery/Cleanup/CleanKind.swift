//
//  CleanKind.swift
//  AiryGallery
//
//  5 类清理入口的统一描述，供一级页卡片与二级页详情共享。
//

import UIKit
import SwifterKnife

enum CleanKind: Int, CaseIterable {
    case similar      // 相似照片（分组）
    case duplicate    // 重复照片（分组）
    case blurry       // 模糊照片（网格）
    case largeVideo   // 大视频（网格）
    case screenshot   // 截图（网格）

    var title: String {
        switch self {
        case .similar: return "Similar Photos".aglocal
        case .duplicate: return "Duplicate Photos".aglocal
        case .blurry: return "Blurry Photos".aglocal
        case .largeVideo: return "Large Videos".aglocal
        case .screenshot: return "Screenshots".aglocal
        }
    }

    /// 是否为「分组」类型（相似 / 重复）；否则为平铺网格
    var isGrouped: Bool {
        self == .similar || self == .duplicate
    }

    /// 是否为视频类型
    var isVideo: Bool {
        self == .largeVideo
    }

    /// 二级页网格列数。模糊和大视频两列，其余三列。
    var gridColumns: Int {
        switch self {
        case .largeVideo, .blurry: return 2
        default: return 3
        }
    }

    /// 一级页和二级页共用的分类图标。
    var iconName: String {
        switch self {
        case .duplicate: return "ic_clean_duplicate"
        case .similar: return "ic_clean_similar"
        case .screenshot: return "ic_clean_screenshot"
        case .blurry: return "ic_clean_blur"
        case .largeVideo: return "ic_clean_video"
        }
    }

    /// 单位名词（用于 "X photos" / "X videos"）
    func unitName(count: Int) -> String {
        switch self {
        case .largeVideo: return (count == 1 ? "video" : "videos").aglocal
        default: return (count == 1 ? "photo" : "photos").aglocal
        }
    }

    // MARK: - 从快照读取该类数据

    /// 该类的文件数量
    func count(in snapshot: CleanSnapshot) -> Int {
        switch self {
        case .similar: return snapshot.similarPhotosCount
        case .duplicate: return snapshot.duplicatePhotosCount
        case .blurry: return snapshot.blurryPhotosCount
        case .largeVideo: return snapshot.largeVideosCount
        case .screenshot: return snapshot.screenshotsListCount
        }
    }

    /// 该类的占用字节
    func byteSize(in snapshot: CleanSnapshot) -> Int64 {
        switch self {
        case .similar: return snapshot.similarPhotosTotalBytes
        case .duplicate: return snapshot.duplicatePhotosTotalBytes
        case .blurry: return snapshot.blurryPhotosBytes
        case .largeVideo: return snapshot.largeVideosBytes
        case .screenshot: return snapshot.screenshotsBytes
        }
    }

    /// 一级页缩略图预览用的 identifier 列表（按需取前 N 个）
    /// - Note: 相似 / 重复按分析累积顺序从旧到新追加，取「尾部」= 最新得到的结果（与 TripAlbum 一致）
    func previewIdentifiers(in snapshot: CleanSnapshot, limit: Int) -> [String] {
        switch self {
        case .similar:
            // 时间窗从旧到新累积，取尾部 = 最近分析出的组
            return Array(snapshot.similarPhotos.suffix(limit).map { $0.representativeIdentifier })
        case .duplicate:
            // 已按创建时间倒序，取头部 = 最新组
            return Array(snapshot.duplicatePhotos.prefix(limit).map { $0.representativeIdentifier })
        case .blurry:
            // 已按创建时间倒序
            return Array(snapshot.blurryPhotos.prefix(limit).map { $0.identifier })
        case .largeVideo:
            // 已按文件大小降序；取靠前 = 当前最大的大视频结果
            return Array(snapshot.largeVideos.prefix(limit).map { $0.identifier })
        case .screenshot:
            // 已按创建时间倒序
            return Array(snapshot.screenshots.prefix(limit).map { $0.identifier })
        }
    }
}

// MARK: - 排序规则

enum CleanSort: Int, CaseIterable {
    case newest   // 按最新创建
    case oldest   // 按最旧创建
    case smallest // 按文件从小到大
    case largest  // 按文件从大到小

    var title: String {
        switch self {
        case .newest: return "Newest".aglocal
        case .oldest: return "Oldest".aglocal
        case .smallest: return "Smallest".aglocal
        case .largest: return "Largest".aglocal
        }
    }
}
