//
//  SkyHomeController.swift
//  AiryGallery
//
//  天空一级页。头部、两张创作卡、六类概览和分类卡片按 Figma 734:4013 / 734:3864。
//  分析一开始，还没结果的卡片都播加载动画；某一类拿到照片后只改自己的展示。
//

import UIKit
import Photos
import SnapKit
import SwifterKnife
import Lottie

final class SkyHomeController: UIViewController {

    private let scrollView = UIScrollView()
    private let contentView = UIView()
    private let titleLabel = UILabel()
    private let yearButton = UIControl()
    private let yearLabel = UILabel()
    private let settingsView = UIImageView(image: UIImage(named: "ic_settings"))
    /// 设置按钮左侧的订阅入口。已订阅时这一行会把它收起。
    private let subscribeButton = SubscribeEntryButton()
    private var cards: [SkyKind: SkyCategoryCard] = [:]
    private var overviewCounts: [SkyKind: UILabel] = [:]
    private var overviewItems: [SkyKind: UIStackView] = [:]
    private var overviewCard: UIView?
    private var overviewColumn: UIStackView?
    /// 文案都能放进三列时为 true。放不下就改成设计稿里的三行两列。
    private var overviewIsCompact: Bool?
    private let accessPanel = CleanPhotoAccessView()
    /// 整年扫描时盖住页面的识别弹窗。切走天空页就收起，避免挡住其他标签。
    private let scanHUD = SkyScanLoadingView()
    /// 只有天空页还在前台时才允许弹出扫描弹窗。
    private var isPageActive = false
    /// 扫描进行中，首页每 0.5 秒取一次结果。命中一张不刷新。
    private var scanPollTimer: Timer?
    private let scanPollInterval: TimeInterval = 0.5
    /// 同一次扫描弹窗只记一次展示。收起后再出现才再记。
    private var didTrackSkyLoading = false
    private var categoryColumn: UIStackView?

