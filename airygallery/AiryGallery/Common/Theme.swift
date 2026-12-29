//
//  Theme.swift
//  litegallery
//
//  全局设计规范：对齐 Figma liteGallery（主色 #6C63FF、手写标题、卡片阴影）。
//

import UIKit
import CoreText
import SwifterKnife

enum Theme {

    // MARK: - 颜色（来自 Figma AI SCAN）

    enum Color {
        /// 主强调色（清理页蓝 #5082FF）
        static let accent = UIColor(hex: 0x5082FF)
        /// 浅蓝底（空态缩略图 / 权限条）
        static let accentSoft = UIColor(hex: 0xEAF3FD)
        /// 二级页胶囊按钮底
        static let accentPill = UIColor(hex: 0xD6E6FF)
        /// Best 角标
        static let bestBadge = UIColor(hex: 0xFFCF13)
        /// 组头未选中边框
        static let checkBorder = UIColor(hex: 0xC9D4E8)
        /// 组头「All」文案
        static let textAll = UIColor(hex: 0x828FA1)
        /// 进度条轨道
        static let progressTrack = UIColor(hex: 0xF4F9FC)
        /// 进度条描边
        static let progressBorder = UIColor(hex: 0xA7CAFF).withAlphaComponent(0.7)
        /// 页面背景
        static let background = UIColor(hex: 0xF4F9FF)
        static let backgroundTop = UIColor(hex: 0xF7FBFF)
        /// 卡片
        static let card = UIColor.white.withAlphaComponent(0.9)
        /// 主文字（Figma sky-ink）
        static let textPrimary = UIColor(hex: 0x141C52)
        /// 次要文字
        static let textSecondary = UIColor(hex: 0x828FA1)
        /// 说明文字
        static let textTertiary = UIColor(hex: 0x828FA1)
        /// 更淡的单位文字
        static let textMuted = UIColor(hex: 0x828FA1)
        /// 空态文案
        static let emptyText = UIColor(hex: 0x83A0DB).withAlphaComponent(0.8)
        /// 空态占位底
        static let emptyFill = UIColor(hex: 0xEAF3FD)
        /// 分隔线
        static let separator = UIColor(hex: 0xE6EEF8)
        /// 删除
        static let danger = UIColor(hex: 0xFF3B30)
        /// 卡片阴影
        static let cardShadow = UIColor(hex: 0x5B8ED5).withAlphaComponent(0.15)

        // MARK: 引导页仍使用的黄色

        static let foodPrimary = UIColor(hex: 0xFFD21B)
        static let foodSoft = UIColor(hex: 0xFFEB73)
    }

    // MARK: - 字体
    //
    // 设计稿（Figma 1043:6988）用 Nunito。字库只有 Medium / SemiBold / Bold / ExtraBold，
    // 没有 Regular，regular 落到 Medium。heavy 落到 ExtraBold。

    enum Font {
        /// 字库没有 Regular，用 Medium。
        static func regular(_ size: CGFloat) -> UIFont { face("Nunito-Medium", size: size, fallback: .medium) }
        static func medium(_ size: CGFloat) -> UIFont { face("Nunito-Medium", size: size, fallback: .medium) }
        static func semibold(_ size: CGFloat) -> UIFont { face("Nunito-SemiBold", size: size, fallback: .semibold) }
        static func bold(_ size: CGFloat) -> UIFont { face("Nunito-Bold", size: size, fallback: .bold) }
        /// 字库没有 Heavy / Black，用 ExtraBold。
        static func heavy(_ size: CGFloat) -> UIFont { face("Nunito-ExtraBold", size: size, fallback: .heavy) }

        /// 以前英文标题用手写体 Kalam。现在全项目统一 Nunito ExtraBold。
        static func handwritten(_ size: CGFloat) -> UIFont { heavy(size) }

        /// 按 PostScript 名取 Nunito。没注册成功时回退同字重的系统字体，并打日志。
        /// Nunito 没有阿拉伯字母。系统语言是阿拉伯语时直接用系统字体，否则文案会变成方框。
        private static func face(_ name: String, size: CGFloat, fallback: UIFont.Weight) -> UIFont {
            registerIfNeeded()
            let scaled = size.fit
            if prefersArabicScript {
                return .systemFont(ofSize: scaled, weight: fallback)
            }
            if let font = UIFont(name: name, size: scaled) {
                return font
            }
            print("[Theme] 字体 \(name) 没加载，回退系统字体")
            return .systemFont(ofSize: scaled, weight: fallback)
        }

        /// 只看应用实际会用的语言。阿拉伯语排在英文后面时这里仍是英文，继续用 Nunito。
        private static var prefersArabicScript: Bool {
            let code = Bundle.main.preferredLocalizations.first ?? ""
            return code.hasPrefix("ar")
        }

        private static var didRegister = false

        /// Info.plist 的路径和同步目录实际拷进包里的路径可能对不上，启动时按文件再注册一次。
        private static func registerIfNeeded() {
            guard !didRegister else { return }
            didRegister = true
            let files = ["Nunito-Medium", "Nunito-SemiBold", "Nunito-Bold", "Nunito-ExtraBold"]
            for file in files {
                guard let url = bundleURL(forFont: file) else {
                    print("[Theme] 包里找不到 \(file).ttf")
                    continue
                }
                var error: Unmanaged<CFError>?
                if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
                    let message = error?.takeRetainedValue().localizedDescription ?? "未知错误"
                    // 已经由 Info.plist 注册过时会报重复，不影响使用。
                    print("[Theme] 注册 \(file) 没成功: \(message)")
                }
            }
        }

        private static func bundleURL(forFont name: String) -> URL? {
            let bundle = Bundle.main
            if let url = bundle.url(forResource: name, withExtension: "ttf", subdirectory: "Resources/Fonts") {
                return url
            }
            if let url = bundle.url(forResource: name, withExtension: "ttf") {
                return url
            }
            return bundle.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts")
        }
    }

    enum Metric {
        static let pageInset: CGFloat = 24
        static let cardRadius: CGFloat = 24
        static let halfCardRadius: CGFloat = 24
        static let thumbRadius: CGFloat = 10
        static let pillRadius: CGFloat = 16
        static let thumbSize: CGFloat = 74
        static let thumbSpacing: CGFloat = 6
    }
}
