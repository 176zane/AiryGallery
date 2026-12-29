//
//  Subscribe2View.swift
//  litegallery
//
//  Figma「v1.0.1订阅样式2」1149:3832
//

import UIKit
import SwifterKnife
import SnapKit

class Subscribe2View: SubscribeBaseView {
    
    // MARK: - Figma 1149:3832 设计令牌
    private enum Subscribe101Design {
        static let pageFill = UIColor.create("#FBFCFF")
        static let primaryText = UIColor.create("#141C52")
        /// 套餐价格行
        static let ink = UIColor.create("#0F172A")
        static let accentBlue = UIColor.create("#5082FF")
        /// 未选中套餐描边：#5082FF 50%
        static let accentBlueHalf = UIColor.create("#5082FF", alpha: 0.5)
        /// 步骤 3 圆底：#5082FF 15%
        static let step3Fill = UIColor.create("#5082FF", alpha: 0.15)
        /// 步骤连接线：#5082FF 20%
        static let stepLine = UIColor.create("#5082FF", alpha: 0.2)
        static let stepBody = UIColor.create("#828FA1")
        /// 套餐卡片：白底 90%
        static let planFill = UIColor.white.withAlphaComponent(0.9)
        static let footerMuted = UIColor.create("#828FA1", alpha: 0.7)
        /// 步骤卡片投影：0 8 11 rgba(128,158,194,0.1)
        static let cardShadow = UIColor.create("#809EC2", alpha: 0.1)
    }
    
    // MARK: - Properties
    
    private var trialButton: UIButton!
    private var nonTrialButton: UIButton!
    private var selectedPlanIndex: Int = 0 // 0: 试用, 1: 非试用
    
    private var trialPriceLabel: UILabel!
    private var trialDescLabel: UILabel!
    private var nonTrialPriceLabel: UILabel!
    private var nonTrialDescLabel: UILabel!
    private weak var trialRadioView: PlanRadioView?
    private weak var nonTrialRadioView: PlanRadioView?
    /// 三步说明卡片，用来同步投影路径
    private weak var stepsCard: UIView?
    
    private var continueButton: UIButton!
    
    deinit {
        Console.log("Subscribe2View deinit")
    }
    
    // MARK: - Layout 同步
    
    override func layoutSubviews() {
        super.layoutSubviews()
        updateDynamicLayerFrames()
    }
    
