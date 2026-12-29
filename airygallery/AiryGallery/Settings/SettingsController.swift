//
//  SettingsController.swift
//  AiryGallery
//
//  设置页（对齐 Figma 840:8695）。
//  展示应用名和版本；用户协议、隐私政策用系统浏览器打开。
//

import UIKit
import SnapKit
import SwifterKnife

final class SettingsController: UIViewController {

    /// 从哪个首页进来就用哪张底图。年鉴用 bg_yearbook，其余仍是 bg_clean。
    private let backgroundName: String

    init(backgroundName: String = "bg_clean") {
        self.backgroundName = backgroundName
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupBackground()
        setupChrome()
        setupCard()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // 设置页展示：f000_settings_show。每次回到这一页都记一次。
        Statistics.trackSettingsShow()
    }

    private func setupBackground() {
        view.backgroundColor = Theme.Color.background
        let background = UIImageView(image: UIImage(named: backgroundName))
        if background.image == nil {
            print("[Settings] \(backgroundName) 资源缺失，页面只剩底色")
        }
        background.contentMode = .scaleAspectFill
        background.clipsToBounds = true
        view.addSubview(background)
        background.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }

    private func setupChrome() {
        let back = UIButton.secondaryBack(target: self, action: #selector(goBack))

        let title = UILabel()
        title.text = "Settings".aglocal
        title.font = Theme.Font.bold(20)
        title.textColor = Theme.Color.textPrimary
        title.textAlignment = .center

        view.addSubviews(back, title)
        back.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.top.equalTo(view.safeAreaLayoutGuide)
            make.size.equalTo(44.fit)
        }
        // 测试入口只在日志打开时出现，避免正式包露出调试页。
        if App.logEnable {
            let debug = UIButton(type: .system)
            debug.setTitle("调试", for: .normal)
            debug.titleLabel?.font = Theme.Font.medium(14)
            debug.setTitleColor(Theme.Color.textSecondary, for: .normal)
            debug.addTarget(self, action: #selector(openDebug), for: .touchUpInside)
            view.addSubview(debug)
            debug.snp.makeConstraints { make in
                make.trailing.equalToSuperview().offset(-24.fit)
                make.centerY.equalTo(back)
                make.height.equalTo(44.fit)
            }
            title.snp.makeConstraints { make in
                make.centerX.equalToSuperview()
                make.centerY.equalTo(back)
                make.leading.greaterThanOrEqualTo(back.snp.trailing).offset(8.fit)
                make.trailing.lessThanOrEqualTo(debug.snp.leading).offset(-8.fit)
            }
        } else {
            title.snp.makeConstraints { make in
                make.centerX.equalToSuperview()
                make.centerY.equalTo(back)
                make.leading.greaterThanOrEqualTo(back.snp.trailing).offset(8.fit)
                make.trailing.lessThanOrEqualToSuperview().offset(-(24 + 44).fit)
            }
        }
    }

    private func setupCard() {
        let card = makeCard()

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let versionText = (version?.isEmpty == false) ? version! : "1.0.0"

        let nameRow = makeValueRow(title: "App Name".aglocal, value: "AiryGallery".aglocal)
        let versionRow = makeValueRow(title: "Version".aglocal, value: versionText)
        let agreementRow = makeLinkRow(title: "User Agreement".aglocal, action: #selector(openAgreement))
        let privacyRow = makeLinkRow(title: "Privacy Policy".aglocal, action: #selector(openPrivacy))

        let stack = UIStackView(arrangedSubviews: [
            nameRow, makeDivider(),
            versionRow, makeDivider(),
            agreementRow, makeDivider(),
            privacyRow
        ])
        stack.axis = .vertical
        stack.spacing = 0

        view.addSubview(card)
        card.addSubview(stack)
        card.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.top.equalTo(view.safeAreaLayoutGuide).offset((44 + 24).fit)
        }
        stack.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(UIEdgeInsets(top: 0, left: 20.fit, bottom: 0, right: 20.fit))
        }

        // 稿 1180:4374：信息卡下面再放一张，联系我们和评分入口。
        // 两张卡之间是 34pt（419 - 124 - 261）。
        let actions = makeCard()
        let contactRow = makeLinkRow(title: "Contact Us".aglocal, action: #selector(openFeedback))
        let rateRow = makeLinkRow(title: "Rate for Us".aglocal, action: #selector(openRating))
        let actionStack = UIStackView(arrangedSubviews: [
            contactRow, makeDivider(), rateRow
        ])
        actionStack.axis = .vertical
        actionStack.spacing = 0
        view.addSubview(actions)
        actions.addSubview(actionStack)
        actions.snp.makeConstraints { make in
            make.leading.trailing.equalTo(card)
            make.top.equalTo(card.snp.bottom).offset(34.fit)
        }
        actionStack.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(UIEdgeInsets(top: 0, left: 20.fit, bottom: 0, right: 20.fit))
        }
    }

    /// 设置页两张白卡片共用同一套圆角、描边和阴影。
    private func makeCard() -> UIView {
        let card = UIView()
        card.backgroundColor = UIColor.white.withAlphaComponent(0.9)
        card.layer.cornerRadius = 24.fit
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.white.cgColor
        card.layer.shadowColor = UIColor(hex: 0x5B8ED5).cgColor
        card.layer.shadowOpacity = 0.15
        card.layer.shadowRadius = 10.fit
        card.layer.shadowOffset = CGSize(width: 0, height: 8.fit)
        return card
    }

    private func makeValueRow(title: String, value: String) -> UIView {
        let row = UIView()
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = Theme.Font.bold(16)
        titleLabel.textColor = Theme.Color.textPrimary

        let valueLabel = UILabel()
        valueLabel.text = value
        valueLabel.font = Theme.Font.medium(14)
        valueLabel.textColor = Theme.Color.textSecondary
        valueLabel.textAlignment = .right

        row.addSubviews(titleLabel, valueLabel)
        titleLabel.snp.makeConstraints { make in
            make.leading.centerY.equalToSuperview()
        }
        valueLabel.snp.makeConstraints { make in
            make.trailing.centerY.equalToSuperview()
            make.leading.greaterThanOrEqualTo(titleLabel.snp.trailing).offset(12.fit)
        }
        row.snp.makeConstraints { make in
            make.height.equalTo(64.fit)
        }
        return row
    }

    private func makeLinkRow(title: String, action: Selector) -> UIControl {
        let row = UIControl()
        row.addTarget(self, action: action, for: .touchUpInside)

        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = Theme.Font.bold(16)
        titleLabel.textColor = Theme.Color.textPrimary
        titleLabel.isUserInteractionEnabled = false

        let chevron = UIImageView(image: UIImage(named: "ic_enter"))
        chevron.contentMode = .scaleAspectFit
        chevron.isUserInteractionEnabled = false

        row.addSubviews(titleLabel, chevron)
        titleLabel.snp.makeConstraints { make in
            make.leading.centerY.equalToSuperview()
            make.trailing.lessThanOrEqualTo(chevron.snp.leading).offset(-12.fit)
        }
        chevron.snp.makeConstraints { make in
            make.trailing.centerY.equalToSuperview()
            make.width.equalTo(8.fit)
            make.height.equalTo(16.fit)
        }
        row.snp.makeConstraints { make in
            make.height.equalTo(64.fit)
        }
        return row
    }

    private func makeDivider() -> UIView {
        let line = UIView()
        line.backgroundColor = UIColor(hex: 0xD1E0F2).withAlphaComponent(0.6)
        line.snp.makeConstraints { make in
            make.height.equalTo(1)
        }
        return line
    }

    @objc private func goBack() {
        navigationController?.popViewController(animated: true)
    }

    @objc private func openDebug() {
        guard App.logEnable else { return }
        navigationController?.pushViewController(
            DebugController(backgroundName: backgroundName),
            animated: true
        )
    }

    @objc private func openAgreement() {
        Link.terms.open()
    }

    @objc private func openPrivacy() {
        Link.privacy.open()
    }

    @objc private func openFeedback() {
        navigationController?.pushViewController(
            FeedbackController(backgroundName: backgroundName),
            animated: true
        )
    }

    /// 设置页的评分入口是用户主动点的。先记 c000_rating，再打开 App Store 评价页。
    @objc private func openRating() {
        Statistics.trackSettingsRatingEntry()
        RatingManager.openAppStoreReview()
    }
}