    override func viewDidLoad() {
        super.viewDidLoad()
        setupBackground()
        setupUI()
        NotificationCenter.default.addObserver(
            self, selector: #selector(onScanUpdate),
            name: .skyScanDidUpdate, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(onAppActive),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        refresh()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateOverviewLayoutIfNeeded()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
        subscribeButton.refresh()
        isPageActive = true
        SkyScanEngine.shared.setPageVisible(true)
        requestPermissionAndStartIfNeeded()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Statistics.trackHomeShow(.sky)
        Statistics.trackSkyShow()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // 切走或进入次级页时停扫，避免和当前页的取图、转场抢 PhotoKit
        isPageActive = false
        scanHUD.dismiss()
        didTrackSkyLoading = false
        stopScanPolling()
        SkyScanEngine.shared.setPageVisible(false)
    }

    deinit {
        scanPollTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    private func setupBackground() {
        view.backgroundColor = Theme.Color.background
        let background = UIImageView(image: UIImage(named: "bg_clean"))
        background.contentMode = .scaleAspectFill
        background.clipsToBounds = true
        view.addSubview(background)
        background.snp.makeConstraints { $0.edges.equalToSuperview() }
    }

    private func setupUI() {
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.backgroundColor = .clear
        scrollView.contentInsetAdjustmentBehavior = .automatic
        scrollView.delegate = self
        view.addSubview(scrollView)
        scrollView.snp.makeConstraints { $0.edges.equalToSuperview() }
        scrollView.addSubview(contentView)
        contentView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
            make.width.equalToSuperview()
        }

        titleLabel.text = "Sky Gallery".aglocal
        titleLabel.font = Theme.Font.bold(28)
        titleLabel.textColor = Theme.Color.textPrimary
        // 右侧多了一颗订阅按钮，长标题让位，避免把年份挤出屏幕。
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        yearLabel.font = Theme.Font.bold(12)
        yearLabel.textColor = Theme.Color.textPrimary.withAlphaComponent(0.7)
        let chevron = UIImageView(image: UIImage(named: "ic_year_select"))
        chevron.contentMode = .scaleAspectFit
        if chevron.image == nil {
            print("[SkyHome] ic_year_select 资源缺失，年份按钮没有箭头")
        }
        yearButton.addSubviews(yearLabel, chevron)
        yearButton.addTarget(self, action: #selector(showYearPicker), for: .touchUpInside)
        yearButton.accessibilityLabel = "Year".aglocal
        yearLabel.snp.makeConstraints { make in
            make.leading.centerY.equalToSuperview()
        }
        chevron.snp.makeConstraints { make in
            make.leading.equalTo(yearLabel.snp.trailing).offset(4.fit)
            make.trailing.centerY.equalToSuperview()
            make.size.equalTo(14.fit)
        }
        yearLabel.text = "in %d".aglocalFormat(with: SkyScanEngine.shared.year)

        settingsView.contentMode = .scaleAspectFit
        settingsView.isUserInteractionEnabled = true
        settingsView.addGestureRecognizer(
            UITapGestureRecognizer(target: self, action: #selector(openSettings)))
        let headerActions = subscribeButton.placed(before: settingsView)

        let draw = creativeCard(
            imageName: "card_sky_draw",
            buttonName: "btn_sky_draw",
            title: "Draw on My Sky".aglocal
        )
        draw.tag = Self.drawCardTag
        let collage = creativeCard(
            imageName: "card_sky_collage",
            buttonName: "btn_sky_collage",
            title: "Collage Poster".aglocal
        )
        collage.tag = Self.collageCardTag
        let featureRow = UIStackView(arrangedSubviews: [draw, collage])
        featureRow.axis = .horizontal
        featureRow.spacing = 12.fit
        featureRow.distribution = .fillEqually

        let overview = makeOverview()
        overviewCard = overview
        contentView.addSubviews(titleLabel, yearButton, headerActions, featureRow, overview)

        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(28.fit)
            // 滚动区域已经让出安全区，再加 8pt。年鉴标题直接钉在安全区下 8pt。
            make.top.equalToSuperview().offset(8.fit)
        }
        yearButton.snp.makeConstraints { make in
            make.leading.equalTo(titleLabel.snp.trailing).offset(8.fit)
            make.centerY.equalTo(titleLabel)
            make.height.equalTo(24.fit)
            make.trailing.lessThanOrEqualTo(headerActions.snp.leading).offset(-8.fit)
        }
        headerActions.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-28.fit)
            make.centerY.equalTo(titleLabel)
        }
        settingsView.snp.makeConstraints { make in
            make.size.equalTo(SubscribeEntryButton.side.fit)
        }
        featureRow.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.top.equalTo(titleLabel.snp.bottom).offset(20.fit)
            make.height.equalTo(108.fit)
        }
        overview.snp.makeConstraints { make in
            make.leading.trailing.equalTo(featureRow)
            make.top.equalTo(featureRow.snp.bottom).offset(20.fit)
            make.height.equalTo(106.fit)
        }

        let rise = makeCard(.riseSet)
        let cloudy = makeCard(.cloudy)
        let night = makeCard(.night)
        let clear = makeCard(.clear)
        let rainbow = makeCard(.rainbow)
        let others = makeCard(.others)
        let rowNight = pairRow(cloudy, night)
        let rowOthers = pairRow(rainbow, others)
        let categories = UIStackView(arrangedSubviews: [rise, rowNight, clear, rowOthers])
        categories.axis = .vertical
        categories.spacing = 20.fit
        categoryColumn = categories

        accessPanel.isHidden = true
        accessPanel.onGrant = { [weak self] in
            self?.requestOrOpenSettings()
        }

        let lower = UIStackView(arrangedSubviews: [categories, accessPanel])
        lower.axis = .vertical
        contentView.addSubview(lower)
        lower.snp.makeConstraints { make in
            make.leading.trailing.equalTo(featureRow)
            make.top.equalTo(overview.snp.bottom).offset(20.fit)
            make.bottom.equalToSuperview().offset(-20.fit)
        }

    }

