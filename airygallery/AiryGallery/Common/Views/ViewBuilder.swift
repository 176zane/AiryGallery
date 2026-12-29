//
//  ViewBuilder.swift
//  Toonpics
//
//  Created by 李阳 on 2022/4/28.
//

import UIKit
import SnapKit
import SwifterKnife
import YYKit

extension UILabel {
    private static func create(_ font: UIFont) -> UILabel {
        UILabel().then { this in
            this.textColor = .mainTxtColor
            this.font = font
        }
    }
    /// 32 B
    static var headline: UILabel {
        create(.bold32)
    }
    /// 30B
    static var displayM: UILabel {
        create(.bold30)
    }
    /// 24 B
    static var display: UILabel {
        create(.bold24)
    }
    /// 20 B
    static var title: UILabel {
        create(.bold20)
    }
    /// 18 B
    static var titleM: UILabel {
        create(.bold18)
    }
    /// 16 B
    static var subTitleM: UILabel {
        create(.bold16)
    }
    /// 14 B
    static var subTitleS: UILabel {
        create(.bold14)
    }
    /// 18 R
    static var bodyL: UILabel {
        create(.regular18)
    }
    /// 16 R
    static var bodyM: UILabel {
        create(.regular16)
    }
    /// 14 R
    static var bodyS: UILabel {
        create(.regular14)
    }
    /// 12 R
    static var captionM: UILabel {
        create(.regular12)
    }
    /// 10 R
    static var captionS: UILabel {
        create(.regular10)
    }
}
 

extension UIButton {
    /// 次级页返回按钮。
    /// `ic_back` 是 44pt 的整颗按钮（白圆 + 箭头），调用方约束成 44.fit 即可。
    /// 不要再铺半透明圆底、描边或阴影，否则会和切图叠成两层圆。
    static func secondaryBack(target: Any?, action: Selector) -> UIButton {
        let button = UIButton(type: .custom)
        let image = UIImage(named: "ic_back")
        if image == nil {
            print("[Nav] ic_back 资源缺失，次级页没有返回图标")
        }
        button.setBackgroundImage(image, for: .normal)
        button.adjustsImageWhenHighlighted = false
        button.accessibilityLabel = "Back".aglocal
        if let target {
            button.addTarget(target, action: action, for: .touchUpInside)
        }
        return button
    }

    static func darkBack(_ target: UIViewController,
                         _ selector: Selector) -> UIButton {
        UIButton().then { btn in
            btn.setImage(.darkBack, for: .normal)
            btn.addTarget(target, action: selector, for: .touchUpInside)
        }
    }
    static func lightBack(_ target: UIViewController,
                         _ selector: Selector) -> UIButton {
        UIButton().then { btn in
            btn.setImage(.lightBack, for: .normal)
            btn.addTarget(target, action: selector, for: .touchUpInside)
        }
    }
}
import SnapKit
import SwifterKnife
import YYKit

extension UIView { 
    func addBorder(c: UIColor = .original,
                   r: CGFloat = h18,
                   w: CGFloat = 2) {
        layer.masksToBounds = true
        layer.cornerRadius = r
        layer.borderColor = c.cgColor
        layer.borderWidth = w
    }
    func addCorner(r: CGFloat = h18) {
        layer.masksToBounds = true
        layer.cornerRadius = r 
    }
    
    static func blur(_ style: UIBlurEffect.Style = .extraLight,
                     bgColor: UIColor? = nil) -> UIVisualEffectView {
        // 为兼容历史调用保留参数，但统一采用 TripVC 的模糊视觉规范
        _ = style
        let view = UIVisualEffectView(effect: UIBlurEffect(style: .light))
        let tintView = UIView()
        tintView.backgroundColor = (bgColor ?? UIColor.white.withAlphaComponent(0.7))
        tintView.isUserInteractionEnabled = false
        view.contentView.addSubview(tintView)
        tintView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        view.layer.shadowColor = UIColor.create("#0E0E22", alpha: 0.12).cgColor
        view.layer.shadowOffset = CGSize(width: 0, height: 8.fit)
        view.layer.shadowRadius = 8.fit
        view.layer.shadowOpacity = 1
        return view
    }
    /// 使其不容易被压缩或拉伸，变得坚硬
    func makeContentHard() {
        snp.contentHuggingHorizontalPriority = 400
        snp.contentCompressionResistanceHorizontalPriority = 900
    }
}

extension UIImageView {
    func makeVerticalFit() {
        guard let img = image,
            let _ = superview else { return }
        let s = img.size
        if s.isEmpty { return }
        snp.makeConstraints { make in
            make.hwRatioEqualTo(s.hwRatio)
        }
    }
    func makeHorizontalFit() {
        guard let img = image,
            let _ = superview else { return }
        let s = img.size
        if s.isEmpty { return }
        snp.makeConstraints { make in
            make.whRatioEqualTo(s.whRatio)
        }
    }
}

