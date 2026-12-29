//
//  Subscribe1View.swift
//  litegallery
//
//  Figma「v1.0.1订阅样式1」1149:3782
//

import UIKit
import SwifterKnife
import SnapKit

class Subscribe1View: SubscribeBaseView {
    
    // MARK: - Figma 1149:3782 设计令牌
    private enum Subscribe100Design {
        static let pageFill = UIColor.create("#FBFCFF")
        static let primaryText = UIColor.create("#141C52")
        /// 时间线主行：Due today / 今日价格
        static let ink = UIColor.create("#0F172A")
        static let secondaryText = UIColor.create("#828FA1")
        static let accentBlue = UIColor.create("#5082FF")
        /// 试用开关行：白底 90%
        static let trialFill = UIColor.white.withAlphaComponent(0.9)
        /// Terms / Privacy / Restore：rgba(130,143,161,0.7)
        static let footerMuted = UIColor.create("#828FA1", alpha: 0.7)
        static let progressTrack = UIColor.create("#F4F9FC")
        /// 进度条描边：rgba(167,202,255,0.7)
        static let progressBorder = UIColor.create("#A7CAFF", alpha: 0.7)
        /// 进度条高亮：Figma 1149 #FF556C
        static let accentRed = UIColor.create("#FF556C")
        static let guaranteeText = UIColor.create("#828FA1")
    }
    
    // MARK: - Properties
    
    private weak var tryButton: UIButton?
    /// 试用开关外层卡片，需随开关状态切换浅蓝底 / 描边
    private weak var trialContainerView: UIView?
    
    private var flickerProgressIv: UIImageView!
    private var progressBgView: UIView!
    private var progressView: UIView!
    private var usedPercentageView: UIView!
    private var usedPercentLbl: UILabel!
    
    private var trialBtn: UIButton!
    private var dueTodayLabel: UILabel!
    private var saveLabel: UILabel!
    private var freeTrialLabel: UILabel!
    private var dueDateLabel: UILabel!
    private var priceLabel: UILabel!
    private var tryButtonLabel: UILabel!
    
    private var trialProductId: IAP.ProductID?
    private var noTrialProductId: IAP.ProductID?
    
    private var currentUsedPercent: Int = 97
    private var animationTimer: Timer?
    
    override func reloadProductPriceInfo() {
        super.reloadProductPriceInfo()
        
        trialProductId = subCfg.sku_list.first { $0.isTrial }
        noTrialProductId = subCfg.sku_list.first { !$0.isTrial }
        // 与下发 sku 顺序兼容：常见为 [weeklyTrial, yearly]，同时兜底单 sku 情况
        if let _ = trialProductId {
        } else {
            trialProductId = subCfg.sku_list.first
        }
        if let _ = noTrialProductId {
        } else {
            noTrialProductId = subCfg.sku_list[safe: 1]
        }

        guard !subCfg.sku_list.isEmpty else { return }
        
        if let first = subCfg.sku_list.first {
            trialBtn.isSelected = first.isTrial
        }
        updateTrialRowAppearance()
        updateTimeContainerMessage()
    }
    
    override var purchaseId: IAP.ProductID? {
        if trialBtn.isSelected {
            return trialProductId
        } else {
            return noTrialProductId
        }
    }
    
    // MARK: - Setup
    
    override func setupBody() {
        super.setupBody()
        
        // 滚动层透明，才能透出铺在页面背后的背景和底部遮罩
        scrollView.backgroundColor = .clear
        contentView.backgroundColor = .clear
        backgroundColor = Subscribe100Design.pageFill
        installPageBackground()
        
        // 主标题：Nunito Bold 30、宽 286、top 116。不压行高，避免 Nunito 字形被裁切
        let titleLabel = UILabel()
        titleLabel.text = "Clean Your\nPhone's Storage".aglocal
        titleLabel.font = .bold30
        titleLabel.textColor = Subscribe100Design.primaryText
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0
        contentView.addSubview(titleLabel)
        titleLabel.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.width.equalTo(286.fit)
            make.top.equalToSuperview().offset(116.fit)
        }
        
