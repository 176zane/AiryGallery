//
//  CleanHashStore.swift
//  AiryGallery
//
//  感知哈希（pHash）服务：基于 DCT 的 64 位感知哈希 + 汉明距离 + 颜色直方图二次校验。
//  用于相似照片 / 相似视频（第一帧）/ 相似截图的相似度判定。
//  分析逻辑参考 TripAlbum 的清理模块实现。
//

import UIKit
import CoreGraphics
import Accelerate

final class CleanHashStore {

    static let shared = CleanHashStore()

    /// pHash / 直方图共用的光栅边长
    static let analysisGraySide = 32
    /// 直方图每通道 bin 数（R / G / B 各一份，共 3 × binCount 维）
    static let histogramBinCount = 16
    /// 直方图相关系数阈值：高于该值才认定为相似
    static let histogramSimilarityThreshold: Double = 0.85

    /// 缓存 DCT plan，dimension 固定为 32 无需反复构建。
    /// 用 let 而非 lazy var：特征提取会多线程并发调用，lazy 的首次初始化存在竞态；
    /// setup 对象在 execute 期间只读，多线程共享执行是安全的。
    private let cachedDCT32: vDSP.DCT? = vDSP.DCT(count: 32, transformType: .II)

    private init() {}

    // MARK: - 感知哈希算法

    /// 一次 RGB 光栅化同时产出 pHash 与 RGB 直方图。
    /// 相似分析里两者都要用，合并后每张照片只绘制一次，避免重复解码。
    func features(for image: UIImage) -> (hash: UInt64, histogram: [Double])? {
        let side = Self.analysisGraySide
        guard let rgba = rgbaPixels(from: image, side: side) else { return nil }

        let pixelCount = side * side
        let binCount = Self.histogramBinCount
        let binWidth = 256 / binCount
        var gray = [UInt8](repeating: 0, count: pixelCount)
        var histogram = [Double](repeating: 0, count: binCount * 3)

        for i in 0..<pixelCount {
            let base = i * 4
            let r = Int(rgba[base]), g = Int(rgba[base + 1]), b = Int(rgba[base + 2])
            gray[i] = UInt8(clamping: (299 * r + 587 * g + 114 * b) / 1000)
            histogram[min(r / binWidth, binCount - 1)] += 1
            histogram[binCount + min(g / binWidth, binCount - 1)] += 1
            histogram[binCount * 2 + min(b / binWidth, binCount - 1)] += 1
        }

        guard let hash = hash(fromGrayPixels: gray, side: side) else { return nil }
        let total = Double(pixelCount)
        return (hash, histogram.map { $0 / total })
    }

    /// 计算两个哈希值的汉明距离（0-64，值越小越相似）
    func hammingDistance(_ hash1: UInt64, _ hash2: UInt64) -> Int {
        let xor = hash1 ^ hash2
        return xor.nonzeroBitCount
    }

    // MARK: - 直方图相似度

    /// 两个已算好的直方图之间的相关系数（-1~1，越大越相似）。
    /// 传入预存直方图即可，无需再解码图片或重算 pHash。
    func histogramCorrelation(_ hist1: [Double], _ hist2: [Double]) -> Double {
        guard hist1.count == hist2.count, !hist1.isEmpty else { return 0 }

        var sum1: Double = 0, sum2: Double = 0, sum1Sq: Double = 0, sum2Sq: Double = 0, pSum: Double = 0
        for i in 0..<hist1.count {
            sum1 += hist1[i]
            sum2 += hist2[i]
            sum1Sq += hist1[i] * hist1[i]
            sum2Sq += hist2[i] * hist2[i]
            pSum += hist1[i] * hist2[i]
        }

        let n = Double(hist1.count)
        let num = pSum - (sum1 * sum2 / n)
        let den = sqrt((sum1Sq - sum1 * sum1 / n) * (sum2Sq - sum2 * sum2 / n))
        if den == 0 { return 0 }
        return num / den
    }

    // MARK: - 光栅化

    /// 把图像一次性绘制成 side×side 的 RGBA 像素，灰度与直方图都从这一份数据派生
    private func rgbaPixels(from image: UIImage, side: Int) -> [UInt8]? {
        guard let cgImage = image.cgImage, side > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress,
                width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? buffer : nil
    }

    // MARK: - DCT 感知哈希实现

    private func hash(fromGrayPixels pixelData: [UInt8], side: Int) -> UInt64? {
        guard let dctCoefficients = perform2DDCT(on: pixelData, dimension: side) else {
            return nil
        }

        // 取左上角 8x8 低频系数
        var lowFrequencyCoefficients: [Float] = []
        lowFrequencyCoefficients.reserveCapacity(64)
        for row in 0..<8 {
            for col in 0..<8 {
                lowFrequencyCoefficients.append(dctCoefficients[row * side + col])
            }
        }

        // 去掉 DC 分量后求均值，逐位比较生成哈希
        let coefficientsWithoutDC = Array(lowFrequencyCoefficients.dropFirst())
        guard !coefficientsWithoutDC.isEmpty else { return nil }
        let average = coefficientsWithoutDC.reduce(0, +) / Float(coefficientsWithoutDC.count)

        var hash: UInt64 = 0
        for (index, value) in lowFrequencyCoefficients.enumerated() {
            if index == 0 { continue }
            if value > average {
                hash |= (1 << (63 - index))
            }
        }
        return hash
    }

    private func perform2DDCT(on pixelData: [UInt8], dimension: Int) -> [Float]? {
        guard let dct = (dimension == 32) ? cachedDCT32 : vDSP.DCT(count: dimension, transformType: .II) else {
            return nil
        }

        var workingBuffer = pixelData.map { Float($0) }
        var resultBuffer = [Float](repeating: 0, count: dimension * dimension)

        // 逐行 DCT
        for row in 0..<dimension {
            let offset = row * dimension
            let rowInput = Array(workingBuffer[offset..<(offset + dimension)])
            var rowOutput = [Float](repeating: 0, count: dimension)
            dct.transform(rowInput, result: &rowOutput)
            for i in 0..<dimension {
                workingBuffer[offset + i] = rowOutput[i]
            }
        }

        // 逐列 DCT
        for col in 0..<dimension {
            var columnInput = [Float](repeating: 0, count: dimension)
            for row in 0..<dimension {
                columnInput[row] = workingBuffer[row * dimension + col]
            }
            var columnOutput = [Float](repeating: 0, count: dimension)
            dct.transform(columnInput, result: &columnOutput)
            for row in 0..<dimension {
                resultBuffer[row * dimension + col] = columnOutput[row]
            }
        }

        return resultBuffer
    }
}
