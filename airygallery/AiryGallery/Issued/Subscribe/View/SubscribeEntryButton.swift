//
//  SubscribeEntryButton.swift
//  AiryGallery
//
//  三个一级页右上角、设置按钮左侧的订阅入口（Figma 1151:6858）。
//  图标用现成的 btn_vip：白底圆和皇冠已经画在一张图里，不要再套一层底。
//

import UIKit
import SnapKit
import SwifterKnife

/// 右上角会员按钮。已订阅后隐藏，所在的横向栈会把空位收回。
final class SubscribeEntryButton: UIImageView {

    /// 设计稿边长。资源是正方形，按这个尺寸等比放下即可。
    static let side: CGFloat = 36
    /// 和设置按钮之间的间距，对应设计稿里两个 36pt 圆相距 8pt。
    static let gap: CGFloat = 8

    convenience init() {
        self.init(frame: .zero)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        let icon = UIImage(named: "btn_vip")
        image = icon
        if icon == nil {
            // 没有图时按钮仍占位、仍可点，避免布局突然少一块却没人知道原因。
            print("[Subscribe] btn_vip 资源缺失，右上角订阅按钮没有图标")
        }
        contentMode = .scaleAspectFit
        isUserInteractionEnabled = true
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Subscribe".aglocal
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(openSubscribe)))
        // 低于必选优先级：已订阅被栈藏起来时，栈要把宽度收成 0，不能和这里打架。
        snp.makeConstraints { make in
            make.size.equalTo(Self.side.fit).priority(.high)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) 未实现")
    }

    /// 订阅在左，设置在右。三个一级页共用这一行，避免各自算一遍间距。
    func placed(before settings: UIView) -> UIStackView {
        let row = UIStackView(arrangedSubviews: [self, settings])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = Self.gap.fit
        refresh()
        return row
    }

    /// 已订阅不再显示。切回页面、以及订阅页关掉之后都要再看一次。
    func refresh() {
        isHidden = IAP.isPurchased
    }

    @objc private func openSubscribe() {
        // upperRight 就是「一级页右上角会员按钮」这个场景。
        let opened = SubManager.show(from: .upperRight) { [weak self] _ in
            self?.refresh()
        }
        if !opened {
            // 已经是会员时按钮会在 refresh 里消失。打不开的其他原因（开关关闭、没配价格）留在日志里。
            print("[Subscribe] 右上角订阅页没有打开。已订阅会藏起按钮；否则检查场景 upperRight 的开关和价格")
            refresh()
        }
    }
}