    /// 创作卡：底图只有插画。标题和圆形箭头是叠上去的，对应设计稿 734:3886 / 734:3892。
    private func creativeCard(imageName: String, buttonName: String, title: String) -> UIView {
        // 卡片自身不切圆角，圆角在底图上。阴影路径按底图的 24pt 圆角算。
        let card = SkyShadowCardView(shadowCornerRadius: 24.fit)
        card.layer.shadowColor = UIColor(hex: 0x5B8ED5).cgColor
        card.layer.shadowOpacity = 0.15
        card.layer.shadowRadius = 10.fit
        card.layer.shadowOffset = CGSize(width: 0, height: 8.fit)
        card.isUserInteractionEnabled = true
        card.accessibilityLabel = title.replacingOccurrences(of: "\n", with: " ")
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapCreative))
        card.addGestureRecognizer(tap)

        let background = UIImageView(image: UIImage(named: imageName))
        background.contentMode = .scaleAspectFill
        background.clipsToBounds = true
        background.layer.cornerRadius = 24.fit
        background.layer.borderWidth = 1
        background.layer.borderColor = UIColor.white.cgColor

        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = Theme.Font.bold(16)
        titleLabel.textColor = Theme.Color.textPrimary
        titleLabel.numberOfLines = 2

        // 资源含阴影留白，36pt 图里的圆钮对齐设计稿左 15、上 73 的 24pt 按钮。
        let button = UIImageView(image: UIImage(named: buttonName))
        button.contentMode = .scaleAspectFit

        card.addSubviews(background, titleLabel, button)
        background.snp.makeConstraints { $0.edges.equalToSuperview() }
        titleLabel.snp.makeConstraints { make in
            make.left.equalToSuperview().offset(15.fit)
            make.top.equalToSuperview().offset(15.fit)
            make.width.lessThanOrEqualTo(150.fit)
        }
        button.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(9.fit)
            make.top.equalToSuperview().offset(69.fit)
            make.size.equalTo(36.fit)
        }
        return card
    }

    private func makeOverview() -> UIView {
        let card = SkyShadowCardView(shadowCornerRadius: 24.fit)
        card.backgroundColor = UIColor.white.withAlphaComponent(0.9)
        card.layer.cornerRadius = 24.fit
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.white.cgColor
        card.layer.shadowColor = UIColor(hex: 0x5B8ED5).cgColor
        card.layer.shadowOpacity = 0.15
        card.layer.shadowRadius = 10.fit
        card.layer.shadowOffset = CGSize(width: 0, height: 8.fit)

        let kinds = SkyKind.allCases
        for kind in kinds {
            _ = overviewItem(kind)
        }
        let column = UIStackView()
        column.axis = .vertical
        column.distribution = .fillEqually
        overviewColumn = column
        card.addSubview(column)
        column.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(UIEdgeInsets(top: 12.fit, left: 14.fit, bottom: 12.fit, right: 14.fit))
        }
        rebuildOverview(compact: true)
        return card
    }

    /// 三列放得下就两行；任一标题超出列宽就换成三行两列。
    private func updateOverviewLayoutIfNeeded() {
        guard let card = overviewCard, card.bounds.width > 1 else { return }
        let compact = overviewTitlesFit(in: card.bounds.width)
        guard compact != overviewIsCompact else { return }
        overviewIsCompact = compact
        rebuildOverview(compact: compact)
        card.snp.updateConstraints { make in
            make.height.equalTo(compact ? 106.fit : 146.fit)
        }
    }

    private func overviewTitlesFit(in cardWidth: CGFloat) -> Bool {
        let inner = cardWidth - 28.fit
        let textWidth = inner / 3 - 28.fit - 8.fit
        guard textWidth > 0 else { return true }
        let font = Theme.Font.bold(12)
        return SkyKind.allCases.allSatisfy { kind in
            let width = (kind.title as NSString).size(withAttributes: [.font: font]).width
            return width <= textWidth
        }
    }

    /// 短文案两行三列：日出、多云、夜空 / 晴空、彩虹、其他。
    /// 长文案三行两列，顺序跟设计稿 734:3590 一致。
    private func rebuildOverview(compact: Bool) {
        guard let column = overviewColumn else { return }
        column.arrangedSubviews.forEach { row in
            column.removeArrangedSubview(row)
            row.removeFromSuperview()
        }
        let rows: [[SkyKind]] = compact
            ? [[.riseSet, .cloudy, .night], [.clear, .rainbow, .others]]
            : [[.riseSet, .cloudy], [.clear, .night], [.rainbow, .others]]
        let spacing: CGFloat = compact ? 8.fit : 6.fit
        for kinds in rows {
            let row = UIStackView()
            row.axis = .horizontal
            row.distribution = .fillEqually
            row.alignment = .center
            for kind in kinds {
                guard let item = overviewItems[kind] else { continue }
                item.spacing = spacing
                row.addArrangedSubview(item)
            }
            column.addArrangedSubview(row)
        }
    }

    private func overviewItem(_ kind: SkyKind) -> UIStackView {
        let icon = UIImageView(image: UIImage(named: kind.iconName))
        icon.contentMode = .scaleAspectFit
        let title = UILabel()
        title.text = kind.title
        title.font = Theme.Font.bold(12)
        title.textColor = Theme.Color.textPrimary
        title.numberOfLines = 1
        title.lineBreakMode = .byTruncatingTail
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.8
        let count = UILabel()
        count.font = Theme.Font.medium(10)
        count.textColor = Theme.Color.textSecondary
        count.text = "%d Pics".aglocalFormat(with: 0)
        overviewCounts[kind] = count

        let text = UIStackView(arrangedSubviews: [title, count])
        text.axis = .vertical
        text.spacing = 2.fit
        text.alignment = .leading
        let row = UIStackView(arrangedSubviews: [icon, text])
        row.axis = .horizontal
        row.spacing = 8.fit
        row.alignment = .center
        icon.snp.makeConstraints { $0.size.equalTo(28.fit) }
        overviewItems[kind] = row

        let tap = UITapGestureRecognizer(target: self, action: #selector(scrollToCard(_:)))
        row.addGestureRecognizer(tap)
        row.tag = kind.rawValue
        row.isUserInteractionEnabled = true
        return row
    }

    private func makeCard(_ kind: SkyKind) -> SkyCategoryCard {
        let card = SkyCategoryCard(kind: kind)
        card.onTap = { [weak self] kind in
            self?.openList(kind)
        }
        cards[kind] = card
        return card
    }

    private func pairRow(_ left: UIView, _ right: UIView) -> UIStackView {
        let row = UIStackView(arrangedSubviews: [left, right])
        row.axis = .horizontal
        row.spacing = 12.fit
        row.distribution = .fillEqually
        row.alignment = .fill
        return row
    }

    private func requestPermissionAndStartIfNeeded() {
        if PhotoLibraryPermission.isAuthorized {
            startCurrentYearIfNeeded()
            return
        }
        refresh()
        guard PhotoLibraryPermission.currentStatus == .notDetermined else { return }
        PhotoLibraryPermission.request { [weak self] granted in
            guard let self else { return }
            if granted {
                self.startCurrentYearIfNeeded()
                self.retryStartAfterLimitedSelection()
            } else {
                self.refresh()
            }
        }
    }

    /// 限制访问时，授权回调经常早于选图完成。选完后的变更会再启动一次；这里再补一枪，避免变更丢失。
    private func retryStartAfterLimitedSelection() {
        guard PhotoLibraryPermission.isLimited else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.isPageActive, PhotoLibraryPermission.isLimited else { return }
            self.startCurrentYearIfNeeded()
        }
    }

    /// 从设置返回并且刚刚打开权限时，补上这一年的扫描。
    @objc private func onAppActive() {
        guard isViewLoaded, view.window != nil else { return }
        if PhotoLibraryPermission.isAuthorized {
            startCurrentYearIfNeeded()
        } else {
            refresh()
        }
    }

    private func startCurrentYearIfNeeded() {
        let engine = SkyScanEngine.shared
        // 有缓存会直接展示，并顺手对一下相册里删掉的和新拍的
        engine.start(year: engine.year)
        refresh()
    }

    private static let drawCardTag = 1
    private static let collageCardTag = 2

    /// 未授权时先申请权限。画画进入单张选图，拼贴进入多张选图。
    @objc private func tapCreative(_ gesture: UITapGestureRecognizer) {
        let opensDraw = gesture.view?.tag == Self.drawCardTag
        let opensCollage = gesture.view?.tag == Self.collageCardTag
        guard PhotoLibraryPermission.isAuthorized else {
            requestOrOpenSettings { [weak self] in
                if opensDraw { self?.openDraw() }
                if opensCollage { self?.openCollage() }
            }
            return
        }
        if opensDraw { openDraw() }
        if opensCollage { openCollage() }
    }

    private func openDraw() {
        Statistics.trackSkyEditClick(.draw)
        navigationController?.pushViewController(DrawSelectController(), animated: true)
    }

    private func openCollage() {
        Statistics.trackSkyEditClick(.collage)
        navigationController?.pushViewController(CollageSelectController(), animated: true)
    }

    private func requestOrOpenSettings(onGranted: (() -> Void)? = nil) {
        if PhotoLibraryPermission.currentStatus == .notDetermined {
            PhotoLibraryPermission.request { [weak self] granted in
                guard granted else {
                    self?.refresh()
                    return
                }
                self?.startCurrentYearIfNeeded()
                self?.retryStartAfterLimitedSelection()
                onGranted?()
            }
            return
        }
        PhotoLibraryPermission.openSettings()
    }

    @objc private func onScanUpdate() {
        // 页面已经离开时，扫描队列不该再把整页卡片刷回主线程
        guard view.window != nil else { return }
        refresh()
    }

    private func refresh() {
        let engine = SkyScanEngine.shared
        let denied = !PhotoLibraryPermission.isAuthorized
        categoryColumn?.isHidden = denied
        accessPanel.isHidden = !denied
        let state = engine.homeState()
        let blocking = state.showsBlockingLoading && !denied && isPageActive
        if blocking {
            if !didTrackSkyLoading {
                didTrackSkyLoading = true
                Statistics.trackSkyLoadingShow()
            }
            presentScanHUD()
        } else {
            didTrackSkyLoading = false
            scanHUD.dismiss()
        }
        yearLabel.text = "in %d".aglocalFormat(with: state.year)
        for kind in SkyKind.allCases {
            let count = denied ? 0 : (state.counts[kind] ?? 0)
            overviewCounts[kind]?.text = "%d Pics".aglocalFormat(with: count)
            cards[kind]?.update(
                identifiers: denied ? [] : (state.previews[kind] ?? []),
                count: count,
                scanning: false,
                settled: !denied && state.isSettled
            )
        }
        updateScanPolling()
    }

    /// 扫描没结束就每 0.5 秒向引擎要一次首页结果。开始和结束的通知仍会马上刷新。
    private func updateScanPolling() {
        let shouldPoll = isPageActive && SkyScanEngine.shared.isScanning
        if shouldPoll {
            guard scanPollTimer == nil else { return }
            let timer = Timer(timeInterval: scanPollInterval, repeats: true) { [weak self] _ in
                guard let self else { return }
                // 手指拖动或惯性滑动时扫描本来就让路，结果不会变，刷新只会和滑动抢主线程。
                // 停下来时引擎会立刻广播一次，首页在那时补刷。
                if self.scrollView.isDragging || self.scrollView.isDecelerating { return }
                self.refresh()
            }
            RunLoop.main.add(timer, forMode: .common)
            scanPollTimer = timer
            return
        }
        stopScanPolling()
    }

    private func stopScanPolling() {
        scanPollTimer?.invalidate()
        scanPollTimer = nil
    }

    /// 设计稿 977:4756。弹窗加在标签栏控制器上，遮罩才能盖住底部标签。
    private func presentScanHUD() {
        guard let host = tabBarController?.view ?? view else { return }
        if scanHUD.superview !== host {
            scanHUD.removeFromSuperview()
            host.addSubview(scanHUD)
            scanHUD.snp.remakeConstraints { make in
                make.edges.equalToSuperview()
            }
        }
        host.bringSubviewToFront(scanHUD)
        scanHUD.play()
    }

    @objc private func openSettings() {
        navigationController?.pushViewController(SettingsController(), animated: true)
    }

    @objc private func showYearPicker() {
        SkyYearPickerController.present(from: self)
    }

    @objc private func scrollToCard(_ gesture: UITapGestureRecognizer) {
        guard PhotoLibraryPermission.isAuthorized,
              let kind = SkyKind(rawValue: gesture.view?.tag ?? -1),
              let card = cards[kind] else { return }
        let rect = card.convert(card.bounds, to: scrollView)
        scrollView.scrollRectToVisible(rect.insetBy(dx: 0, dy: -12.fit), animated: true)
    }

    private func openList(_ kind: SkyKind) {
        guard PhotoLibraryPermission.isAuthorized else {
            requestOrOpenSettings()
            return
        }
        guard !SkyScanEngine.shared.showsBlockingLoading else { return }
        let list = SkyListController(kind: kind)
        navigationController?.pushViewController(list, animated: true)
    }
}

