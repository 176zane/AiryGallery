//
//  Language.swift
//  litegallery
//
//  本地化便捷 API：英文原文即 key，通过 `.aglocal` / `.aglocalFormat` 取当前语言文案。
//

import Foundation
import SwifterKnife

extension LocalizedKeyRepresentable {

    /// 跟随系统语言（NSLocalizedString），英文原文作 key。
    /// 文案在 `en.lproj`，翻译在 `zh-Hant`、`ja`、`ko`、`fr`、`es`、`de`、`pt`、`ru`、`it`、`ar`。
    /// 葡萄牙语用欧洲葡语；`zh-TW` / `zh-HK` 回退到繁体。没有简体中文包。阿拉伯语从右向左。
    /// - Note: 不用 `i18n`/`Lan.main.current`：其会把首次匹配结果写入 UserDefaults，
    ///   且对 `zh-TW` / `zh-HK` → `zh-Hant` 的回退不如系统本地化完善。
    var aglocal: String {
        localized
    }



    /// 带参数的本地化格式化（对应 Localizable.strings 中的 `%@` / `%d` 等）
    /// - Important: 翻译若调整参数顺序，须用位置占位符（如 `%2$@…%1$d`），
    ///   不可直接对调 `%d` / `%@`，否则 `String(format:)` 会因类型不匹配崩溃。
    func aglocalFormat(with args: CVarArg...) -> String {
        String(format: localized, arguments: args)
    }

 
}