    /// 同步步骤卡片投影
    private func updateDynamicLayerFrames() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        
        if let card = stepsCard, card.bounds.width > 0 {
            card.layer.shadowPath = UIBezierPath(
                roundedRect: card.bounds,
                cornerRadius: 20.fit
            ).cgPath
        }
    }
    
    override func reloadProductPriceInfo() {
        super.reloadProductPriceInfo()
        
        let trialProductId = subCfg.sku_list.first
        let trialSuffix = ", cancel anytime".aglocal
        if let productId = trialProductId, let price = IAP.price(for: productId) {
            let period = productId.period.rawValue
            trialPriceLabel.text = "\(price)/\(period)\(trialSuffix)"
        } else {
            trialPriceLabel.text = "-/-\(trialSuffix)"
        }
        
        let nonTrialProductId = subCfg.sku_list[safe: 1]
        let yearSuffix = ", auto-renewable".aglocal
        if let productId = nonTrialProductId, let price = IAP.price(for: productId) {
            let period = productId.period.rawValue
            nonTrialPriceLabel.text = "\(price)/\(period)\(yearSuffix)"
        } else {
            nonTrialPriceLabel.text = "-/-\(yearSuffix)"
        }
    }
    
    override var purchaseId: IAP.ProductID? {
        return subCfg.sku_list[safe: selectedPlanIndex]
    }
    
    // MARK: - Setup
    
    override func setupBody() {
        super.setupBody()
        
        scrollView.backgroundColor = .clear
        contentView.backgroundColor = .clear
        backgroundColor = Subscribe101Design.pageFill
        installPageBackground()
        
        // 标题左对齐：Bold 28。右侧留给背景图里的奖杯。不压行高，避免字形被裁切
        let titleLabel = UILabel()
        titleLabel.text = "How Your Free\nTrial Works".aglocal
        titleLabel.font = .bold28
        titleLabel.textColor = Subscribe101Design.primaryText
        titleLabel.textAlignment = .left
        titleLabel.numberOfLines = 0
        contentView.addSubview(titleLabel)
        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(36.fit)
            make.trailing.equalToSuperview().offset(-120.fit)
            make.top.equalToSuperview().offset(144.fit)
        }
        
        // 三步说明卡片：宽 342、内边距 20、轻投影
        let stepsContainer = UIView()
        stepsContainer.backgroundColor = .clear
        stepsContainer.layer.shadowColor = Subscribe101Design.cardShadow.cgColor
        stepsContainer.layer.shadowOpacity = 1
        stepsContainer.layer.shadowOffset = CGSize(width: 0, height: 8.fit)
        stepsContainer.layer.shadowRadius = 11.fit
        contentView.addSubview(stepsContainer)
        stepsCard = stepsContainer
        stepsContainer.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalToSuperview().offset(273.fit)
            make.width.equalTo(342.fit)
        }
        createSteps(in: stepsContainer)
        
        // 订阅方案
        let plansContainer = UIView()
        contentView.addSubview(plansContainer)
        plansContainer.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalTo(stepsContainer.snp.bottom).offset(24.fit)
            make.width.equalTo(342.fit)
        }
        createSubscriptionPlans(in: plansContainer)
        
        // Continue：342×58。背景用 btn_l，两端圆角不拉伸
        continueButton = UIButton(type: .custom)
        continueButton.backgroundColor = .clear
        applyCapsuleBackground(to: continueButton)
        continueButton.setTitle("Continue".aglocal, for: .normal)
        continueButton.setTitleColor(.white, for: .normal)
        continueButton.titleLabel?.font = .bold16
        continueButton.addTarget(self, action: #selector(continueButtonTapped), for: .touchUpInside)
        
        contentView.addSubview(continueButton)
        continueButton.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalTo(plansContainer.snp.bottom).offset(16.fit)
            make.width.equalTo(342.fit)
            make.height.equalTo(58.fit)
        }
        
        let arrowImageView = UIImageView()
        arrowImageView.image = UIImage(named: "ic_sub_arrow")
        if arrowImageView.image == nil {
            Console.log("[Subscribe2] 缺少按钮箭头 ic_sub_arrow")
        }
        continueButton.addSubview(arrowImageView)
        arrowImageView.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-26.fit)
            make.size.equalTo(CGSize(width: 20.fit, height: 20.fit))
            make.centerY.equalToSuperview()
        }
        
        let footerContainer = UIView()
        contentView.addSubview(footerContainer)
        footerContainer.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalTo(continueButton.snp.bottom).offset(31.fit)
            make.width.equalTo(342.fit)
            make.height.equalTo(18.fit)
            make.bottom.equalToSuperview().offset(-(Screen.safeAreaB + 8.fit))
        }
        createFooterLinks(in: footerContainer)
        
        DispatchQueue.main.async { [weak self] in
            self?.layoutIfNeeded()
            self?.updateDynamicLayerFrames()
        }
    }
    
    override func setup() {
        closeButton = UIButton()
        // ic_close 本身就是 44pt 的毛玻璃圆按钮
        closeButton.setImage(UIImage(named: "ic_close"), for: .normal)
        if closeButton.image(for: .normal) == nil {
            Console.log("[Subscribe2] 缺少关闭按钮 ic_close")
        }
        closeButton.addTarget(self, action: #selector(closeButtonDidClick), for: .touchUpInside)
        addSubview(closeButton)
        closeButton.snp.remakeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.top.equalToSuperview().offset(Screen.safeAreaT + 9.fit)
            make.height.width.equalTo(44.fit)
        }
    }
    
    /// 全屏背景 `bg_sub_02`（奖杯和星点已经画在图里）。
    private func installPageBackground() {
        let pageBg = UIImageView()
        pageBg.image = UIImage(named: "bg_sub_02")
        pageBg.contentMode = .scaleAspectFill
        pageBg.clipsToBounds = true
        insertSubview(pageBg, at: 0)
        pageBg.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        if pageBg.image == nil {
            Console.log("[Subscribe2] 缺少背景图 bg_sub_02")
        }
    }
    
    // MARK: - Actions
    
    @objc private func continueButtonTapped() {
        startPurchase()
    }
    
    @objc private func selectPlan(_ sender: UIButton) {
        selectedPlanIndex = sender.tag
        updateButtonStyles()
    }
    
    @objc private func restore() {
        restorePurchaseButtonDidClick()
    }
    
    // MARK: - Steps / Plans / Footer
    
    private func createSteps(in container: UIView) {
        // 序号色和圆底分开：前两步白字蓝底，第三步蓝字浅蓝底
        let steps: [(title: String, desc: String, circle: UIColor, number: UIColor)] = [
            (
                "Today: Full Access".aglocal,
                "Start enjoying full access to the most popular PRO tools!".aglocal,
                Subscribe101Design.accentBlue,
                .white
            ),
            (
                "Day 2: Trial Reminder".aglocal,
                "You'll get a reminder that your trial is about to end.".aglocal,
                Subscribe101Design.accentBlue,
                .white
            ),
            (
                "Day 3: Trial Ends".aglocal,
                "Your PRO subscription will begin and you'll be charged. Cancel anytime before.".aglocal,
                Subscribe101Design.step3Fill,
                Subscribe101Design.accentBlue
            )
        ]
        
        var previousCircle: UIView?
        var previousDescLabel: UILabel?
        
        for (index, step) in steps.enumerated() {
            let isLast = index == steps.count - 1
            
            // 圆点 28×28
            let circle = UIView()
            circle.backgroundColor = step.circle
            circle.layer.cornerRadius = 14.fit
            circle.clipsToBounds = true
            container.addSubview(circle)
            circle.snp.makeConstraints { make in
                make.leading.equalToSuperview().offset(20.fit)
                if let prevDesc = previousDescLabel {
                    make.top.equalTo(prevDesc.snp.bottom).offset(12.fit)
                } else {
                    make.top.equalToSuperview().offset(20.fit)
                }
                make.width.height.equalTo(28.fit)
            }
            
            let numberLabel = UILabel()
            numberLabel.text = "\(index + 1)"
            numberLabel.font = .bold14
            numberLabel.textColor = step.number
            numberLabel.textAlignment = .center
            circle.addSubview(numberLabel)
            numberLabel.snp.makeConstraints { make in
                make.center.equalToSuperview()
            }
            
            // 连接线统一是蓝色 20%
            if let previous = previousCircle {
                let line = UIView()
                line.backgroundColor = Subscribe101Design.stepLine
                container.insertSubview(line, at: 0)
                line.snp.makeConstraints { make in
                    make.centerX.equalTo(previous)
                    make.top.equalTo(previous.snp.bottom)
                    make.bottom.equalTo(circle.snp.top)
                    make.width.equalTo(2.fit)
                }
            }
            
            let titleLabel = UILabel()
            titleLabel.text = step.title
            titleLabel.font = .bold17
            titleLabel.textColor = Subscribe101Design.primaryText
            titleLabel.numberOfLines = 0
            container.addSubview(titleLabel)
            titleLabel.snp.makeConstraints { make in
                make.leading.equalTo(circle.snp.trailing).offset(12.fit)
                make.trailing.equalToSuperview().offset(-20.fit)
                make.top.equalTo(circle)
            }
            
            let descLabel = UILabel()
            descLabel.numberOfLines = 0
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byWordWrapping
            paragraph.lineHeightMultiple = 1.05
            descLabel.attributedText = NSAttributedString(
                string: step.desc,
                attributes: [
                    .font: UIFont.regular14,
                    .foregroundColor: Subscribe101Design.stepBody,
                    .paragraphStyle: paragraph
                ]
            )
            container.addSubview(descLabel)
            descLabel.snp.makeConstraints { make in
                make.leading.equalTo(titleLabel)
                make.trailing.equalTo(titleLabel)
                make.top.equalTo(titleLabel.snp.bottom).offset(6.fit)
                if isLast {
                    make.bottom.equalToSuperview().offset(-20.fit)
                }
            }
            
            previousCircle = circle
            previousDescLabel = descLabel
        }
    }
    
    private func createSubscriptionPlans(in container: UIView) {
        // 试用方案：左文案、右单选
        trialButton = makePlanButton(tag: 0)
        container.addSubview(trialButton)
        trialButton.snp.makeConstraints { make in
            make.leading.trailing.top.equalToSuperview()
            make.height.equalTo(58.fit)
        }
        
        let trialRadio = PlanRadioView()
        trialButton.addSubview(trialRadio)
        trialRadio.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-26.fit)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(18.fit)
        }
        trialRadioView = trialRadio
        
        let trialText = UIView()
        trialText.isUserInteractionEnabled = false
        trialButton.addSubview(trialText)
        trialText.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(22.fit)
            make.trailing.equalTo(trialRadio.snp.leading).offset(-8.fit)
            make.centerY.equalToSuperview()
        }
        
        trialPriceLabel = makePlanPriceLabel()
        trialText.addSubview(trialPriceLabel)
        trialPriceLabel.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
        }
        
        trialDescLabel = makePlanSubtitle("3-day free trial".aglocal)
        trialText.addSubview(trialDescLabel)
        trialDescLabel.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.top.equalTo(trialPriceLabel.snp.bottom).offset(4.fit)
        }
        
        // 年付方案：Save 90% 是蓝色副标题，不再用右上角角标
        nonTrialButton = makePlanButton(tag: 1)
        container.addSubview(nonTrialButton)
        nonTrialButton.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.equalTo(trialButton.snp.bottom).offset(16.fit)
            make.height.equalTo(58.fit)
            make.bottom.equalToSuperview()
        }
        
        let nonTrialRadio = PlanRadioView()
        nonTrialButton.addSubview(nonTrialRadio)
        nonTrialRadio.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-26.fit)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(18.fit)
        }
        nonTrialRadioView = nonTrialRadio
        
        let nonTrialText = UIView()
        nonTrialText.isUserInteractionEnabled = false
        nonTrialButton.addSubview(nonTrialText)
        nonTrialText.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(22.fit)
            make.trailing.equalTo(nonTrialRadio.snp.leading).offset(-8.fit)
            make.centerY.equalToSuperview()
        }
        
        nonTrialPriceLabel = makePlanPriceLabel()
        nonTrialText.addSubview(nonTrialPriceLabel)
        nonTrialPriceLabel.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
        }
        
        nonTrialDescLabel = makePlanSubtitle("Save 90%".aglocal)
        nonTrialText.addSubview(nonTrialDescLabel)
        nonTrialDescLabel.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.top.equalTo(nonTrialPriceLabel.snp.bottom).offset(4.fit)
        }
        
        updateButtonStyles()
    }
    
    /// `btn_l` 是 326×58 的蓝色胶囊。左右各留 40pt 不拉伸，按钮变宽时只拉中间。
    private func applyCapsuleBackground(to button: UIButton) {
        guard let image = UIImage(named: "btn_l") else {
            Console.log("[Subscribe2] 缺少按钮背景 btn_l，改用纯色")
            button.backgroundColor = Theme.Color.accent
            button.layer.cornerRadius = 29.fit
            button.clipsToBounds = true
            return
        }
        let cap = image.resizableImage(
            withCapInsets: UIEdgeInsets(top: 28, left: 40, bottom: 28, right: 40),
            resizingMode: .stretch
        )
        button.setBackgroundImage(cap, for: .normal)
    }
    
    /// 套餐卡片：342×58 胶囊，白底 90%，2pt 描边。选中色在 `updateButtonStyles` 里切换。
    private func makePlanButton(tag: Int) -> UIButton {
        let button = UIButton()
        button.backgroundColor = Subscribe101Design.planFill
        button.addBorder(color: Subscribe101Design.accentBlue, radius: 29.fit, width: 2)
        button.tag = tag
        button.addTarget(self, action: #selector(selectPlan(_:)), for: .touchUpInside)
        return button
    }
    
    private func makePlanPriceLabel() -> UILabel {
        let label = UILabel()
        label.font = SubscribeBaseView.planFont(size: 16)
        label.textColor = Subscribe101Design.ink
        label.textAlignment = .left
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.7
        label.isUserInteractionEnabled = false
        return label
    }
    
    private func makePlanSubtitle(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = SubscribeBaseView.planFont(size: 14)
        label.textColor = Subscribe101Design.accentBlue
        label.textAlignment = .left
        label.isUserInteractionEnabled = false
        return label
    }
    
    private func createFooterLinks(in container: UIView) {
        func makeLink(_ title: String, action: Selector) -> UIButton {
            let button = UIButton()
            let attr = NSAttributedString(
                string: title,
                attributes: [
                    .font: UIFont.medium14,
                    .foregroundColor: Subscribe101Design.footerMuted,
                    .underlineStyle: NSUnderlineStyle.single.rawValue
                ]
            )
            button.setAttributedTitle(attr, for: .normal)
            button.addTarget(self, action: action, for: .touchUpInside)
            return button
        }
        
        let termsButton = makeLink("Terms".aglocal, action: #selector(showTerm))
        container.addSubview(termsButton)
        termsButton.snp.makeConstraints { make in
            make.leading.centerY.equalToSuperview()
        }
        
        let privacyButton = makeLink("Privacy".aglocal, action: #selector(showPrivacy))
        container.addSubview(privacyButton)
        privacyButton.snp.makeConstraints { make in
            make.center.equalToSuperview()
        }
        
        let restoreButton = makeLink("Restore".aglocal, action: #selector(restore))
        container.addSubview(restoreButton)
        restoreButton.snp.makeConstraints { make in
            make.trailing.centerY.equalToSuperview()
        }
    }
    
    private func updateButtonStyles() {
        let trialSelected = selectedPlanIndex == 0
        applyPlanBorder(trialButton, selected: trialSelected)
        applyPlanBorder(nonTrialButton, selected: !trialSelected)
        
        trialRadioView?.isChosen = trialSelected
        nonTrialRadioView?.isChosen = !trialSelected
    }
    
    /// 选中描边是实色蓝，未选中是 50% 蓝。底色和文案颜色不随选中变化。
    private func applyPlanBorder(_ button: UIButton, selected: Bool) {
        button.layer.borderWidth = 2
        button.layer.borderColor = (selected ? Subscribe101Design.accentBlue : Subscribe101Design.accentBlueHalf).cgColor
        button.backgroundColor = Subscribe101Design.planFill
    }
}

/// 套餐右侧圆圈。按设计稿 18pt：外圈半径 8、线宽 2，选中时中心实心半径 5。
/// 选中是 #5082FF，未选中是同一蓝色的 50%。不要用清理排序的紫/灰图标。
private final class PlanRadioView: UIView {

    var isChosen = false {
        didSet {
            guard isChosen != oldValue else { return }
            setNeedsDisplay()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        let side = min(bounds.width, bounds.height)
        guard side > 0 else { return }
        // 设计稿画布是 18pt，按实际尺寸等比放大，避免 .fit 之后线宽和圆点对不齐。
        let scale = side / 18
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let color = isChosen
            ? UIColor.create("#5082FF")
            : UIColor.create("#5082FF", alpha: 0.5)

        let ring = UIBezierPath(
            arcCenter: center,
            radius: 8 * scale,
            startAngle: 0,
            endAngle: .pi * 2,
            clockwise: true)
        ring.lineWidth = 2 * scale
        color.setStroke()
        ring.stroke()

        guard isChosen else { return }
        let dot = UIBezierPath(
            arcCenter: center,
            radius: 5 * scale,
            startAngle: 0,
            endAngle: .pi * 2,
            clockwise: true)
        color.setFill()
        dot.fill()
    }
}
