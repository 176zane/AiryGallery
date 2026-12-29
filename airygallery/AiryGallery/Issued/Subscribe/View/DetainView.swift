//
//  DetainView.swift
//  VideoCutter
//
//  Created by 李阳 on 2021/9/6.
//  Copyright © 2021 gomo. All rights reserved.
//

import UIKit
import SwiftyTiger
import SwifterKnife
import SwiftyIAP
import SwiftyIssued
internal import StoreKit
import SnapKit

class DetainView: UIView {
    
    let subCfg: SubscribeCfg
    
    override init(frame: CGRect) {
        fatalError("init(frame:) has not been implemented")
    }
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    convenience init(cfg: SubscribeCfg) {
        self.init(cfg: cfg, frame: .zero)
    }
    init(cfg: SubscribeCfg, frame: CGRect) {
        subCfg = cfg
        super.init(frame: frame)
        
        backgroundColor = .black.withAlphaComponent(0.4)
        setup()
    }
    
    func setup() { }
    
    func reload(with cfg: SubscribeCfg) { }
    
    @objc fileprivate func closeButtonDidClick() {
        // 6
        track(op: .c000("sub_shut"), oj: "2")
        dismiss(false)
    }
    @objc fileprivate func purchaseButtonDidClick() {
        guard let productId = subCfg.detainment_sku_list.first else { return }
        let idString = productId.rawValue
        // 11
        track(op: .c000("sub_retain"), oj: idString)
        HUD.Loading.showSmallWithoutTip()
        
        
        let entrance = subCfg.scene.detainEntrance
        
        Statistics.willPurchase(subCfg: subCfg,
                                entrance: entrance,
                                productId: productId,
                                detain: true)
        IAP.purchaseProduct(with: productId.rawValue) { result in
            HUD.Loading.dismiss()
           
            switch result {
            case let .purchased(item: item):
                Statistics.didPurchase(subCfg: self.subCfg,
                                       entrance: entrance,
                                       productId: productId,
                                       receipt: item,
                                       detain: true)
                self.track(op: .a000("sub_retain_success"), oj: idString)
                self.dismiss(true)
            case .cancelled:
                Statistics.failPurchase(subCfg: self.subCfg,
                                        entrance: entrance,
                                        productId: productId,
                                        detain: true)
                self.track(op: .a000("sub_retain_fail"), oj: idString)
            default:
                Statistics.failPurchase(subCfg: self.subCfg,
                                        entrance: entrance,
                                        productId: productId,
                                        detain: true)
                self.track(op: .a000("sub_retain_fail"), oj: idString)
                self.showAlert(title: "subscribe_buy_fail".aglocal, subTitle: "")
            }
        }
    }
    
    func showAlert(title: String, subTitle: String) {
        let alertController = UIAlertController(title: title, message: subTitle, preferredStyle: .alert)
        let okAction = UIAlertAction(title: "common_ok".aglocal, style: .default) { [weak self] _ in
            SubManager.window.rootViewController = nil
            self?.dismiss(false)
        }
        alertController.addAction(okAction)
        
        // 创建一个临时的 UIWindow 来展示 alert
        let rootVC = UIViewController()
        rootVC.view.backgroundColor = .clear
        SubManager.window.rootViewController = rootVC
        // 延迟一下确保 window 已经完全显示
        DispatchQueue.main.async {
            rootVC.present(alertController, animated: false)
        }
    }
    
    
    private func dismiss(_ purchased: Bool) {
        removeFromSuperview()
        dismissClosure?(purchased)
        dismissClosure = nil
    }
    
    func show(on view: UIView,
              dismiss: ((Bool) -> Void)? = nil) {
        reload(with: subCfg)
        frame = view.bounds
        view.addSubview(self)
        dismissClosure = dismiss
        
        // 10
        track(op: .f000("sub_retain"))
        guard let productId = subCfg.detainment_sku_list.first else { return }
        let entrance = subCfg.scene.detainEntrance
        let aid = "\(subCfg.aid)"
        Tiger.begin5("f000")
            .object(productId.rawValue)
            .entrance("\(entrance)")
            .table("\(subCfg.detainment_style)")
            .remark(aid).upload()
    }
    deinit {
        Console.log("\(type(of: self)) deinit")
    }
    
