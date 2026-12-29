//
//  CleanBlurMeter.swift
//  AiryGallery
//
//  模糊检测：
//  - 请求约 192 缩略图，再归一到最长边 ≤128
//  - DeviceGray 0～255 上计算 |Laplacian| 的真方差
//  - 方差 < 280 视为模糊
//

import Foundation
import Photos
import UIKit

enum CleanBlurMeter {

    /// 分析专用。界面缩略图走 PHCachingImageManager，不要和默认 manager 挤在一起。
    private static let analysisManager = PHImageManager()
    /// PH 请求目标尺寸（与 Tidy 一致）
    static let analysisRequestSize = CGSize(width: 192, height: 192)
    /// 计算前归一化最长边
    static let normalizedAnalysisSize: CGFloat = 128.0
    /// 模糊阈值：|Laplacian| 方差低于该值视为模糊
    static let blurThreshold: Double = 280.0
    /// 低纹理护栏：画面本身灰度标准差低于该值时不判模糊。
    /// 纯色墙、雪地、天空这类照片方差天然很低，并非拍虚。
    static let minContrastStdDev: Double = 18.0
    /// 曝光护栏：平均灰度落在该区间外不判模糊（纯黑 / 过曝方差同样天然很低）
    static let validLuminanceRange: ClosedRange<Double> = 24.0...236.0

    // MARK: - 取图

    /// 同步取分析用图（供清理扫描使用）。
    /// - 全量授权：`fastFormat` 缩略图（快），失败再降级原图数据
    /// - Limited：`fastFormat` 常报 PHPhotosError 3303，改走高清缩略图 + 原图数据兜底
    ///   （与 FoodRecognitionService 同源策略，避免相似/模糊特征提取失败）
    static func requestAnalysisImageSync(for asset: PHAsset) -> UIImage? {
        if PhotoLibraryPermission.isLimited {
            return requestAnalysisImageSyncForLimitedAccess(for: asset)
        }
        return requestAnalysisImageSyncForFullAccess(for: asset)
    }

    // MARK: 全量授权取图

    /// 全量访问：系统预生成缩略图即可满足 pHash(32×32) / 模糊(128×128)
    private static func requestAnalysisImageSyncForFullAccess(for asset: PHAsset) -> UIImage? {
        if let image = requestImageSync(
            for: asset,
            targetSize: analysisRequestSize,
            deliveryMode: .fastFormat,
            resizeMode: .fast
        ) {
            return image
        }
        // fastFormat 偶发取不到（iCloud / 解码失败），降级到原图数据
        return requestImageDataSync(for: asset)
    }

    // MARK: Limited 授权取图

    /// Limited 访问：优先高清缩略图，再 opportunistic，最后原图数据
    private static func requestAnalysisImageSyncForLimitedAccess(for asset: PHAsset) -> UIImage? {
        if let image = requestImageSync(
            for: asset,
            targetSize: analysisRequestSize,
            deliveryMode: .highQualityFormat,
            resizeMode: .fast
        ) {
            return image
        }
        if let image = requestImageSync(
            for: asset,
            targetSize: analysisRequestSize,
            deliveryMode: .opportunistic,
            resizeMode: .fast
        ) {
            return image
        }
        if let image = requestImageDataSync(for: asset) {
            return image
        }
        // 最后尝试最大尺寸高清请求
        return requestImageSync(
            for: asset,
            targetSize: PHImageManagerMaximumSize,
            deliveryMode: .highQualityFormat,
            resizeMode: .none
        )
    }

    /// 同步 `requestImage`：忽略错误回调，优先保留非 degraded 结果
    private static func requestImageSync(
        for asset: PHAsset,
        targetSize: CGSize,
        deliveryMode: PHImageRequestOptionsDeliveryMode,
        resizeMode: PHImageRequestOptionsResizeMode
    ) -> UIImage? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.deliveryMode = deliveryMode
        options.resizeMode = resizeMode
        options.isNetworkAccessAllowed = true
        options.version = .current

