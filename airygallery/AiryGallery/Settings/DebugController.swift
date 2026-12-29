//
//  DebugController.swift
//  AiryGallery
//
//  调试页。入口只在 App.logEnable 打开时从设置页进入。
//  测试项加在 TestCase 里。Vision 标签开关默认关闭。
//

import UIKit
import SnapKit
import SwifterKnife
import SwiftyTiger
import SwiftyIAP

/// 调试开关。没写过的键按关闭处理，避免正式路径把调试信息露出来。
enum DebugFlags {
    private static let visionLabelsKey = "airy.debug.showVisionLabels"

    static var showVisionLabels: Bool {
        get { UserDefaults.standard.bool(forKey: visionLabelsKey) }
        set { UserDefaults.standard.set(newValue, forKey: visionLabelsKey) }
    }
}

final class DebugController: UIViewController {

    /// 跟着设置页走。年鉴设置进来用 bg_yearbook，其余仍是 bg_clean。
    private let backgroundName: String

    init(backgroundName: String = "bg_clean") {
        self.backgroundName = backgroundName
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// 原有两项留在最前。后面是 lite 调试页的测试项，行为对齐 lite 的 DebugViewController。
    /// 文案固定中文，不走多语言。调试页只给自己看，不该跟着系统语言变。
    private enum TestCase: String, CaseIterable {
        case showOnboarding = "显示引导页"
        case showVisionLabels = "显示 Vision 标签"

        case assumePurchase = "假想已订阅"
        case assumeNoPurchase = "假想未订阅"
        case assumeNil = "重置假想订阅设置"

        case subFirstLaunch = "订阅场景-首次启动"
        case subSecondLaunch = "订阅场景-非首次启动"
        case subClean = "订阅场景-清理删除"
        /// lite 里这一项叫 Travel，走的是旧场景 share。这边场景 4 已改成 sky。
        case subSky = "订阅场景-编辑保存"
        case subUpperRight = "订阅场景-右上角会员"

        case subStyle001 = "订阅页-样式001 (Subscribe1)"
        case subStyle002 = "订阅页-样式002 (Subscribe2)"
        case subDetain1001 = "挽留弹窗-1001 (关订阅页后弹出)"

        case ratingShow = "评分弹窗-立即弹出"
        case ratingOutDate = "评分五星测试到期时间"
        case ratingClear = "清空评分记录"
        case kcClear = "KeyChain 清除所有"

        var title: String {
            switch self {
            case .showVisionLabels:
                let state = DebugFlags.showVisionLabels ? "开" : "关"
                return "\(rawValue) · \(state)"
            case .ratingOutDate:
                // 点一次就换一档期限，标题上把当前档显示出来
                guard let outDate = RatingManager.outDate else { return rawValue }
                return "\(rawValue) (\(outDate.desc))"
            default:
                return rawValue
            }
        }

        func perform(from host: UIViewController) {
            switch self {
            case .showOnboarding:
                let onboarding = OnboardingViewController()
                onboarding.modalPresentationStyle = .fullScreen
                onboarding.onFinished = { [weak host] in
                    host?.dismiss(animated: true)
                }
                host.present(onboarding, animated: true)
            case .showVisionLabels:
                DebugFlags.showVisionLabels.toggle()

            case .assumePurchase:
                IAP.assumePurchased = true
                postPurchaseChange()
            case .assumeNoPurchase:
                IAP.assumePurchased = false
                postPurchaseChange()
            case .assumeNil:
                IAP.assumePurchased = nil
                postPurchaseChange()

            case .subFirstLaunch:
                openSubscribe(scene: .firstLaunch)
            case .subSecondLaunch:
                openSubscribe(scene: .secondLaunch)
            case .subClean:
                openSubscribe(scene: .clean)
            case .subSky:
                openSubscribe(scene: .sky)
            case .subUpperRight:
                openSubscribe(scene: .upperRight)

            case .subStyle001:
                openSubscribe(scene: .firstLaunch, forceStyle: 1)
            case .subStyle002:
                openSubscribe(scene: .firstLaunch, forceStyle: 2)
            case .subDetain1001:
                // 先开订阅页样式 2，关掉之后再弹 1001 挽留
                openSubscribe(scene: .firstLaunch, forceStyle: 2, forceDetainOpen: true)

            case .ratingShow:
                RatingAlert.showForDebug()
            case .ratingOutDate:
                RatingManager.updateOutDate()
            case .ratingClear:
                let showCleared = RatingManager.clearRatingShowTime()
                let sucCleared = RatingManager.clearRatingSucTime()
                if !showCleared || !sucCleared {
                    print("[Debug] 评分记录没清干净，展示记录=\(showCleared)，五星记录=\(sucCleared)")
                }
            case .kcClear:
                do {
                    try Tiger.keychain.deleteAllPasswords()
                } catch {
                    print("[Debug] Keychain 清除失败: \(error)")
                }
            }
        }

        /// 假想订阅变了要通知页面刷新会员状态，否则右上角按钮不会跟着变。
        private func postPurchaseChange() {
            NotificationCenter.default.post(
                name: TIAP.subscriptionStateDidChangeNotification,
                object: self,
                userInfo: nil)
        }

        /// 忽略真实 VIP，按场景打开订阅页。打不开时打日志，避免点了没反应还不知道原因。
        private func openSubscribe(scene: SubscribeScene,
                                   forceStyle: Int? = nil,
                                   forceDetainOpen: Bool? = nil) {
            let opened = SubManager.showDebug(
                scene: scene,
                forceStyle: forceStyle,
                forceDetainOpen: forceDetainOpen)
            if !opened {
                print("[Debug] 订阅页没打开，场景 \(scene.rawValue)，样式 \(forceStyle.map(String.init) ?? "默认")")
            }
        }
    }

    private let items = TestCase.allCases
    private var tableView: UITableView!

    override func viewDidLoad() {
        super.viewDidLoad()
        setupBackground()
        setupChrome()
        setupList()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    private func setupBackground() {
        view.backgroundColor = Theme.Color.background
        let background = UIImageView(image: UIImage(named: backgroundName))
        if background.image == nil {
            print("[Debug] \(backgroundName) 资源缺失，页面只剩底色")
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
        title.text = "调试"
        title.font = Theme.Font.bold(20)
        title.textColor = Theme.Color.textPrimary
        title.textAlignment = .center

        view.addSubviews(back, title)
        back.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.top.equalTo(view.safeAreaLayoutGuide)
            make.size.equalTo(44.fit)
        }
        title.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.centerY.equalTo(back)
            make.leading.greaterThanOrEqualTo(back.snp.trailing).offset(8.fit)
            make.trailing.lessThanOrEqualToSuperview().offset(-(24 + 44).fit)
        }
    }

    private func setupList() {
        let table = UITableView(frame: .zero, style: .plain)
        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 64.fit
        table.dataSource = self
        table.delegate = self
        table.register(DebugCaseCell.self, forCellReuseIdentifier: DebugCaseCell.reuseID)
        tableView = table
        view.addSubview(table)
        table.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.top.equalTo(view.safeAreaLayoutGuide).offset((44 + 16).fit)
        }
        // 五星期限档位变了，列表标题要跟着刷新
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(ratingOutDateChanged),
            name: RatingManager.RatingOutDateDidChangeNotification,
            object: nil)
    }

    @objc private func ratingOutDateChanged() {
        tableView.reloadData()
    }

    @objc private func goBack() {
        navigationController?.popViewController(animated: true)
    }
}

