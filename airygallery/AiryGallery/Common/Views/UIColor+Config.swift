//
//  UIColor+Config.swift
//  litegallery
//
//  业务色板与 Screen 高度配置。
//  hex 使用 SwifterKnife 的 `UIColor.create`（非可选），避免 `init?(hexString:)` 解包错误。
//

import UIKit
import SwifterKnife

extension UIColor {
    static var albumBlur: UIColor {
        UIColor.create("#220928", alpha: 0.1)
    }

    static var mainTxtColor: UIColor {
        UIColor.create("#0F172A")
    }

    static var mainBlue: UIColor {
        UIColor.create("#4E87FA")
    }

    static var mainBlue5: UIColor {
        UIColor.create("#4E87FA", alpha: 0.05)
    }

    static var mainBlue10: UIColor {
        UIColor.create("#4E87FA", alpha: 0.1)
    }

    static var mainGray: UIColor {
        UIColor.create("#12415F")
    }

    static var mainGray5: UIColor {
        UIColor.create("#12415F", alpha: 0.05)
    }

    static var mainGray20: UIColor {
        UIColor.create("#12415F", alpha: 0.2)
    }

    static var mainGray40: UIColor {
        UIColor.create("#12415F", alpha: 0.4)
    }

    static var mainGray60: UIColor {
        UIColor.create("#12415F", alpha: 0.6)
    }

    static var mainGray80: UIColor {
        UIColor.create("#12415F", alpha: 0.8)
    }

    static var bgGray: UIColor {
        UIColor.create("#D4DAE3")
    }

    static var bg: UIColor {
        UIColor.create("#F4F9FF")
    }

    static var original: UIColor {
        UIColor.create("#2B0507")
    }
    static var original5: UIColor {
        UIColor.create("#2B0507", alpha: 0.05)
    }
    static var original10: UIColor {
        UIColor.create("#2B0507", alpha: 0.1)
    }
    static var original20: UIColor {
        UIColor.create("#2B0507", alpha: 0.2)
    }
    static var original25: UIColor {
        UIColor.create("#2B0507", alpha: 0.25)
    }
    static var original30: UIColor {
        UIColor.create("#2B0507", alpha: 0.3)
    }
    static var original40: UIColor {
        UIColor.create("#2B0507", alpha: 0.4)
    }
    static var original60: UIColor {
        UIColor.create("#2B0507", alpha: 0.6)
    }
    static var original80: UIColor {
        UIColor.create("#2B0507", alpha: 0.8)
    }

    static var accentRed: UIColor {
        UIColor.create("#EB868C")
    }
    static var accentRed10: UIColor {
        UIColor.create("#EB868C", alpha: 0.1)
    }

    static var bg50: UIColor {
        UIColor.create("#F3F1F1", alpha: 0.5)
    }
    static var bg80: UIColor {
        UIColor.create("#F3F1F1", alpha: 0.8)
    }

    static var subscribeColor: UIColor {
        UIColor.create("#F85866")
    }

    static var subscribeColor15: UIColor {
        UIColor.create("#F85866", alpha: 0.15)
    }

    static var subscribeColor20: UIColor {
        UIColor.create("#F85866", alpha: 0.2)
    }

    static var cardBg: UIColor {
        UIColor.create("#F2ECEC", alpha: 0.44)
    }

    static var mask: UIColor {
        UIColor.create("#2F1517", alpha: 0.3)
    }

    static var secondary: UIColor {
        UIColor.create("#9980B2")
    }
    static var secondary60: UIColor {
        UIColor.create("#9980B2", alpha: 0.6)
    }
    static var secondary40: UIColor {
        UIColor.create("#9980B2", alpha: 0.4)
    }
    static var secondary15: UIColor {
        UIColor.create("#9980B2", alpha: 0.15)
    }
    static var secondary20: UIColor {
        UIColor.create("#9980B2", alpha: 0.2)
    }

    /// 辅助主色，通常用在重要按钮上
    static var gradient1: [UIColor] {
        [UIColor.create("#F85858"),
         UIColor.create("#F85858"),
         UIColor.create("#F85858")]
    }
    /// 当需要更多颜色辅助界面视觉时使用
    static var gradient2: [UIColor] {
        [UIColor.create("#7E00E0"),
         UIColor.create("#627BFF"),
         UIColor.create("#84FFE9")]
    }
    /// 当需要更多颜色辅助界面视觉时使用
    static var gradient3: [UIColor] {
        [UIColor.create("#FF4409"),
         UIColor.create("#FFB21D"),
         UIColor.create("#FFEE41")]
    }
}

extension UIColor {
    convenience init?(gradient colors: [CGColor], locations: [NSNumber], startPoint: CGPoint, endPoint: CGPoint, size: CGSize) {
        let gradientLayer = CAGradientLayer()
        gradientLayer.frame = CGRect(origin: .zero, size: size)
        gradientLayer.colors = colors
        gradientLayer.locations = locations
        gradientLayer.startPoint = startPoint
        gradientLayer.endPoint = endPoint

        UIGraphicsBeginImageContextWithOptions(size, false, 0)
        guard let context = UIGraphicsGetCurrentContext() else { return nil }
        gradientLayer.render(in: context)
        guard let image = UIGraphicsGetImageFromCurrentImageContext() else { return nil }
        UIGraphicsEndImageContext()

        self.init(patternImage: image)
    }
}

extension Screen {
    /// 写入项目自定义导航栏 / TabBar 内容高度。
    /// SwifterKnife 已提供 `tabbarH` / `navbarH` / `navbarCenterY`，不可重复声明；
    /// 在设计稿基准宽设置后调用，使 `Screen.tabbarH = safeAreaB + 84.fit`，
    /// `Screen.navbarH = safeAreaT + 48`，`navbarCenterY = safeAreaT + 24`。
    static func applyLiteGalleryMetrics() {
        _tabbarH = 84.fit
        _navbarH = 48
    }
}
