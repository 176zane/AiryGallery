//
//  Formatters.swift
//  litegallery
//
//  统一的数值 / 时间格式化工具。
//

import Foundation
import SwifterKnife

enum Formatters {

    /// 字节数格式化为易读字符串（如 "9.7 GB"、"121.4 MB"、"0 KB"），容量数字固定 1 位小数
    static func byteSize(_ bytes: Int64) -> String {
        // 不用 ByteCountFormatter：其小数位不稳定（常出现两位），产品要求 1 位小数
        if bytes <= 0 { return "0 KB".aglocal }
        let gb = Double(bytes) / 1_000_000_000
        if gb >= 1 {
            return String(format: "%.1f GB".aglocal, gb)
        }
        let mb = Double(bytes) / 1_000_000
        if mb >= 1 {
            return String(format: "%.1f MB".aglocal, mb)
        }
        let kb = Double(bytes) / 1_000
        return String(format: "%.0f KB".aglocal, max(kb, 1))
    }

    /// 首页展示：整 GB / MB 去掉无意义的「.0」（200.0 GB → 200 GB）
    static func displayByteSize(_ bytes: Int64) -> String {
        byteSize(bytes).replacingOccurrences(of: ".0 ", with: " ")
    }

    /// 详情顶栏紧凑体积（Figma: "3.5M" / "300K"）
    static func compactByteSize(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0K".aglocal }
        let gb = Double(bytes) / 1_000_000_000
        if gb >= 1 {
            let text = String(format: (gb >= 10 ? "%.0fG" : "%.1fG").aglocal, gb)
            return text.replacingOccurrences(of: ".0G", with: "G")
        }
        let mb = Double(bytes) / 1_000_000
        if mb >= 1 {
            let text = String(format: (mb >= 10 ? "%.0fM" : "%.1fM").aglocal, mb)
            return text.replacingOccurrences(of: ".0M", with: "M")
        }
        let kb = Double(bytes) / 1_000
        return String(format: "%.0fK".aglocal, max(kb, 1))
    }

    /// 千分位数字（如 "1,284"）
    static func count(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// 视频时长格式化为 "mm:ss"（超过 1 小时显示 "h:mm:ss"）
    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}
