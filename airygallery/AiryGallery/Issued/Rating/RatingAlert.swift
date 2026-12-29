//
//  RatingAlert.swift
//  litegallery
//
//  Figma 1151:4613（未评分）/ 1151:4748（已评分）
//

import Foundation
import UIKit
import SnapKit
import SwifterKnife
import SwiftyTiger

fileprivate var RatingWindow: UIWindow? = {
    let window = UIWindow(frame: UIScreen.main.bounds)
    window.windowLevel = UIWindow.Level.init(UIWindow.Level.alert.rawValue + 1)
    window.isHidden = true
    return window
}()

class RatingAlert: BaseView {
    static let maxStars: Int = 5

    /// Figma 1151:4731 / 1151:4866
    private enum Design {
        /// 遮罩 rgba(20,28,82,0.28)
        static let dimOverlay = Theme.Color.textPrimary.withAlphaComponent(0.28)
        static let primaryText = Theme.Color.textPrimary
        static let secondaryText = Theme.Color.textSecondary
        /// 未评分按钮 #DCE2EB
        static let buttonDisabledBg = UIColor(hex: 0xDCE2EB)
        /// 卡片投影 rgba(91,142,213,0.15)
        static let cardShadow = UIColor(hex: 0x5B8ED5)
    }

    var cfg: RatingCfg = RatingCfg(scene: .cleanupSubClose) {
        didSet {
            applyCfgCopy()
        }
    }

    // MARK: - 私有子视图

    /// 白色卡片：342 宽、圆角 24，高度跟着文案走
    private let popupView = UIView()
    private var titleLbl: UILabel!
    private var subTitleLbl: UILabel!
    private var starsRow: UIView!
    private var starBtns: [UIButton] = []
    private var ratingBtn: UIButton!
    private var closeBtn: UIButton!

    private var completion: ((Int?) -> Void)?
    private var stars: Int = 0
    private var maxStars: Int { Self.maxStars }

    // MARK: - 构建布局

    override func setup() {
        backgroundColor = Design.dimOverlay

        buildPopup()
        buildContent()
        buildCloseButton()
        applyCfgCopy()
        refreshStars()
    }

