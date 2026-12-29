//
//  RoundedLayer.swift
//  Aipics
//
//  Created by 李阳 on 2022/11/16.
//

import UIKit
import SwifterKnife
import SnapKit
import YYKit
struct RectCorner {
    let topLeft: CGFloat
    let topRight: CGFloat
    let bottomLeft: CGFloat
    let bottomRight: CGFloat
}
extension RectCorner: SwiftyAdaptable {
    func adaptive(tramsform: (CGFloat) -> CGFloat) -> RectCorner {
        .init(topLeft: tramsform(topLeft),
              topRight: tramsform(topRight),
              bottomLeft: tramsform(bottomLeft),
              bottomRight: tramsform(bottomRight))
    }
    
    
}
extension RectCorner {
    static var zero: RectCorner {
        .init(topLeft: 0, topRight: 0, bottomLeft: 0, bottomRight: 0)
    }
    
    init(topLeft: CGFloat, topRight: CGFloat) {
        self.init(topLeft: topLeft, topRight: topRight, bottomLeft: topRight, bottomRight: topLeft)
    }
    static var custom: RectCorner {
        .init(topLeft: 20.fit, topRight: 12.fit, bottomLeft: 12.fit, bottomRight: 12.fit)
    }
    static var large: RectCorner {
        .init(topLeft: 40, topRight: 18).fit
    }
    static var middle: RectCorner {
        .init(topLeft: 12, topRight: 4).fit
    }
    static var small: RectCorner {
        .init(topLeft: 4, topRight: 12).fit
    }
    static var customSmall: RectCorner {
        .init(topLeft: 0.fit, topRight: 12.fit, bottomLeft: 12.fit, bottomRight: 0.fit)
    }
    static func top(_ radius: CGFloat) -> RectCorner {
        let fit = radius.fit
        return .init(topLeft: fit, topRight: fit, bottomLeft: 0, bottomRight: 0)
    }
    static var topLarge: RectCorner {
        top(40)
    }
}
class RoundedLayer: CAShapeLayer {
    static func mask(_ corner: RectCorner) -> RoundedLayer {
        return RoundedLayer().then {
            $0.rectCorner = corner
            $0.fillColor = UIColor.black.cgColor
        }
    }
    static func border(c: UIColor = .original,
                       r: RectCorner = .middle,
                       w: CGFloat = 3) -> RoundedLayer {
        return RoundedLayer().then {
            $0.rectCorner = r
            $0.strokeColor = c.cgColor
            $0.lineWidth = w
        }
    }
    
    var rectCorner: RectCorner = .zero {
        didSet { setNeedsLayout() }
    }
    override func layoutSublayers() {
        super.layoutSublayers()
        
        let f = bounds
        let c = rectCorner
        let topLC = CGPoint(x: f.minX + c.topLeft, y: f.minY + c.topLeft)
        let topRC = CGPoint(x: f.maxX - c.topRight, y: f.minY + c.topRight)
        let bottomRC = CGPoint(x: f.maxX - c.bottomRight, y: f.maxY - c.bottomRight)
        let bottomLC = CGPoint(x: f.minX + c.bottomLeft, y: f.maxY - c.bottomLeft)
        
        let path = UIBezierPath()
        path.addArc(withCenter: topLC, radius: c.topLeft, startAngle: .pi, endAngle: .pi * 1.5, clockwise: true)
        path.addLine(to: CGPoint(x: topRC.x, y: f.minY))
        path.addArc(withCenter: topRC, radius: c.topRight, startAngle: .pi * 1.5, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: f.maxX, y: bottomRC.y))
        path.addArc(withCenter: bottomRC, radius: c.bottomRight, startAngle: 0, endAngle: .pi * 0.5, clockwise: true)
        path.addLine(to: CGPoint(x: bottomLC.x, y: f.maxY))
        path.addArc(withCenter: bottomLC, radius: c.bottomLeft, startAngle: .pi * 0.5, endAngle: .pi, clockwise: true)
        path.close()
        self.path = path.cgPath
    }
}


class RoundedView: BaseView {
    
    var rectCorner: RectCorner {
        get { shaperLayer.rectCorner }
        set { shaperLayer.rectCorner = newValue }
    }
    private var shaperLayer: RoundedLayer!
    override func setup() {
        super.setup()
        shaperLayer = RoundedLayer.mask(.large)
        layer.mask = shaperLayer
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        shaperLayer.frame = bounds
    }
}

class ImgFirstGradientButton: GradientButton {
    fileprivate(set) var firImgV: UIImageView!
    fileprivate(set) var contentView: UIView!
    override func setup() {
        super.setup()
        imgView.isHidden = true
        contentView = UIView().then {
            addSubview($0)
            $0.backgroundColor = .clear
            $0.snp.makeConstraints { make in
                make.center.equalToSuperview()
                make.width.lessThanOrEqualToSuperview().inset(20.fit)
            }
        }
        firImgV = UIImageView(image: UIImage(named: "ic_portrait_add_btn")).then {
            $0.contentMode = .scaleToFill
            contentView.addSubview($0)
            $0.snp.makeConstraints { make in
                make.centerY.leading.top.bottom.equalToSuperview()
                make.width.height.equalTo(20.fit)
                
            }
        }
    }
    override func addArrowImage() -> UIImageView {
        return UIImageView()
    }
    override var label: UILabel {
        _label ?<< UILabel.titleM.then {
            $0.textColor = .white
            $0.font = .bold18
            $0.textAlignment = .left
            $0.numberOfLines = 1
            contentView.addSubview($0)
            if let _ = textInset { return }
            $0.snp.makeConstraints { make in
                make.leading.equalTo(firImgV.snp.trailing).offset(7.fit)
                make.trailing.equalToSuperview()
            }
        }
    }
}