extension UIButton {
    static func gradient(_ image: UIImage?) -> GradientButton {
        GradientButton().then {
            $0.imgView.image = image
        }
    }
    static func gradient(_ title: String) -> GradientButton {
        GradientButton().then {
            $0.label.text = title
        }
    }
    static func border(_ image: UIImage?) -> UIButton {
        UIButton().then {
            $0.addBorder(c: .original60)
            $0.setImage(image, for: .normal)
        }
    }
    static func border(_ title: String) -> UIButton {
        UIButton().then {
            $0.addBorder(c: .original60)
            $0.setTitle(title, for: .normal)
            $0.titleLabel?.font = .bold18
            $0.setTitleColor(.original, for: .normal)
        }
    }
}

extension UIImage {
    static var darkBack: UIImage? {
        UIImage(named: "ic_back")
    }
    static var lightBack: UIImage? {
        UIImage(named: "ic_back")
    }
    
    static var darkClose: UIImage? {
        UIImage(named: "ic_close")
    }
    static var lightClose: UIImage? {
        UIImage(named: "btn_cancel_dark")
    }
    static var grayClose: UIImage? {
        UIImage(named: "btn_cancel_gray")
    }
    
    static var confirm: UIImage? {
        UIImage(named: "btn_confirm")
    }
}
extension UIImageView {
    
    static var bg: UIImageView {
        UIImageView().then {
            $0.image = UIImage(named: "bg")
        }
    }
}

extension UIImageView {
    func setUrlString(_ string: String?, placeholder: UIImage? = nil, completion: YYWebImageCompletionBlock? = nil) {
        if let str = string, !str.isEmpty, let url = URL(string: str) {
            setImageWith(url, placeholder: placeholder, completion: completion)
        } else {
            image = placeholder
        }
    }
}

extension UIScrollView {
    static var common: UIScrollView {
        UIScrollView().then { s in
            s.showsVerticalScrollIndicator = false
            s.showsHorizontalScrollIndicator = false
            s.contentInsetAdjustmentBehavior = .never
            s.alwaysBounceVertical = true
            s.backgroundColor = .clear
        }
    }
}

extension UICollectionView {

    /// 第 index 页在内容坐标系里的 x。
    /// 阿拉伯语若仍把分页翻过来，第 0 页不在 x = 0，用 cell 的真实位置，不要用下标乘宽度。
    func pageOffsetX(forItem index: Int) -> CGFloat {
        layoutIfNeeded()
        let width = bounds.width
        guard width > 1, index >= 0 else { return 0 }
        let path = IndexPath(item: index, section: 0)
        if let frame = collectionViewLayout.layoutAttributesForItem(at: path)?.frame {
            return frame.minX
        }
        return CGFloat(index) * width
    }

    /// 当前停在屏幕中间的那一页。滑停后用它刷新缩略图描边。
    func pageItemNearestCenter(count: Int) -> Int {
        guard count > 0, bounds.width > 1 else { return 0 }
        layoutIfNeeded()
        let centerX = contentOffset.x + bounds.width / 2
        var nearest = 0
        var nearestDistance = CGFloat.greatestFiniteMagnitude
        for item in 0..<count {
            let path = IndexPath(item: item, section: 0)
            guard let frame = collectionViewLayout.layoutAttributesForItem(at: path)?.frame else { continue }
            let distance = abs(frame.midX - centerX)
            if distance < nearestDistance {
                nearestDistance = distance
                nearest = item
            }
        }
        return nearest
    }
}

/// 底部蒙层 + 自定义内容区（原实现为泛型 `BlurBottomView<V: UIView>`，在 Swift 6.2.4 上会触发编译器 EarlyPerfInliner 崩溃，故改为非泛型）。
final class BlurBottomView: BaseView {
    convenience init(
        content: UIView,
        safeArea: Bool = true,
        imgName: String = "portrait_mask_aiart_describe_bottom",
        config: (UIView) -> Void
    ) {
        self.init(frame: .zero)
        backgroundColor = .clear

        if safeArea {
            UIView().do {
                $0.backgroundColor = .white
                addSubview($0)
                $0.snp.makeConstraints { make in
                    make.leading.trailing.bottom.equalToSuperview()
                    make.height.equalTo(Screen.safeAreaB)
                }
            }
        }

        let imgView = UIImageView().then {
            if !imgName.isEmpty {
                $0.image = UIImage(contentsOfFile: imgName)
            }
            $0.isUserInteractionEnabled = true
            addSubview($0)
            $0.snp.makeConstraints { make in
                make.leading.trailing.top.equalToSuperview()
                make.bottom.equalToSuperview().offset(safeArea ? -Screen.safeAreaB : 0)
            }
        }

        content.do {
            imgView.addSubview($0)
            config($0)
        }
    }
}