    private func buildPopup() {
        popupView.backgroundColor = .white
        popupView.layer.cornerRadius = 24.fit
        popupView.layer.borderWidth = 1
        popupView.layer.borderColor = UIColor.white.cgColor
        popupView.layer.shadowColor = Design.cardShadow.cgColor
        popupView.layer.shadowOpacity = 0.15
        popupView.layer.shadowRadius = 20.fit
        popupView.layer.shadowOffset = CGSize(width: 0, height: 8.fit)
        addSubview(popupView)
        popupView.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.width.equalTo(342.fit)
        }
    }

    private func buildContent() {
        // 内容列：左右 24，上 56 给关闭按钮留空，下 32。文案、星星、按钮之间 gap 24
        let content = UIView()
        popupView.addSubview(content)
        content.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(56.fit)
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.bottom.equalToSuperview().offset(-32.fit)
        }

        // 标题 Nunito Bold 22、行高 28
        titleLbl = UILabel()
        titleLbl.textColor = Design.primaryText
        titleLbl.font = Theme.Font.bold(22)
        titleLbl.numberOfLines = 0
        titleLbl.textAlignment = .center
        content.addSubview(titleLbl)
        titleLbl.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
        }

        subTitleLbl = UILabel()
        subTitleLbl.numberOfLines = 0
        subTitleLbl.textAlignment = .center
        content.addSubview(subTitleLbl)
        subTitleLbl.snp.makeConstraints { make in
            make.top.equalTo(titleLbl.snp.bottom).offset(12.fit)
            make.leading.trailing.equalToSuperview()
        }

        // 星星行：5×40，间距 16
        buildStarsRow(in: content)

        // Rate now：274×48 胶囊。没选星是灰底，选了星用 btn_saved_done
        ratingBtn = UIButton(type: .custom)
        ratingBtn.titleLabel?.font = Theme.Font.bold(16)
        ratingBtn.titleLabel?.adjustsFontSizeToFitWidth = true
        ratingBtn.titleLabel?.minimumScaleFactor = 0.7
        ratingBtn.layer.cornerRadius = 24.fit
        ratingBtn.clipsToBounds = true
        ratingBtn.addTarget(self, action: #selector(ratingAction), for: .touchUpInside)
        content.addSubview(ratingBtn)
        ratingBtn.snp.makeConstraints { make in
            make.top.equalTo(starsRow.snp.bottom).offset(24.fit)
            make.centerX.bottom.equalToSuperview()
            make.width.equalTo(274.fit)
            make.height.equalTo(48.fit)
        }
    }

    private func buildStarsRow(in parent: UIView) {
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 16.fit
        stack.alignment = .center
        parent.addSubview(stack)
        stack.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalTo(subTitleLbl.snp.bottom).offset(24.fit)
            make.height.equalTo(40.fit)
        }
        starsRow = stack

        // ic_best_star 是 Best 角标上的白星，放在白卡片上完全看不见。
        // 黄色那张被存成了带空格的 ic_best_star 1，这里只用它做选中态。
        let nor = UIImage(named: "ic_best_star_off")?.withRenderingMode(.alwaysOriginal)
        let sel = UIImage(named: "ic_best_star_on")?.withRenderingMode(.alwaysOriginal)
        if nor == nil {
            print("[Rating] ic_best_star_off 资源缺失，未选星星不显示")
        }
        if sel == nil {
            print("[Rating] ic_best_star_on 资源缺失，选中星星不显示")
        }
        for _ in 0..<maxStars {
            let btn = UIButton(type: .custom)
            btn.setImage(nor, for: .normal)
            btn.setImage(sel, for: .selected)
            // 按下时不要灰底 / 变暗高亮
            btn.setImage(nor, for: .highlighted)
            btn.setImage(sel, for: [.selected, .highlighted])
            btn.adjustsImageWhenHighlighted = false
            btn.showsTouchWhenHighlighted = false
            btn.backgroundColor = .clear
            btn.imageView?.contentMode = .scaleAspectFit
            btn.addTarget(self, action: #selector(starTapped(_:)), for: .touchUpInside)
            btn.snp.makeConstraints { make in
                make.width.height.equalTo(40.fit)
            }
            stack.addArrangedSubview(btn)
            starBtns.append(btn)
        }
    }

    private func buildCloseButton() {
        // ic_close 本身就是白底圆按钮，放在卡片左上 15
        closeBtn = UIButton(type: .custom)
        closeBtn.setImage(UIImage(named: "ic_close"), for: .normal)
        closeBtn.imageView?.contentMode = .scaleAspectFit
        if closeBtn.image(for: .normal) == nil {
            print("[Rating] ic_close 资源缺失，关闭按钮不显示")
        }
        closeBtn.addTarget(self, action: #selector(closeAction), for: .touchUpInside)
        popupView.addSubview(closeBtn)
        closeBtn.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(15.fit)
            make.leading.equalToSuperview().offset(15.fit)
            make.width.height.equalTo(32.fit)
        }
    }

    // MARK: - 文案 / 状态

    private func applyCfgCopy() {
        titleLbl?.text = cfg.title.aglocal

        let ps = NSMutableParagraphStyle()
        ps.alignment = .center
        ps.minimumLineHeight = 22.fit
        subTitleLbl?.attributedText = NSAttributedString(
            string: cfg.subTitle.aglocal,
            attributes: [
                .paragraphStyle: ps,
                .font: Theme.Font.medium(16),
                .foregroundColor: Design.secondaryText
            ]
        )
        ratingBtn?.setTitle(cfg.button.aglocal, for: .normal)
    }

    private func refreshStars() {
        for (i, btn) in starBtns.enumerated() {
            btn.isSelected = i < stars
        }
        applyButtonStyle(rated: stars > 0)
    }

    /// 未评分：#DCE2EB + #828FA1。已评分：btn_saved_done 蓝胶囊，白字。
    private func applyButtonStyle(rated: Bool) {
        if rated {
            ratingBtn.backgroundColor = .clear
            if let image = UIImage(named: "btn_saved_done")?.resizableImage(
                withCapInsets: UIEdgeInsets(top: 16, left: 40, bottom: 16, right: 40),
                resizingMode: .stretch) {
                ratingBtn.setBackgroundImage(image, for: .normal)
            } else {
                ratingBtn.setBackgroundImage(nil, for: .normal)
                ratingBtn.backgroundColor = Theme.Color.accent
                print("[Rating] btn_saved_done 资源缺失，评分按钮改用纯色")
            }
            ratingBtn.setTitleColor(.white, for: .normal)
        } else {
            ratingBtn.setBackgroundImage(nil, for: .normal)
            ratingBtn.backgroundColor = Design.buttonDisabledBg
            ratingBtn.setTitleColor(Design.secondaryText, for: .normal)
        }
        // 没选星时按钮看起来是禁用的，点击仍由 ratingAction 拦住
        ratingBtn.isEnabled = true
    }

    // MARK: - 展示入口

    static func show(_ cfg: RatingCfg? = nil, _ completion: @escaping (Int?) -> Void) {
        let view = RatingAlert()
        if let cfg { view.cfg = cfg }
        view.frame = UIScreen.main.bounds
        if RatingWindow == nil {
            RatingWindow = UIWindow(frame: UIScreen.main.bounds)
            RatingWindow!.windowLevel = .init(UIWindow.Level.alert.rawValue + 1)
        }
        view.completion = completion
        RatingWindow?.isHidden = false
        RatingWindow?.addSubview(view)
        // 埋点：评分弹窗展示
        Statistics.trackRatingShow()
    }

    /// 测试页预览：绕过 RatingManager 频次/开关限制
    static func showForDebug() {
        show(RatingCfg(scene: .cleanupSubClose)) { _ in }
    }
}

// MARK: - Actions

extension RatingAlert {

    @objc private func starTapped(_ btn: UIButton) {
        guard let idx = starBtns.firstIndex(of: btn) else { return }
        stars = idx + 1
        refreshStars()
    }

    @objc private func ratingAction() {
        guard stars > 0 else { return }
        // 埋点：评分按钮；object=星数，entrance=2
        Statistics.trackRatingClick(entrance: 2, stars: stars)
        completion?(stars)
        dismiss()
    }

    @objc private func closeAction() {
        // 埋点：关闭按钮；entrance=1
        Statistics.trackRatingClick(entrance: 1)
        completion?(nil)
        dismiss()
    }

    func dismiss() {
        removeFromSuperview()
        RatingWindow = nil
    }
}
