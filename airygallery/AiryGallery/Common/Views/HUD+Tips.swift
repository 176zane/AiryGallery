//
//  HUD+Tips.swift
//  Aipics
//
//  Created by 李阳 on 2022/11/08.
//

import UIKit
import SwifterKnife
import SnapKit

// MARK: - Tips
extension HUD {
    
    fileprivate class TipsView: HUD.BaseView {
        unowned var label: UILabel!
        override func setup() {
            super.setup()
            layer.cornerRadius = h12
            clipsToBounds = true
            
            let blurView = UIView.blur(.light, bgColor: .create("#220928", alpha: 0.6)).then {
                $0.isUserInteractionEnabled = false
                addSubview($0)
                $0.snp.makeConstraints { make in
                    make.edges.equalToSuperview()
                }
            }
            let margin = h12
            label = .bodyM.then {
                $0.textColor = .white 
                $0.numberOfLines = 0
                $0.textAlignment = .center
                blurView.contentView.addSubview($0)
                $0.snp.makeConstraints { make in
                    make.edges.equalToSuperview().inset(UIEdgeInsets(inset: margin))
                    make.width.lessThanOrEqualTo(Screen.width - 6 * margin)
                }
            }
        }
    }
    
    /// 带图标的 Tips 视图，参照 Figma 设计（上方图标 + 下方文案）
    fileprivate class IconTipsView: HUD.BaseView {
        unowned var label: UILabel!
        unowned var iconView: UIImageView!
        
        override func setup() {
            super.setup()
            backgroundColor = .white
            
            layer.cornerRadius = 24.fit
            clipsToBounds = true

            
            iconView = UIImageView().then {
                addSubview($0)
                $0.snp.makeConstraints { make in
                    make.centerX.equalToSuperview()
                    make.top.equalTo(20.fit)
                    make.size.equalTo(CGSize(width: 60.fit, height: 60.fit))
                }
            }
            
            label = .bodyM.then {
                $0.textColor = .black
                $0.font = .bold17
                $0.textAlignment = .center
                addSubview($0)
                $0.snp.makeConstraints { make in
                    make.top.equalTo(iconView.snp.bottom).offset(12.fit)
                    make.bottom.equalToSuperview().offset(-20.fit)
                    make.leading.trailing.inset(20.fit)
                }
            }
        }
    }
    
    enum Tips {
        enum Position {
            case belowStatusBar
            case belowNavBar
            case center
            case aboveTabbar
            case aboveHomeIndicator
        }
        private static var previousTips: UIView?
        static func show(_ title: String, _ position: Position = .center, completion: (() -> Void)? = nil, onTop: Bool = false) {
            guard var window = HUD.window, shouldShowTips else { return }
            if onTop {
                window = HUD.window(topLevel: true) ?? window
            }
            let tipView = TipsView()
            tipView.label.text = title
            
            previousTips?.removeFromSuperview()
            previousTips = tipView
            tipView.layer.zPosition = 100
            window.addSubview(tipView)
            tipView.snp.makeConstraints { make in
                make.centerX.equalToSuperview()
                switch position {
                case .belowStatusBar:
                    make.top.equalTo(Screen.safeAreaT)
                case .belowNavBar:
                    make.top.equalTo(Screen.navbarH)
                case .center:
                    make.centerY.equalToSuperview()
                case .aboveTabbar:
                    make.bottom.equalTo(-Screen.tabbarH)
                case .aboveHomeIndicator:
                    make.bottom.equalTo(-Screen.safeAreaB)
                }
            }
            DispatchQueue.main.after(2) { [weak tipView] in
                tipView?.removeFromSuperview()
                completion?()
                previousTips = nil
            }
        }
        
        /// 带图标的 Tips 展示（例如保存成功、AI 处理完成等），参照 Figma 设计
        static func showWithIcon(_ title: String,
                                 icon: UIImage?,
                                 _ position: Position = .center,
                                 completion: (() -> Void)? = nil,
                                 onTop: Bool = false) {
            guard var window = HUD.window, shouldShowTips else { return }
            if onTop {
                window = HUD.window(topLevel: true) ?? window
            }
            let tipView = IconTipsView()
            tipView.label.text = title
            tipView.iconView.image = icon
            
            previousTips?.removeFromSuperview()
            previousTips = tipView
            tipView.layer.zPosition = 100
            window.addSubview(tipView)
            tipView.snp.makeConstraints { make in
                make.centerX.equalToSuperview()
                switch position {
                case .belowStatusBar:
                    make.top.equalTo(Screen.safeAreaT)
                case .belowNavBar:
                    make.top.equalTo(Screen.navbarH)
                case .center:
                    make.centerY.equalToSuperview()
                case .aboveTabbar:
                    make.bottom.equalTo(-Screen.tabbarH)
                case .aboveHomeIndicator:
                    make.bottom.equalTo(-Screen.safeAreaB)
                }
            }
            DispatchQueue.main.after(2) { [weak tipView] in
                tipView?.removeFromSuperview()
                completion?()
                previousTips = nil
            }
        }
        static var shouldShowTips = true
        static var isShowing: Bool {
            previousTips != nil
        }
        static func dismiss() {
            previousTips?.removeSubviews()
            previousTips = nil
        }
    }
}

extension HUD.Tips {
    static func networkFail() { 
        HUD.Tips.show("no_network_desc".aglocal)
    }
}
