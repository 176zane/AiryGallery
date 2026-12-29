//
//  CleanListBuilder.swift
//  AiryGallery
//
//  清理二级页的数据模型与构建器：把快照中的分组/列表转换为带完整元数据的可选中项。
//

import UIKit
import Photos
import SwifterKnife

/// 二级页单条可清理项
struct CleanAssetItem {
    let identifier: String
    var byteSize: Int64
    let isVideo: Bool
    let duration: TimeInterval
    let creationTimestamp: TimeInterval
    /// 组内最佳（代表图），默认不勾选
    let isBest: Bool
    /// 系统相册已收藏（右下角爱心角标）
    let isFavorite: Bool
    /// 系统收藏 / 已编辑，受保护默认不勾选
    let isProtected: Bool
}

/// 二级页分组。相似/重复按组，截图按日期，模糊和大视频各一组。
struct CleanAssetGroup {
    /// 组标题，如 "6 photos" 或 "2026.09.24"
    var title: String
    var items: [CleanAssetItem]
}

enum CleanListBuilder {

    /// 从当前快照构建指定分类的分组数据，并补齐每条资源的精确元数据（后台线程调用）。
    /// - Returns: (分组数组, 默认勾选的 identifier 集合)
    static func build(category: CleanKind) -> (groups: [CleanAssetGroup], defaultSelected: Set<String>) {
        let snapshot = CleanScanEngine.shared.snapshot
        let favorites = CleanScanEngine.shared.favoriteIdentifiers
        let edited = CleanScanEngine.shared.editedIdentifiers
        let protectedIds = favorites.union(edited)

        // 收集所有 identifier，一次性 fetch PHAsset 补齐元数据
        var allIds: [String] = []
        switch category {
        case .similar: allIds = snapshot.similarPhotos.flatMap { $0.identifiers }
        case .duplicate: allIds = snapshot.duplicatePhotos.flatMap { $0.identifiers }
        case .blurry: allIds = snapshot.blurryPhotos.map { $0.identifier }
        case .largeVideo: allIds = snapshot.largeVideos.map { $0.identifier }
        case .screenshot: allIds = snapshot.screenshots.map { $0.identifier }
        }

        // 补齐字节大小
        let byteMap = CleanByteCache.shared.prefetch(identifiers: allIds)
        // 补齐 PHAsset 元数据
        var assetMap: [String: PHAsset] = [:]
        let fetch = PHAsset.fetchAssets(withLocalIdentifiers: allIds, options: nil)
        fetch.enumerateObjects { asset, _, _ in assetMap[asset.localIdentifier] = asset }

        func makeItem(_ id: String, isBest: Bool, fallbackBytes: Int64) -> CleanAssetItem {
            let asset = assetMap[id]
            let bytes = byteMap[id] ?? fallbackBytes
            // 优先读实时 PHAsset.isFavorite，保证详情页构建时与系统相册一致
            let isFavorite = asset?.isFavorite == true || favorites.contains(id)
            return CleanAssetItem(
                identifier: id,
                byteSize: bytes,
                isVideo: asset?.mediaType == .video,
                duration: asset?.duration ?? 0,
                creationTimestamp: asset?.creationDate?.timeIntervalSince1970 ?? 0,
                isBest: isBest,
                isFavorite: isFavorite,
                isProtected: protectedIds.contains(id)
            )
        }

        var groups: [CleanAssetGroup] = []
        var defaultSelected = Set<String>()

        switch category {
        case .similar, .duplicate:
            let sourceGroups: [(rep: String, ids: [String], repBytes: Int64, defaults: [String])]
            if category == .similar {
                sourceGroups = snapshot.similarPhotos.map {
                    ($0.representativeIdentifier, $0.identifiers, $0.representativeByteSize,
                     $0.defaultSelectedIdentifiers)
                }
            } else {
                sourceGroups = snapshot.duplicatePhotos.map { group in
                    (group.representativeIdentifier, group.identifiers, group.representativeByteSize,
                     group.identifiers.filter { id in id != group.representativeIdentifier && !protectedIds.contains(id) })
                }
            }
            for g in sourceGroups {
                var items: [CleanAssetItem] = []
                // Best（代表图）排在第一位
                items.append(makeItem(g.rep, isBest: true, fallbackBytes: g.repBytes))
                for id in g.ids where id != g.rep {
                    items.append(makeItem(id, isBest: false, fallbackBytes: g.repBytes))
                }
                let noun = category.unitName(count: items.count)
                groups.append(CleanAssetGroup(
                    title: "%d %@".aglocalFormat(with: items.count, noun),
                    items: items))
                defaultSelected.formUnion(g.defaults)
            }

        case .blurry, .largeVideo:
            let source: [(String, Int64)] = category == .blurry
                ? snapshot.blurryPhotos.map { ($0.identifier, $0.byteSize) }
                : snapshot.largeVideos.map { ($0.identifier, $0.byteSize) }
            let items = source.map { makeItem($0.0, isBest: false, fallbackBytes: $0.1) }
            if !items.isEmpty {
                let noun = category.unitName(count: items.count)
                groups = [CleanAssetGroup(
                    title: "%d %@".aglocalFormat(with: items.count, noun),
                    items: items)]
            }

        case .screenshot:
            let items = snapshot.screenshots.map {
                makeItem($0.identifier, isBest: false, fallbackBytes: $0.byteSize)
            }
            groups = screenshotGroups(items)
        }

        return (groups, defaultSelected)
    }

    /// 截图按拍摄日分组，新的日期在前。标题格式 2026.09.24。
    private static func screenshotGroups(_ items: [CleanAssetItem]) -> [CleanAssetGroup] {
        guard !items.isEmpty else { return [] }
        let calendar = Calendar.current
        var buckets: [Date: [CleanAssetItem]] = [:]
        for item in items {
            let date = item.creationTimestamp > 0
                ? Date(timeIntervalSince1970: item.creationTimestamp)
                : Date(timeIntervalSince1970: 0)
            let day = calendar.startOfDay(for: date)
            buckets[day, default: []].append(item)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy.MM.dd"
        return buckets.keys.sorted(by: >).map { day in
            CleanAssetGroup(title: formatter.string(from: day), items: buckets[day] ?? [])
        }
    }

    /// 对平铺列表的项按排序规则排序
    static func sort(items: [CleanAssetItem], by option: CleanSort) -> [CleanAssetItem] {
        switch option {
        case .newest: return items.sorted { $0.creationTimestamp > $1.creationTimestamp }
        case .oldest: return items.sorted { $0.creationTimestamp < $1.creationTimestamp }
        case .smallest: return items.sorted { $0.byteSize < $1.byteSize }
        case .largest: return items.sorted { $0.byteSize > $1.byteSize }
        }
    }

    /// 对分组按排序规则排序（以每组代表项为准），组内保持 Best 优先
    static func sort(groups: [CleanAssetGroup], by option: CleanSort) -> [CleanAssetGroup] {
        func key(_ g: CleanAssetGroup) -> (Double, Int64) {
            let best = g.items.first
            return (best?.creationTimestamp ?? 0, g.items.reduce(Int64(0)) { $0 + $1.byteSize })
        }
        switch option {
        case .newest: return groups.sorted { key($0).0 > key($1).0 }
        case .oldest: return groups.sorted { key($0).0 < key($1).0 }
        case .smallest: return groups.sorted { key($0).1 < key($1).1 }
        case .largest: return groups.sorted { key($0).1 > key($1).1 }
        }
    }
}