class GradientButton: GradientControl {
    override func setup() {
        super.setup()
        gradientColors = UIColor.gradient1
        gradientLayer.locations = [0, 0.3, 1]
        roundedWay = .fixed(h18)
    }
    fileprivate(set) lazy var imgView = UIImageView().then {
        addSubview($0)
        $0.snp.makeConstraints { make in
            make.center.equalToSuperview()
        }
    }
    override var isEnabled: Bool {
        didSet {
            alpha = isEnabled ? 1.0 : 0.6
        }
    }
    enum Priority {
        case primary, secondary, disabled
    }
    var priority: Priority = .primary {
        didSet {
            switch priority {
            case .primary:
                gradientColors = UIColor.gradient1
            case .secondary:
                gradientColors = [.original40, .original40]
            case .disabled:
                gradientColors =  [UIColor.create("#9441FD", alpha: 0.4),
                                   UIColor.create("#D322FF", alpha: 0.4),
                                   UIColor.create("#F396FF", alpha: 0.4)]
            }
        }
    }
    enum Dimension {
        case md, lg
    }
    var dimension: Dimension = .md {
        didSet {
            switch dimension {
            case .md: roundedWay = .fixed(h18)
            case .lg: roundedWay = .fixed(h20)
            }
        }
    }
    override var intrinsicContentSize: CGSize {
        super.intrinsicContentSize.with {
            switch dimension {
            case .md: $0.height = 48.fit
            case .lg: $0.height = 60.fit
            }
        }
    }
    
    var textInset: UIEdgeInsets? {
        didSet {
            if textInset != nil {
                _label?.snp.removeConstraints()
            }
        }
    }
    fileprivate var _label: UILabel? = nil
    var label: UILabel {
        _label ?<< UILabel.titleM.then {
            $0.textColor = .white
            $0.textAlignment = .center
            addSubview($0)
            if let _ = textInset { return }
            $0.snp.makeConstraints { make in
                make.center.equalToSuperview()
            }
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        if let label = _label,
           let inset = textInset {
            label.frame = bounds.inset(by: inset)
        }
    }
    fileprivate var arrowImgs: [UIImageView] = []
    @discardableResult
    func addArrowImage() -> UIImageView {
        UIImageView().then {
            $0.image = UIImage(named: "ic_sub_go")
            addSubview($0)
            arrowImgs.append($0)
            $0.snp.makeConstraints { make in
                make.centerY.equalToSuperview()
                make.trailing.equalTo(-h12)
                make.width.height.equalTo(36)
            }
        }
    }
    func removeArrowImg() {
        for img in arrowImgs {
            img.removeFromSuperview()
        }
    }
    func setLinesText(_ top: String, _ bottom: String? = nil) {
        guard dimension == .lg else { return }
        let attr = NSMutableAttributedString(string: top)
        attr.font = .bold18
        attr.color = .white
        if let bottom = bottom {
            label.numberOfLines = 0
            attr.font = .regular16
            let sub = NSMutableAttributedString(string: "\n\(bottom)")
            sub.font = .regular14
            sub.color = UIColor(gray: 255, alpha: 0.6)
            attr.append(sub)
        }
        label.text = nil
        label.attributedText = attr
    }
    
    func makeAutoSizeToFit() {
        label.snp.remakeConstraints { make in
            make.top.greaterThanOrEqualTo(10)
            make.bottom.lessThanOrEqualTo(-10)
            make.leading.greaterThanOrEqualTo(12)
            make.trailing.lessThanOrEqualTo(-12)
        }
    }
}




class BorderButton: BaseControl {
    override func setup() {
        super.setup()
        addBorder(c: .secondary60, r: h20, w: 3)
        
        container = .vertical.then { this in
            this.isUserInteractionEnabled = false
            this.alignment = .leading
            this.spacing = 2
            addSubview(this)
            this.snp.makeConstraints { make in
                make.top.equalTo(8.fit)
                make.bottom.equalTo(-8.fit)
                make.width.equalToSuperview().offset(-h24 * 2)
                make.centerX.equalToSuperview()
            }
            label1 = UILabel.bodyS.then {
                $0.textColor = .secondary60
                this.addArrangedSubview($0)
            }
            label2 = UILabel.titleM.then {
                $0.textColor = .original
                this.addArrangedSubview($0)
            }
        }
    }
    
    override var isSelected: Bool {
        didSet {
            let color = isSelected ? label2.textColor : label1.textColor
            layer.borderColor = color?.cgColor
        }
    }
    private(set) unowned var label1: UILabel!
    private(set) unowned var label2: UILabel!
    private(set) unowned var container: UIStackView!
    
    func setLinesText(_ top: String, _ bottom: String) {
        label1.text = top
        label2.text = bottom
    }
}


class BorderOneButton: BaseControl {
    override func setup() {
        super.setup()
        addBorder(c: .secondary60, r: h18, w: 2)
        
        label = UILabel.titleM.then {
            $0.textColor = .original
            addSubview($0)
            $0.snp.makeConstraints { make in
                make.center.equalToSuperview()
            }
        }
    }
    private(set) unowned var label: UILabel! 
    
    var title: String? {
        get { label.text }
        set { label.text = newValue }
    }
}
