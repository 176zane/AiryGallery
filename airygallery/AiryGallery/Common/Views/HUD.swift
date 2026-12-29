//
//  HUD.swift
//  Aipics
//
//  Created by 李阳 on 2022/11/08.
//

import UIKit
import SwifterKnife

enum HUD {
    static var window: UIWindow? {
        UIApplication.shared.delegate?.window ?? nil
    }
    static func window(topLevel: Bool = false) -> UIWindow? {
        if topLevel {
//            if !adWindow.isHidden { return adWindow }
            if !SubManager.window.isHidden {
                return SubManager.window
            }
        }
        return UIApplication.shared.delegate?.window ?? nil
    }
    class BaseView: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            setup()
        }
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }
        func setup () {}
        deinit {
            Console.log("\(type(of: self)) deinit")
        }
    }
    
     final class MaskView: UIView {
        enum Style {
            case plain
            case blur(UIBlurEffect.Style)
        }
        var tapAction: ((MaskView) -> Void)?
        convenience init(style: Style, tapAction: ((MaskView) -> Void)? = nil) {
            self.init(frame: .zero)
            self.tapAction = tapAction
            if case let .blur(s) = style {
                backgroundColor = UIColor(gray: 255, alpha: 0.3)
                let blurView = UIVisualEffectView(effect: UIBlurEffect(style: s))
                blurView.alpha = 0.99
                blurView.frame = bounds
                insertSubview(blurView, at: 0)
            } else {
                backgroundColor = UIColor(gray: 0, alpha: 0.4)
            }
        }
        
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            tapAction?(self)
        }
    }

    /// 全局 Loading 遮罩（订阅 / 购买等流程使用）
    enum Loading {
        private static var hostView: UIView?

        /// 展示小型无文案 Loading（转圈）
        static func showSmallWithoutTip() {
            dismiss()
            guard let window = HUD.window(topLevel: true) ?? HUD.window else { return }
            let mask = UIView(frame: window.bounds)
            mask.backgroundColor = UIColor(white: 0, alpha: 0.25)
            mask.autoresizingMask = [.flexibleWidth, .flexibleHeight]

            let indicator = UIActivityIndicatorView(style: .large)
            indicator.color = .white
            indicator.translatesAutoresizingMaskIntoConstraints = false
            indicator.startAnimating()
            mask.addSubview(indicator)
            NSLayoutConstraint.activate([
                indicator.centerXAnchor.constraint(equalTo: mask.centerXAnchor),
                indicator.centerYAnchor.constraint(equalTo: mask.centerYAnchor)
            ])

            window.addSubview(mask)
            hostView = mask
        }

        static func dismiss() {
            hostView?.removeFromSuperview()
            hostView = nil
        }
    }
}