extension DebugController: UITableViewDataSource, UITableViewDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(
            withIdentifier: DebugCaseCell.reuseID, for: indexPath) as! DebugCaseCell
        guard items.indices.contains(indexPath.row) else { return cell }
        let item = items[indexPath.row]
        cell.configure(index: indexPath.row, title: item.title)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard items.indices.contains(indexPath.row) else { return }
        items[indexPath.row].perform(from: self)
        tableView.reloadRows(at: [indexPath], with: .none)
    }
}

/// 调试项一行：序号 + 标题。
private final class DebugCaseCell: UITableViewCell {

    static let reuseID = "DebugCaseCell"

    private let card = UIView()
    private let titleLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none

        card.backgroundColor = UIColor.white.withAlphaComponent(0.9)
        card.layer.cornerRadius = 16.fit
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.white.cgColor

        titleLabel.font = Theme.Font.bold(16)
        titleLabel.textColor = Theme.Color.textPrimary
        titleLabel.numberOfLines = 0

        contentView.addSubview(card)
        card.addSubview(titleLabel)
        card.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.top.equalToSuperview().offset(6.fit)
            make.bottom.equalToSuperview().offset(-6.fit)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(16.fit)
            make.trailing.equalToSuperview().offset(-16.fit)
            make.top.equalToSuperview().offset(14.fit)
            make.bottom.equalToSuperview().offset(-14.fit)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(index: Int, title: String) {
        titleLabel.text = String(format: "%02d. %@", index + 1, title)
    }
}