    private var dismissClosure: ((Bool) -> Void)?
    
    
    /// 订阅统计
    /// - Parameters:
    ///   - op: 操作码(见操作码对应表)
    ///   - oj: 统计对象 
    private func track(op: Statistics.Operation, oj: String = "") {
        let mk = Issued.mediaSource ?? ""
        let cfg = subCfg
        let et = "\(cfg.scene.detainEntrance)"
        Statistics.opcode(op).object(oj)
            .table("\(cfg.detainment_style)")
            .remark(mk).entrance(et)
            .assocObject("\(cfg.aid)").upload4()
    }
}


class Detain1001View: DetainView {
    
    // MARK: - Figma「v1.0.1挽留弹窗1001」1149:3884 设计令牌
    private enum Detain1001Design {
        /// 全屏遮罩 rgba(37,60,98,0.33)
        static let dimOverlay = UIColor.create("#253C62", alpha: 0.33)
        static let cardFill = UIColor.create("#FBFCFF")
        static let accentBlue = UIColor.create("#5082FF")
        /// 倒计时数字底：白 80%
        static let digitBackground = UIColor.white.withAlphaComponent(0.8)
        /// 数字格描边：#5082FF 28%
        static let digitBorder = UIColor.create("#5082FF", alpha: 0.28)
        static let digitText = UIColor.create("#5082FF")
        static let primaryText = UIColor.create("#141C52")
        static let secondaryText = UIColor.create("#828FA1")
    }
    
    // MARK: - Properties
    
    private var closeBtn: UIButton!
    private var continueBtn: UIButton!
    private var priceLabel: UILabel!
    private var minute1Label: UILabel!
    private var minute2Label: UILabel!
    private var second1Label: UILabel!
    private var second2Label: UILabel!
    private var countdownTimer: Timer?
    private var remainingSeconds: Int = 10
    
    private var contentView: UIView!
    