extension SkyHomeController: UIScrollViewDelegate {

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        SkyScanEngine.shared.setScrolling(true)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            SkyScanEngine.shared.setScrolling(false)
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        SkyScanEngine.shared.setScrolling(false)
    }
}

/// 带阴影的卡片容器。尺寸一变就按圆角矩形重设阴影路径。
/// 没有路径时，系统每帧都要按子视图内容离屏算阴影，首页滑动会掉帧。
private final class SkyShadowCardView: UIView {

    private let shadowCornerRadius: CGFloat

    init(shadowCornerRadius: CGFloat) {
        self.shadowCornerRadius = shadowCornerRadius
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: shadowCornerRadius).cgPath
    }
}

/// 天空页整年扫描弹窗。卡片按 Figma 977:4757，中间播 skyScanLoading，不使用静态云朵图。
private final class SkyScanLoadingView: UIView {

    private var animationView: LottieAnimationView?

    private let card: UIView = {
        let view = UIView()
        view.backgroundColor = .white
        view.layer.cornerRadius = 18.fit
        view.layer.borderWidth = 1
        view.layer.borderColor = UIColor.white.cgColor
        view.layer.shadowColor = UIColor(hex: 0x5B8ED5).cgColor
        view.layer.shadowOpacity = 0.15
        view.layer.shadowRadius = 15.fit
        view.layer.shadowOffset = CGSize(width: 0, height: 6.fit)
        return view
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.Color.textPrimary.withAlphaComponent(0.28)
        isUserInteractionEnabled = true

        let title = UILabel()
        title.text = "Airy Gallery".aglocal
        title.font = Theme.Font.bold(15)
        title.textColor = Theme.Color.textPrimary
        title.textAlignment = .center

        let message = UILabel()
        message.text = "Scanning your photos…".aglocal
        message.font = Theme.Font.bold(10)
        message.textColor = UIColor.black.withAlphaComponent(0.6)
        message.textAlignment = .center
        message.numberOfLines = 2

        addSubview(card)
        card.addSubview(title)
        card.addSubview(message)
        card.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(180.fit)
        }
        title.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(100.fit)
            make.centerX.equalToSuperview()
            make.width.equalTo(150.fit)
        }
        message.snp.makeConstraints { make in
            make.top.equalTo(title.snp.bottom)
            make.centerX.equalToSuperview()
            make.width.equalTo(150.fit)
        }
        installAnimation()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// 已经在播就不要重开，避免每次刷新都把动画拉回第一帧。
    func play() {
        guard let animationView, !animationView.isAnimationPlaying else { return }
        animationView.play()
    }

    func dismiss() {
        animationView?.stop()
        removeFromSuperview()
    }

    private func installAnimation() {
        guard let path = Lotties.skyScanLoading.path else {
            print("[SkyScan] skyScanLoading Lottie 资源缺失，扫描弹窗只显示文案")
            return
        }
        let lottie = LottieAnimationView(filePath: path)
        lottie.contentMode = .scaleAspectFit
        lottie.backgroundColor = .clear
        lottie.loopMode = .loop
        lottie.backgroundBehavior = .pauseAndRestore
        card.addSubview(lottie)
        lottie.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(25.fit)
            make.centerX.equalToSuperview()
            make.width.equalTo(110.fit)
            make.height.equalTo(70.fit)
        }
        animationView = lottie
    }
}
