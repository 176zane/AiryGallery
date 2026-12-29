//
//  UIFont+Add.swift
//  Aipics
//
//  Created by 李阳 on 2022/11/08.
//

import UIKit
import SwifterKnife

extension UIFont {

    // 这些快捷字号都走 Nunito。字号只在 Theme.Font 里做一次 .fit，这里不要再套一次。

    static var system12: UIFont { Theme.Font.regular(12) }
    static var system14: UIFont { Theme.Font.regular(14) }
    static var system16: UIFont { Theme.Font.regular(16) }
    static var system18: UIFont { Theme.Font.regular(18) }
    static var system20: UIFont { Theme.Font.regular(20) }

    static var regular10: UIFont { Theme.Font.regular(10) }
    static var regular12: UIFont { Theme.Font.regular(12) }
    static var regular14: UIFont { Theme.Font.regular(14) }
    static var regular16: UIFont { Theme.Font.regular(16) }
    static var regular17: UIFont { Theme.Font.regular(17) }
    static var regular18: UIFont { Theme.Font.regular(18) }
    static var regular26: UIFont { Theme.Font.regular(26) }

    static var semibold12: UIFont { Theme.Font.semibold(12) }
    static var semibold14: UIFont { Theme.Font.semibold(14) }
    static var semibold16: UIFont { Theme.Font.semibold(16) }
    static var semibold17: UIFont { Theme.Font.semibold(17) }
    static var semibold18: UIFont { Theme.Font.semibold(18) }
    static var semibold20: UIFont { Theme.Font.semibold(20) }
    static var semibold22: UIFont { Theme.Font.semibold(22) }

    static var medium10: UIFont { Theme.Font.medium(10) }
    static var medium12: UIFont { Theme.Font.medium(12) }
    static var medium14: UIFont { Theme.Font.medium(14) }
    static var medium16: UIFont { Theme.Font.medium(16) }
    static var medium17: UIFont { Theme.Font.medium(17) }
    static var medium18: UIFont { Theme.Font.medium(18) }
    static var medium20: UIFont { Theme.Font.medium(20) }

    static var bold12: UIFont { Theme.Font.bold(12) }
    static var bold13: UIFont { Theme.Font.bold(13) }
    static var bold14: UIFont { Theme.Font.bold(14) }
    static var bold16: UIFont { Theme.Font.bold(16) }
    static var bold17: UIFont { Theme.Font.bold(17) }
    static var bold18: UIFont { Theme.Font.bold(18) }
    static var bold20: UIFont { Theme.Font.bold(20) }
    static var bold24: UIFont { Theme.Font.bold(24) }
    static var bold26: UIFont { Theme.Font.bold(26) }
    static var bold28: UIFont { Theme.Font.bold(28) }
    static var bold30: UIFont { Theme.Font.bold(30) }
    static var bold32: UIFont { Theme.Font.bold(32) }
    static var bold34: UIFont { Theme.Font.bold(34) }
    static var bold36: UIFont { Theme.Font.bold(36) }
    static var bold44: UIFont { Theme.Font.bold(44) }

    /// 字库没有斜体，用 Nunito Bold。
    static var italic28: UIFont { Theme.Font.bold(28) }

    /// 旧接口。工程里已经不用 Bakbak One，这里改成 Nunito Bold，避免再引出另一种字体。
    static func bakbakOne(size: CGFloat) -> UIFont {
        Theme.Font.bold(size)
    }
}