        // 副标题：16 Medium #828FA1，与标题 gap 16
        let subtitleLabel = UILabel()
        subtitleLabel.text = "Clean Up the Clutter".aglocal
        subtitleLabel.font = .medium16
        subtitleLabel.textColor = Subscribe100Design.secondaryText
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 0
        contentView.addSubview(subtitleLabel)
        subtitleLabel.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalTo(titleLabel.snp.bottom).offset(16.fit)
            make.width.equalTo(titleLabel)
        }
        
        // Photos / iCloud：切图 120×120，列间距 18；图标与文案 gap 4
        let iconsRow = UIView()
        contentView.addSubview(iconsRow)
        iconsRow.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalTo(subtitleLabel.snp.bottom).offset(32.fit)
            make.height.equalTo(144.fit)
        }
        
        let photoColumn = makeIconColumn(
            imageName: "img_sub_photo",
            title: "Photos".aglocal
        )
        iconsRow.addSubview(photoColumn)
        photoColumn.snp.makeConstraints { make in
            make.leading.top.bottom.equalToSuperview()
            make.width.equalTo(120.fit)
        }
        
        let icloudColumn = makeIconColumn(
            imageName: "img_sub_icloud",
            title: "iCloud".aglocal
        )
        iconsRow.addSubview(icloudColumn)
        icloudColumn.snp.makeConstraints { make in
            make.leading.equalTo(photoColumn.snp.trailing).offset(18.fit)
            make.trailing.top.bottom.equalToSuperview()
            make.width.equalTo(120.fit)
        }
        
        // 进度条：宽 226、高 16、圆角 8；轨道 #F4F9FC，描边 #A7CAFF 70%
        progressBgView = UIView()
        progressBgView.backgroundColor = Subscribe100Design.progressTrack
        progressBgView.layer.cornerRadius = 8.fit
        progressBgView.layer.borderWidth = 1
        progressBgView.layer.borderColor = Subscribe100Design.progressBorder.cgColor
        progressBgView.clipsToBounds = true
        contentView.addSubview(progressBgView)
        progressBgView.snp.makeConstraints { make in
            make.top.equalTo(iconsRow.snp.bottom).offset(24.fit)
            make.centerX.equalToSuperview()
            make.width.equalTo(progressMaxWidth)
            make.height.equalTo(progressBarHeight)
        }
        
        progressView = UIView()
        progressView.layer.cornerRadius = 8.fit
        progressView.clipsToBounds = true
        progressBgView.addSubview(progressView)
        progressView.frame = CGRect(x: 0, y: 0, width: progressMaxWidth, height: progressBarHeight)
        
        // 闪烁高光（资源缺失时仅隐藏，不影响主流程）
        flickerProgressIv = UIImageView()
        flickerProgressIv.image = UIImage(named: "img_shadow")
        flickerProgressIv.isHidden = true
        contentView.addSubview(flickerProgressIv)
        flickerProgressIv.snp.makeConstraints { make in
            make.center.equalTo(progressBgView)
            make.width.equalTo(242.fit)
            make.height.equalTo(48.fit)
        }
        
        // 百分比文案：与进度条 gap 10
        usedPercentageView = UIView()
        contentView.addSubview(usedPercentageView)
        usedPercentageView.snp.makeConstraints { make in
            make.top.equalTo(progressBgView.snp.bottom).offset(10.fit)
            make.centerX.equalToSuperview()
            make.height.equalTo(18.fit)
        }
        
        usedPercentLbl = UILabel()
        usedPercentLbl.font = .bold13
        usedPercentageView.addSubview(usedPercentLbl)
        usedPercentLbl.snp.makeConstraints { make in
            make.leading.centerY.equalToSuperview()
        }
        
        let usedPercentDescLbl = UILabel()
        // 设计稿百分比和后半句之间有一个空格，空格不放进本地化 key
        usedPercentDescLbl.text = " " + "from 100% Used".aglocal
        usedPercentDescLbl.font = .bold13
        usedPercentDescLbl.textColor = Subscribe100Design.primaryText
        usedPercentageView.addSubview(usedPercentDescLbl)
        usedPercentDescLbl.snp.makeConstraints { make in
            make.leading.equalTo(usedPercentLbl.snp.trailing)
            make.centerY.trailing.equalToSuperview()
        }
        
        // Free Trial 行：342×58 胶囊，白底 90%。开关只切换切图，不再改行背景
        let trialContainer = UIView()
        trialContainer.backgroundColor = Subscribe100Design.trialFill
        trialContainer.layer.cornerRadius = 29.fit
        trialContainer.clipsToBounds = true
        contentView.addSubview(trialContainer)
        trialContainer.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalTo(usedPercentageView.snp.bottom).offset(66.fit)
            make.width.equalTo(342.fit)
            make.height.equalTo(58.fit)
        }
        trialContainerView = trialContainer
        
        trialBtn = UIButton(type: .custom)
        trialBtn.setBackgroundImage(UIImage(named: "btn_sub_off"), for: .normal)
        trialBtn.setBackgroundImage(UIImage(named: "btn_sub_on"), for: .selected)
        trialBtn.addTarget(self, action: #selector(trialAction), for: .touchUpInside)
        trialContainer.addSubview(trialBtn)
        trialBtn.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-16.fit)
            make.centerY.equalToSuperview()
            make.width.equalTo(48.fit)
            make.height.equalTo(28.fit)
        }
        
        let trialLabel = UILabel()
        trialLabel.text = "Free Trial Enabled".aglocal
        trialLabel.font = SubscribeBaseView.planFont(size: 17)
        trialLabel.textColor = Subscribe100Design.accentBlue
        trialLabel.adjustsFontSizeToFitWidth = true
        trialContainer.addSubview(trialLabel)
        trialLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(20.fit)
            make.trailing.equalTo(trialBtn.snp.leading).offset(-5.fit)
            make.centerY.equalToSuperview()
        }
        updateTrialRowAppearance()
        
        // 时间线：334 宽，与试用行 gap 16
        let timelineContainer = UIView()
        contentView.addSubview(timelineContainer)
        timelineContainer.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalTo(trialContainer.snp.bottom).offset(16.fit)
            make.width.equalTo(334.fit)
            make.height.equalTo(44.fit)
        }
        
        let dotWH = 6.fit
        let timeline = UIView()
        timeline.backgroundColor = Subscribe100Design.accentBlue
        timelineContainer.addSubview(timeline)
        timeline.snp.makeConstraints { make in
            make.centerX.equalTo(timelineContainer.snp.leading).offset(dotWH / 2.0)
            make.top.equalToSuperview().offset(6.fit + dotWH / 2.0)
            make.width.equalTo(2.fit)
            make.height.equalTo(26.fit)
        }
        
        let dot1 = UIView()
        dot1.backgroundColor = Subscribe100Design.accentBlue
        dot1.layer.cornerRadius = dotWH / 2.0
        timelineContainer.addSubview(dot1)
        dot1.snp.makeConstraints { make in
            make.centerX.equalTo(timeline)
            make.centerY.equalTo(timeline.snp.top)
            make.width.height.equalTo(dotWH)
        }
        
        dueTodayLabel = UILabel()
        dueTodayLabel.font = SubscribeBaseView.planFont(size: 14)
        dueTodayLabel.textColor = Subscribe100Design.ink
        timelineContainer.addSubview(dueTodayLabel)
        dueTodayLabel.snp.makeConstraints { make in
            make.leading.equalTo(dot1.snp.trailing).offset(8.fit)
            make.centerY.equalTo(dot1)
        }
        
        saveLabel = UILabel()
        saveLabel.font = SubscribeBaseView.planFont(size: 14)
        saveLabel.textColor = Subscribe100Design.ink
        timelineContainer.addSubview(saveLabel)
        saveLabel.snp.makeConstraints { make in
            make.trailing.equalToSuperview()
            make.centerY.equalTo(dot1)
        }
        
        freeTrialLabel = UILabel()
        freeTrialLabel.text = "3 days free".aglocal
        freeTrialLabel.font = SubscribeBaseView.planFont(size: 14)
        freeTrialLabel.textColor = Subscribe100Design.accentBlue
        timelineContainer.addSubview(freeTrialLabel)
        freeTrialLabel.snp.makeConstraints { make in
            make.trailing.equalTo(saveLabel.snp.leading).offset(-4.fit)
            make.centerY.equalTo(saveLabel)
        }
        
        let dot2 = UIView()
        dot2.backgroundColor = Subscribe100Design.accentBlue
        dot2.layer.cornerRadius = dotWH / 2.0
        timelineContainer.addSubview(dot2)
        dot2.snp.makeConstraints { make in
            make.centerX.equalTo(timeline)
            make.centerY.equalTo(timeline.snp.bottom)
            make.width.height.equalTo(dotWH)
        }
        
        dueDateLabel = UILabel()
        dueDateLabel.font = SubscribeBaseView.planFont(size: 14)
        dueDateLabel.textColor = Subscribe100Design.secondaryText
        timelineContainer.addSubview(dueDateLabel)
        dueDateLabel.snp.makeConstraints { make in
            make.leading.equalTo(dot2.snp.trailing).offset(8.fit)
            make.centerY.equalTo(dot2)
        }
        
        priceLabel = UILabel()
        priceLabel.text = "--"
        priceLabel.font = SubscribeBaseView.planFont(size: 14)
        priceLabel.textColor = Subscribe100Design.secondaryText
        timelineContainer.addSubview(priceLabel)
        priceLabel.snp.makeConstraints { make in
            make.trailing.equalToSuperview()
            make.centerY.equalTo(dot2)
        }
        
        // 主 CTA：342×58。背景用 btn_l，两端圆角不拉伸
        let tryButton = UIButton(type: .custom)
        tryButton.backgroundColor = .clear
        applyCapsuleBackground(to: tryButton, logName: "Subscribe1")
        tryButton.addTarget(self, action: #selector(startPurchase), for: .touchUpInside)
        self.tryButton = tryButton
        
        contentView.addSubview(tryButton)
        tryButton.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalTo(timelineContainer.snp.bottom).offset(24.fit)
            make.width.equalTo(342.fit)
            make.height.equalTo(58.fit)
        }
        
        tryButtonLabel = UILabel()
        tryButtonLabel.text = "Try Free".aglocal
        tryButtonLabel.font = .bold16
        tryButtonLabel.textColor = .white
        tryButtonLabel.textAlignment = .center
        tryButton.addSubview(tryButtonLabel)
        tryButtonLabel.snp.makeConstraints { make in
            make.centerX.centerY.equalToSuperview()
        }
        
        let arrowIcon = UIImageView()
        arrowIcon.image = UIImage(named: "ic_sub_arrow")
        if arrowIcon.image == nil {
            Console.log("[Subscribe1] 缺少按钮箭头 ic_sub_arrow")
        }
        tryButton.addSubview(arrowIcon)
        arrowIcon.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-26.fit)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(20.fit)
        }
        
        // Apple 保证标签：与 CTA gap 10
        let guaranteeContainer = UIView()
        contentView.addSubview(guaranteeContainer)
        guaranteeContainer.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalTo(tryButton.snp.bottom).offset(10.fit)
            make.height.equalTo(18.fit)
        }
        
        let lockIcon = UIImageView()
        lockIcon.image = UIImage(named: "img_sub_apple")
        guaranteeContainer.addSubview(lockIcon)
        lockIcon.snp.makeConstraints { make in
            make.leading.centerY.equalToSuperview()
            make.width.height.equalTo(18.fit)
        }
        
        let guaranteeLabel = UILabel()
        guaranteeLabel.text = "Guaranteed by Apple".aglocal
        guaranteeLabel.font = .medium14
        guaranteeLabel.textColor = Subscribe100Design.guaranteeText
        guaranteeContainer.addSubview(guaranteeLabel)
        guaranteeLabel.snp.makeConstraints { make in
            make.leading.equalTo(lockIcon.snp.trailing).offset(4.fit)
            make.centerY.trailing.equalToSuperview()
        }
        
        // 底部链接：Terms / Privacy / Restore
        let footerContainer = UIView()
        contentView.addSubview(footerContainer)
        footerContainer.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalTo(guaranteeContainer.snp.bottom).offset(32.fit)
            make.width.equalTo(342.fit)
            make.height.equalTo(18.fit)
            make.bottom.equalToSuperview().offset(-(Screen.safeAreaB + 8.fit))
        }
        
        let termsButton = makeFooterButton(title: "Terms".aglocal, action: #selector(showTerm))
        footerContainer.addSubview(termsButton)
        termsButton.snp.makeConstraints { make in
            make.leading.centerY.equalToSuperview()
        }
        
        let privacyButton = makeFooterButton(title: "Privacy".aglocal, action: #selector(showPrivacy))
        footerContainer.addSubview(privacyButton)
        privacyButton.snp.makeConstraints { make in
            make.centerX.centerY.equalToSuperview()
        }
        
        let restoreButton = makeFooterButton(title: "Restore".aglocal, action: #selector(restorePurchaseButtonDidClick))
        footerContainer.addSubview(restoreButton)
        restoreButton.snp.makeConstraints { make in
            make.trailing.centerY.equalToSuperview()
        }
        
        DispatchQueue.main.async { [weak self] in
            self?.startPercentReduceAnimation()
        }
    }
    
    override func setup() {
        closeButton = UIButton()
        // ic_close 本身就是 44pt 的毛玻璃圆按钮
        closeButton.setImage(UIImage(named: "ic_close"), for: .normal)
        if closeButton.image(for: .normal) == nil {
            Console.log("[Subscribe1] 缺少关闭按钮 ic_close")
        }
        closeButton.addTarget(self, action: #selector(closeButtonDidClick), for: .touchUpInside)
        addSubview(closeButton)
        closeButton.snp.remakeConstraints { make in
            // 设计稿 left 24、top 56。参考机安全区 47，再下移 9 对齐 56
            make.leading.equalTo(24.fit)
            make.top.equalToSuperview().offset(Screen.safeAreaT + 9.fit)
            make.height.width.equalTo(44.fit)
        }
    }
    
    /// 全屏背景 `bg_sub_01`，底部 `mask_sub_01` 垫在滚动内容下面。
    private func installPageBackground() {
        let pageBg = UIImageView()
        pageBg.image = UIImage(named: "bg_sub_01")
        pageBg.contentMode = .scaleAspectFill
        pageBg.clipsToBounds = true
        insertSubview(pageBg, at: 0)
        pageBg.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        if pageBg.image == nil {
            Console.log("[Subscribe1] 缺少背景图 bg_sub_01")
        }
        
        let bottomMask = UIImageView()
        bottomMask.image = UIImage(named: "mask_sub_01")
        bottomMask.contentMode = .scaleToFill
        bottomMask.isUserInteractionEnabled = false
        insertSubview(bottomMask, aboveSubview: pageBg)
        bottomMask.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.height.equalTo(253.fit)
        }
        if bottomMask.image == nil {
            Console.log("[Subscribe1] 缺少底部遮罩 mask_sub_01")
        }
    }
    
    // MARK: - View Factories
    
    /// `btn_l` 是 326×58 的蓝色胶囊。左右各留 40pt 不拉伸，按钮变宽时只拉中间。
    private func applyCapsuleBackground(to button: UIButton, logName: String) {
        guard let image = UIImage(named: "btn_l") else {
            Console.log("[\(logName)] 缺少按钮背景 btn_l，改用纯色")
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
    
    /// 构建 Photos / iCloud 竖向图标列（图标 120 + gap 4 + 文案）
    private func makeIconColumn(imageName: String, title: String) -> UIView {
        let column = UIView()
        
        let imageView = UIImageView()
        imageView.image = UIImage(named: imageName)
        imageView.contentMode = .scaleAspectFit
        column.addSubview(imageView)
        imageView.snp.makeConstraints { make in
            make.top.centerX.equalToSuperview()
            make.width.height.equalTo(120.fit)
        }
        if imageView.image == nil {
            Console.log("[Subscribe1] 缺少图标 \(imageName)")
        }
        
        let label = UILabel()
        label.text = title
        label.font = .medium17
        label.textColor = Subscribe100Design.primaryText
        label.textAlignment = .center
        column.addSubview(label)
        label.snp.makeConstraints { make in
            make.top.equalTo(imageView.snp.bottom).offset(4.fit)
            make.leading.trailing.bottom.equalToSuperview()
        }
        return column
    }
    
    /// 底部下划线文案按钮
    private func makeFooterButton(title: String, action: Selector) -> UIButton {
        let button = UIButton()
        let attr = NSAttributedString(
            string: title,
            attributes: [
                .font: UIFont.medium14,
                .foregroundColor: Subscribe100Design.footerMuted,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ]
        )
        button.setAttributedTitle(attr, for: .normal)
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }
    
    // MARK: - Actions
    
    @objc private func trialAction() {
        trialBtn.isSelected.toggle()
        updateTrialRowAppearance()
        updateTimeContainerMessage()
    }
    
    /// 设计稿开关行始终是白底胶囊，选中态只体现在 `btn_sub_on` / `btn_sub_off`。
    private func updateTrialRowAppearance() {
        guard let box = trialContainerView else { return }
        box.layer.borderWidth = 0
        box.backgroundColor = Subscribe100Design.trialFill
    }
    
    // MARK: - Update UI
    
    private func updateTimeContainerMessage() {
        let isTrial = trialBtn.isSelected
        if isTrial, let trialId = trialProductId {
            tryButtonLabel.text = "Try Free".aglocal
            dueTodayLabel.text = "Due today".aglocal
            saveLabel.text = IAP.zeroPrice(for: trialId)
            
            freeTrialLabel.isHidden = false
            
            // 当前日期 +3 天（用户区域短日期）
            let currentDate = Date()
            let futureDate = Calendar.current.date(byAdding: .day, value: 3, to: currentDate) ?? currentDate
            let formatter = DateFormatter()
            formatter.locale = .current
            formatter.setLocalizedDateFormatFromTemplate("yMd")
            let formattedDate = formatter.string(from: futureDate)
            dueDateLabel.text = String(format: "Due %@".aglocal, formattedDate)
            
            // 设计稿第二行右侧仅展示价格，不附带周期后缀
            if let price = IAP.price(for: trialId) {
                priceLabel.text = price
            } else {
                priceLabel.text = "-"
            }
        } else if let noTrialId = noTrialProductId {
            tryButtonLabel.text = "Try".aglocal
            dueTodayLabel.text = noTrialId.period.unit
            saveLabel.text = "Save 90%".aglocal
            freeTrialLabel.isHidden = true
            dueDateLabel.text = "Auto-renewable".aglocal
            
            if let price = IAP.price(for: noTrialId) {
                priceLabel.text = "\(price)/\(noTrialId.period.rawValue)"
            } else {
                priceLabel.text = "-/-"
            }
        } else {
            // 价格未拉取完成时给出稳定兜底
            tryButtonLabel.text = "Try Free".aglocal
            dueTodayLabel.text = "Due today".aglocal
            saveLabel.text = "$0.00"
            freeTrialLabel.isHidden = false
            dueDateLabel.text = "--"
            priceLabel.text = "-"
        }
    }
    
    // MARK: - Animation
    
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            stopPercentReduceAnimation()
        }
    }
    
    private func startPercentReduceAnimation() {
        stopPercentReduceAnimation()
        performOneAnimationCycle()
    }
    
    private func stopPercentReduceAnimation() {
        animationTimer?.invalidate()
        animationTimer = nil
        
        usedPercentageView.layer.removeAllAnimations()
        usedPercentLbl.layer.removeAllAnimations()
        progressBgView.layer.removeAllAnimations()
        progressView.layer.removeAllAnimations()
        
        flickerProgressIv.isHidden = true
    }
    
    private func performOneAnimationCycle() {
        usedPercentageView.alpha = 0.0
        progressBgView.alpha = 0.0
        currentUsedPercent = originPercentValue
        updateUsedPercent()
        usedPercentLbl.textColor = usedPercentBeginColor
        
        progressView.backgroundColor = usedPercentBeginColor
        progressView.frame = CGRect(x: 0, y: 0, width: progressMaxWidth, height: progressBarHeight)
        
        flickerProgressIv.isHidden = true
        
        UIView.animate(withDuration: appearDuration) { [weak self] in
            guard let self = self else { return }
            self.usedPercentageView.alpha = 1.0
            self.progressBgView.alpha = 1.0
        } completion: { [weak self] finished in
            guard let self = self, finished else { return }
            self.performFlickerAnimation()
        }
    }
    
    private func performFlickerAnimation() {
        // 无高光图时跳过闪烁，直接进入百分比动画
        guard flickerProgressIv.image != nil else {
            performColorAndPercentChange()
            return
        }
        
        let flickerInterval = 0.15
        let flickerCount = Int(flickerDuration / flickerInterval / 2)
        
        var currentFlicker = 0
        
        animationTimer = Timer.scheduledTimer(withTimeInterval: flickerInterval, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            
            self.flickerProgressIv.isHidden.toggle()
            currentFlicker += 1
            
            if currentFlicker >= flickerCount * 2 {
                timer.invalidate()
                self.animationTimer = nil
                self.flickerProgressIv.isHidden = true
                self.performColorAndPercentChange()
            }
        }
        
        RunLoop.main.add(animationTimer!, forMode: .common)
    }
    
    private func performColorAndPercentChange() {
        animatePercentAndProgressReduce()
        
        UIView.animate(withDuration: toMiddleDuration) { [weak self] in
            guard let self = self else { return }
            self.usedPercentLbl.textColor = self.usedPercentMiddleColor
            self.progressView.backgroundColor = self.usedPercentMiddleColor
        } completion: { [weak self] finished in
            guard let self = self, finished else { return }
            
            UIView.animate(withDuration: self.toEndDuration) { [weak self] in
                guard let self = self else { return }
                self.usedPercentLbl.textColor = self.usedPercentEndColor
                self.progressView.backgroundColor = self.usedPercentEndColor
            } completion: { [weak self] finished in
                guard let self = self, finished else { return }
                
                DispatchQueue.main.asyncAfter(deadline: .now() + self.stayDuration) { [weak self] in
                    guard let self = self else { return }
                    self.performDisappearAnimation()
                }
            }
        }
    }
    
    private func animatePercentAndProgressReduce() {
        let startPercent = originPercentValue
        let endPercent = endPercentValue
        let totalSteps = startPercent - endPercent
        guard totalSteps > 0 else { return }
        
        let duration = percentReduceDuration
        let intervalPerStep = duration / Double(totalSteps)
        
        let maxWidth = progressMaxWidth
        let startWidth = maxWidth
        let endWidth = maxWidth * CGFloat(endPercent) / CGFloat(startPercent)
        
        var currentStep = 0
        
        animationTimer = Timer.scheduledTimer(withTimeInterval: intervalPerStep, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            
            currentStep += 1
            self.currentUsedPercent = startPercent - currentStep
            self.updateUsedPercent()
            
            let progress = CGFloat(totalSteps - currentStep) / CGFloat(totalSteps)
            let newWidth = endWidth + (startWidth - endWidth) * progress
            self.progressView.frame = CGRect(x: 0, y: 0, width: newWidth, height: self.progressBarHeight)
            
            if currentStep >= totalSteps {
                timer.invalidate()
                self.animationTimer = nil
            }
        }
        
        if let timer = animationTimer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }
    
    private func performDisappearAnimation() {
        UIView.animate(withDuration: disappearDuration) { [weak self] in
            guard let self = self else { return }
            self.usedPercentageView.alpha = 0.0
            self.progressBgView.alpha = 0.0
        } completion: { [weak self] finished in
            guard let self = self, finished else { return }
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self = self, self.superview != nil else { return }
                self.performOneAnimationCycle()
            }
        }
    }
    
    private func updateUsedPercent() {
        usedPercentLbl.text = "\(currentUsedPercent)%"
    }
    
    // MARK: - Animation Helpers
    
    private var progressMaxWidth: CGFloat {
        226.fit
    }
    
    /// 设计稿进度条高度 16
    private var progressBarHeight: CGFloat {
        16.fit
    }
    
    private var originPercentValue: Int {
        97
    }
    
    private var endPercentValue: Int {
        10
    }
    
    private var appearDuration: TimeInterval {
        0.15
    }
    
    private var flickerDuration: TimeInterval {
        0.91
    }
    
    private var toMiddleDuration: TimeInterval {
        0.21
    }
    
    private var toEndDuration: TimeInterval {
        0.88
    }
    
    private var stayDuration: TimeInterval {
        1.05
    }
    
    private var disappearDuration: TimeInterval {
        0.8
    }
    
    private var percentReduceDuration: TimeInterval {
        toMiddleDuration + toEndDuration
    }
    
    private var usedPercentBeginColor: UIColor {
        Subscribe100Design.accentRed
    }
    
    private var usedPercentMiddleColor: UIColor {
        UIColor.create("#F99E43")
    }
    
    private var usedPercentEndColor: UIColor {
        UIColor.create("#46DB71")
    }
}