    deinit {
        stopCountdown()
        Console.log("Detain1001View deinit")
    }
    
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            stopCountdown()
        }
    }
    
    override func setup() {
        backgroundColor = Detain1001Design.dimOverlay
        
        // 弹窗宽 342、圆角 30，居中。高度不写死。
        // 标题、价格、「Only Today」都会换行，写死 474 时多出来的行会被裁掉。
        contentView = UIView()
        contentView.backgroundColor = Detain1001Design.cardFill
        contentView.layer.cornerRadius = 30.fit
        contentView.clipsToBounds = true
        addSubview(contentView)
        contentView.snp.makeConstraints { make in
            make.centerX.centerY.equalToSuperview()
            make.width.equalTo(342.fit)
        }
        
        // IUO 直接赋给 let 会被推断成可选，这里显式解开
        let clipView: UIView = contentView
        
        // 头图 342×269，贴在卡片顶部
        let headerIv = UIImageView()
        headerIv.image = UIImage(named: "bg_sub_pop_1001")
        headerIv.contentMode = .scaleAspectFill
        headerIv.clipsToBounds = true
        clipView.addSubview(headerIv)
        headerIv.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
            make.height.equalTo(269.fit)
        }
        if headerIv.image == nil {
            Console.log("[Detain1001] 缺少头图 bg_sub_pop_1001")
        }
        
        // 关闭：ic_close 是 44pt 毛玻璃圆，距卡片右上 16
        closeBtn = UIButton(type: .custom)
        closeBtn.setImage(UIImage(named: "ic_close"), for: .normal)
        closeBtn.imageView?.contentMode = .scaleAspectFit
        closeBtn.addTarget(self, action: #selector(closeAction), for: .touchUpInside)
        clipView.addSubview(closeBtn)
        closeBtn.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-16.fit)
            make.top.equalToSuperview().offset(16.fit)
            make.width.height.equalTo(44.fit)
        }
        if closeBtn.image(for: .normal) == nil {
            Console.log("[Detain1001] 缺少关闭按钮 ic_close")
        }

        
        // 倒计时：top 205，数字格 44×48，间距 8，压在头图下沿
        let timerContainer = UIView()
        clipView.addSubview(timerContainer)
        timerContainer.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalToSuperview().offset(205.fit)
            make.height.equalTo(48.fit)
        }
        
        minute1Label = createTimerDigitLabel("0")
        minute2Label = createTimerDigitLabel("0")
        let colon = createTimerColonView()
        second1Label = createTimerDigitLabel("1")
        second2Label = createTimerDigitLabel("0")
        
        timerContainer.addSubview(minute1Label)
        timerContainer.addSubview(minute2Label)
        timerContainer.addSubview(colon)
        timerContainer.addSubview(second1Label)
        timerContainer.addSubview(second2Label)
        
        let digitWidth = 44.fit
        let spacing = 8.fit
        
        minute1Label.snp.makeConstraints { make in
            make.leading.top.bottom.equalToSuperview()
            make.width.equalTo(digitWidth)
        }
        minute2Label.snp.makeConstraints { make in
            make.leading.equalTo(minute1Label.snp.trailing).offset(spacing)
            make.top.bottom.equalToSuperview()
            make.width.equalTo(digitWidth)
        }
        colon.snp.makeConstraints { make in
            make.leading.equalTo(minute2Label.snp.trailing).offset(spacing)
            make.centerY.equalToSuperview()
            make.width.equalTo(12.fit)
            make.height.equalTo(48.fit)
        }
        second1Label.snp.makeConstraints { make in
            make.leading.equalTo(colon.snp.trailing).offset(spacing)
            make.top.bottom.equalToSuperview()
            make.width.equalTo(digitWidth)
        }
        second2Label.snp.makeConstraints { make in
            make.leading.equalTo(second1Label.snp.trailing).offset(spacing)
            make.top.bottom.trailing.equalToSuperview()
            make.width.equalTo(digitWidth)
        }
        
        let titleLabel = UILabel()
        titleLabel.text = "Just For New Users!".aglocal
        titleLabel.font = Theme.Font.bold(22)
        titleLabel.textColor = Detain1001Design.primaryText
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0
        // 不设这个宽度，多行标题第一帧会按一行算高度，卡片长不开。
        titleLabel.preferredMaxLayoutWidth = 294.fit
        // 文案变高时不许被压扁，多出来的高度交给卡片。
        titleLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        clipView.addSubview(titleLabel)
        titleLabel.snp.makeConstraints { make in
            make.top.equalTo(timerContainer.snp.bottom).offset(24.fit)
            make.centerX.equalToSuperview()
            make.width.equalTo(294.fit)
        }
        
        priceLabel = UILabel()
        priceLabel.numberOfLines = 0
        priceLabel.preferredMaxLayoutWidth = 294.fit
        priceLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        clipView.addSubview(priceLabel)
        priceLabel.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalTo(titleLabel.snp.bottom).offset(10.fit)
            make.width.equalTo(294.fit)
        }
        
        let onlyTodayLabel = UILabel()
        onlyTodayLabel.text = "Only Today".aglocal
        onlyTodayLabel.font = .bold14
        onlyTodayLabel.textColor = Detain1001Design.accentBlue
        onlyTodayLabel.textAlignment = .center
        // 译文有的比「Only Today」长，换行后也要留在卡片里。
        onlyTodayLabel.numberOfLines = 0
        onlyTodayLabel.preferredMaxLayoutWidth = 294.fit
        onlyTodayLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        clipView.addSubview(onlyTodayLabel)
        onlyTodayLabel.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.width.equalTo(294.fit)
            // 跟在价格下面，间距固定。卡片底部由按钮钉住，高度就跟着这三段文案变。
            make.top.equalTo(priceLabel.snp.bottom).offset(8.fit)
        }
        
        // Continue：294×58。背景用 btn_l，两端圆角不拉伸
        let continueWrapper = UIView()
        continueWrapper.backgroundColor = .clear
        clipView.addSubview(continueWrapper)
        continueWrapper.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.width.equalTo(294.fit)
            // btn_l 原图高 58，按原高度用，避免上下圆角被压扁
            make.height.equalTo(52.fit)
            make.top.equalTo(onlyTodayLabel.snp.bottom).offset(8.fit)
            make.bottom.equalToSuperview().offset(-24.fit)
        }
        
        continueBtn = UIButton(type: .custom)
        continueBtn.backgroundColor = .clear
        applyCapsuleBackground(to: continueBtn)
        continueBtn.setTitle("Continue".aglocal, for: .normal)
        continueBtn.setTitleColor(.white, for: .normal)
        continueBtn.titleLabel?.font = .bold16
        continueBtn.addTarget(self, action: #selector(subscribeAction), for: .touchUpInside)
        continueWrapper.addSubview(continueBtn)
        continueBtn.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        
        let arrowImageView = UIImageView()
        arrowImageView.image = UIImage(named: "ic_sub_arrow")
        continueBtn.addSubview(arrowImageView)
        arrowImageView.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-26.fit)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(20.fit)
        }
        if arrowImageView.image == nil {
            Console.log("[Detain1001] 缺少按钮箭头 ic_sub_arrow")
        }
        
        applyPriceLabelContent("-/-")
        DispatchQueue.main.async { [weak self] in
            self?.startCountdown()
        }
    }
    
    /// `btn_l` 是 326×58 的蓝色胶囊。左右各留 40pt 不拉伸，按钮变窄时只压中间。
    private func applyCapsuleBackground(to button: UIButton) {
        guard let image = UIImage(named: "btn_l") else {
            Console.log("[Detain1001] 缺少按钮背景 btn_l，改用纯色")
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
    
    override func reload(with cfg: SubscribeCfg) {
        guard let productId = subCfg.detainment_sku_list.first else {
            applyPriceLabelContent("-/-")
            return
        }
        
        guard let product = IAP.product(for: productId) else {
            applyPriceLabelContent("-/-")
            return
        }
        
        let normalPrice = product.localizedPrice ?? "-"
        let period = productId.period.rawValue
        
        // 有优惠价时：Just $0.99 for the first week, then $6.99/week
        if let introPrice = product.introductoryPrice,
           introPrice.price.doubleValue > 0,
           let introPriceString = product.localizedPrice(from: introPrice.price) {
            // 设计稿文案：Just $0.99 for the first week, then $6.99/week
            applyPriceLabelContent(
                String(format: "Just %@ for the first week, then %@/%@".aglocal,
                       introPriceString, normalPrice, period)
            )
        } else {
            applyPriceLabelContent("\(normalPrice)/\(period)")
        }
    }
    
    // MARK: - Private Methods
    
    private func applyPriceLabelContent(_ raw: String) {
        // 英文原文里没有换行，靠把 ", then " 换成 ",then\n" 来对齐设计稿。
        // 其他语言的译文自己带换行，不要写成英文的 ", then "，否则会被这句替换打乱。
        let display = raw.replacingOccurrences(of: ", then ", with: ",then\n")
        let priceParagraph = NSMutableParagraphStyle()
        priceParagraph.lineBreakMode = .byWordWrapping
        priceParagraph.alignment = .center
        priceParagraph.lineHeightMultiple = 1.15
        priceLabel.attributedText = NSAttributedString(
            string: display,
            attributes: [
                .font: UIFont.regular14,
                .foregroundColor: Detain1001Design.secondaryText,
                .paragraphStyle: priceParagraph
            ]
        )
    }
    
    private func createTimerDigitLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .bold24
        label.textColor = Detain1001Design.digitText
        label.textAlignment = .center
        label.backgroundColor = Detain1001Design.digitBackground
        label.layer.cornerRadius = 12.fit
        label.layer.borderWidth = 1
        label.layer.borderColor = Detain1001Design.digitBorder.cgColor
        label.clipsToBounds = true
        return label
    }
    
    /// 倒计时冒号：设计稿是 22 Bold 的「:」，颜色 #828FA1。
    private func createTimerColonView() -> UIView {
        let label = UILabel()
        label.text = ":"
        label.font = Theme.Font.bold(22)
        label.textColor = Detain1001Design.secondaryText
        label.textAlignment = .center
        return label
    }
    
    private func startCountdown() {
        stopCountdown()
        remainingSeconds = 10
        refreshCountdownLabels()
        
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            self.updateCountdown()
        }
        
        if let timer = countdownTimer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }
    
    private func stopCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
    }
    
    private func updateCountdown() {
        if remainingSeconds > 0 {
            remainingSeconds -= 1
            refreshCountdownLabels()
        } else {
            stopCountdown()
        }
    }
    
    private func refreshCountdownLabels() {
        let minutes = remainingSeconds / 60
        let seconds = remainingSeconds % 60
        minute1Label.text = "\(minutes / 10)"
        minute2Label.text = "\(minutes % 10)"
        second1Label.text = "\(seconds / 10)"
        second2Label.text = "\(seconds % 10)"
    }
    
    // MARK: - Actions
    
    @objc private func closeAction() {
        closeButtonDidClick()
    }
    
    @objc private func subscribeAction() {
        purchaseButtonDidClick()
    }
}