        var result: UIImage?
        analysisManager.requestImage(
            for: asset,
            targetSize: targetSize,
            contentMode: .aspectFit,
            options: options
        ) { image, info in
            // Limited 下 fastFormat 等模式常带 PHImageErrorKey(3303)，不可采信
            if info?[PHImageErrorKey] != nil { return }
            if let cancelled = info?[PHImageCancelledKey] as? Bool, cancelled { return }
            guard let image else { return }
            let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            if !isDegraded || result == nil {
                result = image
            }
        }
        return result
    }

    /// 同步拉取原图数据并解码（缩略图路径失败时的兜底）
    private static func requestImageDataSync(for asset: PHAsset) -> UIImage? {
        let dataOptions = PHImageRequestOptions()
        dataOptions.isSynchronous = true
        dataOptions.deliveryMode = .highQualityFormat
        dataOptions.isNetworkAccessAllowed = true
        dataOptions.version = .current
        var result: UIImage?
        analysisManager.requestImageDataAndOrientation(for: asset, options: dataOptions) { data, _, _, info in
            if info?[PHImageErrorKey] != nil { return }
            if let data { result = UIImage(data: data) }
        }
        return result
    }

    // MARK: - 判定

    /// 高频像素阈值：单像素 |Laplacian| 超过该值视为「有明确纹理/对焦」
    static let highFreqPixelThreshold: Double = 30.0
    /// 高频像素占比上限：超过该比例说明画面有对焦区域（浅景深/运动模糊主体清晰），不应判模糊
    static let maxHighFreqRatioForBlurry: Double = 0.08

    // MARK: 分区方差配置
    /// 分区网格边长（4×4 = 16 个区块）
    static let regionGridSize = 4
    /// 单区块「清晰」判定阈值（高于全局 blurThreshold 以排除边界噪声）
    static let regionFocusedThreshold: Double = 400.0
    /// 清晰区块最少数量：达到该数量即认为画面存在有意对焦区域，不判模糊
    static let minFocusedRegionCount = 2

    /// 一次光栅化得到的模糊相关指标
    struct BlurMetrics {
        /// |Laplacian| 的统计方差，越小越模糊
        let variance: Double
        /// 平均灰度（0~255）
        let luminance: Double
        /// 灰度标准差（0~255），衡量画面本身的信息量
        let contrastStdDev: Double
        /// 高频像素占比（|Laplacian| > 阈值的像素百分比）
        let highFreqRatio: Double
        /// 方差达到「清晰」阈值的区块数量（4×4 网格中）
        let focusedRegionCount: Int

        /// 是否判为模糊：低方差 + 排除低纹理 + 排除曝光异常 + 排除有对焦区域的照片
        var isBlurry: Bool {
            guard variance < blurThreshold else { return false }
            guard contrastStdDev >= minContrastStdDev else { return false }
            guard validLuminanceRange.contains(luminance) else { return false }
            // 高频像素占比高说明存在清晰对焦区域（浅景深人像、微距等），不判模糊
            guard highFreqRatio < maxHighFreqRatioForBlurry else { return false }
            // 分区检测：若有足够数量的区块清晰度达标，说明存在对焦主体（浅景深/微距/局部运动模糊）
            guard focusedRegionCount < minFocusedRegionCount else { return false }
            return true
        }
    }

    /// 一次光栅化算出方差 / 平均亮度 / 对比度标准差
    static func calculateBlurMetrics(
        for image: UIImage,
        normalizedSize: CGFloat = normalizedAnalysisSize
    ) -> BlurMetrics? {
        autoreleasepool {
            guard let cgImage = image.cgImage else { return nil }

            let imageRect = CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height)
            guard imageRect.width > 2, imageRect.height > 2 else { return nil }

            let scale = min(normalizedSize / imageRect.width, normalizedSize / imageRect.height, 1.0)
            let scaledWidth = Int(imageRect.width * scale)
            let scaledHeight = Int(imageRect.height * scale)

            guard scaledWidth > 2, scaledHeight > 2 else { return nil }

            let colorSpace = CGColorSpaceCreateDeviceGray()
            var pixelData = [UInt8](repeating: 0, count: scaledWidth * scaledHeight)

            guard let context = CGContext(
                data: &pixelData,
                width: scaledWidth,
                height: scaledHeight,
                bitsPerComponent: 8,
                bytesPerRow: scaledWidth,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else {
                return nil
            }

            context.interpolationQuality = .medium
            context.translateBy(x: 0, y: CGFloat(scaledHeight))
            context.scaleBy(x: 1.0, y: -1.0)
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: scaledWidth, height: scaledHeight))

            var sum = 0.0
            var sumSquares = 0.0
            var sampleCount = 0
            var graySum = 0.0
            var graySumSquares = 0.0
            var highFreqCount = 0

            // 分区统计（4×4 网格，在同一趟像素遍历中收集，零额外渲染开销）
            let grid = regionGridSize
            let totalBlocks = grid * grid
            let innerWidth = scaledWidth - 2
            let innerHeight = scaledHeight - 2
            var blockSum = [Double](repeating: 0, count: totalBlocks)
            var blockSumSq = [Double](repeating: 0, count: totalBlocks)
            var blockCount = [Int](repeating: 0, count: totalBlocks)

            for y in 1..<(scaledHeight - 1) {
                let blockRow = min((y - 1) * grid / innerHeight, grid - 1)
                for x in 1..<(scaledWidth - 1) {
                    let center = Double(pixelData[y * scaledWidth + x])
                    let left = Double(pixelData[y * scaledWidth + (x - 1)])
                    let right = Double(pixelData[y * scaledWidth + (x + 1)])
                    let top = Double(pixelData[(y - 1) * scaledWidth + x])
                    let bottom = Double(pixelData[(y + 1) * scaledWidth + x])

                    let laplacian = abs((4.0 * center) - left - right - top - bottom)
                    sum += laplacian
                    sumSquares += laplacian * laplacian
                    sampleCount += 1
                    if laplacian > highFreqPixelThreshold { highFreqCount += 1 }

                    graySum += center
                    graySumSquares += center * center

                    let blockCol = min((x - 1) * grid / innerWidth, grid - 1)
                    let blockIdx = blockRow * grid + blockCol
                    blockSum[blockIdx] += laplacian
                    blockSumSq[blockIdx] += laplacian * laplacian
                    blockCount[blockIdx] += 1
                }
            }

            guard sampleCount > 0 else { return nil }

            let count = Double(sampleCount)
            let mean = sum / count
            let variance = max(0.0, (sumSquares / count) - (mean * mean))

            let grayMean = graySum / count
            let grayVariance = max(0.0, (graySumSquares / count) - (grayMean * grayMean))

            // 统计清晰区块数量
            var focusedBlocks = 0
            for i in 0..<totalBlocks {
                guard blockCount[i] > 0 else { continue }
                let bCount = Double(blockCount[i])
                let bMean = blockSum[i] / bCount
                let bVariance = max(0.0, blockSumSq[i] / bCount - bMean * bMean)
                if bVariance >= regionFocusedThreshold { focusedBlocks += 1 }
            }

            return BlurMetrics(variance: variance,
                               luminance: grayMean,
                               contrastStdDev: sqrt(grayVariance),
                               highFreqRatio: Double(highFreqCount) / count,
                               focusedRegionCount: focusedBlocks)
        }
    }
}
