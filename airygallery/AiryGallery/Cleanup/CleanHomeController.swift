//
//  CleanHomeController.swift
//  AiryGallery
//
//  清理一级页（Figma 清理页 / 清理页-未识别）。
//  扫描、权限、前后台重扫和分类跳转与 liteGallery 一致，版式按新设计稿。
//

import UIKit
import Photos
import SnapKit
import SwifterKnife

final class CleanHomeController: UIViewController {

    private let scrollView = UIScrollView()
    private let contentView = UIView()

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let mineView = UIImageView(image: UIImage(named: "ic_settings"))
    /// 设置按钮左侧的订阅入口。已订阅时这一行会把它收起。
    private let subscribeButton = SubscribeEntryButton()
    private let storageCard = CleanStorageCard()
    /// 相册被拒绝时，分类卡片换成这张授权空态
    private let accessPanel = CleanPhotoAccessView()
    /// 重复 / 相似 / 截图 / 模糊 / 视频，拒绝授权时整组藏掉
    private let scanStack = UIStackView()
    private var categoryCards: [CleanEntryCard] = []
    /// 授权空态和分类卡片叠在同一列，藏起其中一个时不占高度
    private let bodyStack = UIStackView()
    private var bodyTopConstraint: Constraint?

    private var pollTimer: Timer?
    /// 当前前台会话里是否已经启动过分析
    private var hasStartedAnalysis = false
    /// 进入后台的时间，用来区分冷启动和从后台回来
    private var enteredBackgroundAt: Date?
    /// 本轮耗时起点（scan_time / scan_time_total）
    private var analysisStartedAt: Date?
    private var didTrackScanTimeTotal = false
    private var trackedScanTimeCategories = Set<Int>()

    override func viewDidLoad() {
        super.viewDidLoad()
        setupBackground()
        setupUI()
        setupObservers()
        refreshFromSnapshot()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
        subscribeButton.refresh()
        updateAccessState()
        // 切页动画期间只刷已有快照，不在这里开扫、不创建 Lottie
        refreshFromSnapshot()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Statistics.trackHomeShow(.clean)
        CleanTrack.trackAIScanHomeView()
        // 等这次转场提交完再开扫。开扫会拉起五张卡的 Lottie，挤在点击当帧就会顿一下。
        DispatchQueue.main.async { [weak self] in
            self?.requestPermissionAndStartIfNeeded()
        }
    }

    deinit {
        pollTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - UI

    private func setupBackground() {
        view.backgroundColor = Theme.Color.background
        let background = UIImageView(image: UIImage(named: "bg_clean"))
        background.contentMode = .scaleAspectFill
        background.clipsToBounds = true
        view.addSubview(background)
        background.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }

    private func setupUI() {
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.backgroundColor = .clear
        scrollView.contentInsetAdjustmentBehavior = .automatic
        view.addSubview(scrollView)
        scrollView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }

        scrollView.addSubview(contentView)
    
        contentView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
            make.width.equalToSuperview()
        }

        titleLabel.text = "AI Cleanup".aglocal
        titleLabel.font = Theme.Font.bold(28)
        titleLabel.textColor = Theme.Color.textPrimary
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7

        subtitleLabel.text = "Your photos are analyzed locally and are never uploaded to any server.".aglocal
        subtitleLabel.font = Theme.Font.medium(12)
        subtitleLabel.textColor = Theme.Color.textSecondary
        subtitleLabel.numberOfLines = 0

        // ic_settings 本身就是 36pt 的整颗按钮，和天空、年鉴同一张图。
        // 不要再套圆角和白边，否则会比另外两页大一圈。
        mineView.contentMode = .scaleAspectFit
        mineView.isUserInteractionEnabled = true
        mineView.addGestureRecognizer(
            UITapGestureRecognizer(target: self, action: #selector(openSettings)))
        let headerActions = subscribeButton.placed(before: mineView)

        accessPanel.onGrant = { PhotoLibraryPermission.openSettings() }
        accessPanel.isHidden = true

        bodyStack.axis = .vertical
        bodyStack.addArrangedSubview(accessPanel)
        contentView.addSubviews(titleLabel, headerActions, subtitleLabel, storageCard, bodyStack)

        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(28.fit)
            // 和天空页一样：滚动区域让出安全区后再加 8pt。
            make.top.equalToSuperview().offset(8.fit)
            make.trailing.lessThanOrEqualTo(headerActions.snp.leading).offset(-12.fit)
        }
        headerActions.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-28.fit)
            make.centerY.equalTo(titleLabel)
        }
        mineView.snp.makeConstraints { make in
            make.size.equalTo(SubscribeEntryButton.side.fit)
        }
        subtitleLabel.snp.makeConstraints { make in
            make.leading.equalTo(titleLabel)
            // 右缘停在订阅按钮左侧，不伸到按钮下面
            make.trailing.equalTo(headerActions.snp.leading)
            make.top.equalTo(titleLabel.snp.bottom).offset(6.fit)
        }
        storageCard.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.top.equalTo(subtitleLabel.snp.bottom).offset(16.fit)
        }

        let duplicate = makeCard(category: .duplicate, style: .wide)
        let similarRow = makeHalfRow(left: .similar, right: .screenshot)
        let blurryRow = makeHalfRow(left: .blurry, right: .largeVideo)
        scanStack.axis = .vertical
        scanStack.spacing = 20.fit
        scanStack.addArrangedSubview(duplicate)
        scanStack.addArrangedSubview(similarRow)
        scanStack.addArrangedSubview(blurryRow)
        bodyStack.addArrangedSubview(scanStack)

        bodyStack.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            bodyTopConstraint = make.top.equalTo(storageCard.snp.bottom).offset(20.fit).constraint
            make.bottom.equalToSuperview().offset(-20.fit)
        }
    }

    @objc private func openSettings() {
        navigationController?.pushViewController(SettingsController(), animated: true)
    }

    private func makeCard(category: CleanKind, style: CleanEntryCard.Style) -> CleanEntryCard {
        let card = CleanEntryCard(category: category, style: style)
        card.onTap = { [weak self] in self?.handleCategoryTap($0) }
        categoryCards.append(card)
        return card
    }

    private func makeHalfRow(left: CleanKind, right: CleanKind) -> UIStackView {
        let row = UIStackView(arrangedSubviews: [
            makeCard(category: left, style: .compact),
            makeCard(category: right, style: .compact)
        ])
        row.axis = .horizontal
        row.spacing = 12.fit
        row.distribution = .fillEqually
        row.alignment = .fill
        return row
    }

    private func setupObservers() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(onCleanupUpdate),
            name: .cleanScanDidUpdate, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(onCategoryAnalysisFinished(_:)),
            name: .cleanKindDidFinish, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(onAppActive),
            name: .appDidBecomeActive, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(onEnterBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    // MARK: - 权限 + 分析

    /// 进入页面先看相册权限。本前台会话第一次落到本页才启动分析。
    private func requestPermissionAndStartIfNeeded() {
        if PhotoLibraryPermission.isAuthorized {
            startAnalysisIfNeeded()
            return
        }
        if PhotoLibraryPermission.currentStatus == .notDetermined {
            PhotoLibraryPermission.request { [weak self] granted in
                guard let self else { return }
                self.updateAccessState()
                self.refreshFromSnapshot()
                if granted {
                    self.startAnalysisIfNeeded()
                }
            }
            return
        }
        // 拒绝或受限：展示授权空态，不扫描
        updateAccessState()
    }

    /// - Parameter fromForegroundResume: 从后台回来时保留旧结果，避免界面先闪成空的
    private func startAnalysisIfNeeded(fromForegroundResume: Bool = false) {
        guard PhotoLibraryPermission.isAuthorized, !hasStartedAnalysis else { return }
        hasStartedAnalysis = true
        analysisStartedAt = Date()
        didTrackScanTimeTotal = false
        trackedScanTimeCategories.removeAll()
        CleanScanEngine.shared.start(resetResults: !fromForegroundResume)
        startPolling()
    }

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.refreshFromSnapshot()
            if !CleanScanEngine.shared.isAnalyzing {
                self.trackScanTimeTotalIfNeeded()
                self.pollTimer?.invalidate()
                self.pollTimer = nil
            }
        }
    }

    private func trackScanTimeTotalIfNeeded() {
        guard !didTrackScanTimeTotal, let started = analysisStartedAt else { return }
        didTrackScanTimeTotal = true
        let seconds = max(0, Int(Date().timeIntervalSince(started).rounded()))
        CleanTrack.trackAIScanTimeTotal(seconds: seconds)
    }

    @objc private func onCategoryAnalysisFinished(_ note: Notification) {
        guard let started = analysisStartedAt,
              let raw = note.userInfo?["category"] as? Int,
              let category = CleanKind(rawValue: raw),
              !trackedScanTimeCategories.contains(raw) else { return }
        trackedScanTimeCategories.insert(raw)
        let seconds = max(0, Int(Date().timeIntervalSince(started).rounded()))
        CleanTrack.trackAIScanTime(
            seconds: seconds,
            entrance: CleanTrack.CleanEntrance(category: category)
        )
    }

    // MARK: - 刷新

    @objc private func onCleanupUpdate() { refreshFromSnapshot() }

    @objc private func onEnterBackground() {
        enteredBackgroundAt = Date()
    }

    /// 回前台后立刻刷快照。上一轮还在跑就继续轮询，否则重新分析（相册可能在外面被改过）。
    @objc private func onAppActive() {
        updateAccessState()
        refreshFromSnapshot()
        guard enteredBackgroundAt != nil else { return }
        enteredBackgroundAt = nil
        guard PhotoLibraryPermission.isAuthorized, isViewLoaded else { return }
        if CleanScanEngine.shared.isAnalyzing {
            startPolling()
            return
        }
        hasStartedAnalysis = false
        startAnalysisIfNeeded(fromForegroundResume: true)
    }

    private func refreshFromSnapshot() {
        if isPhotoAccessDenied {
            storageCard.showLockedPlaceholder()
            return
        }
        let snapshot = CleanScanEngine.shared.snapshot
        storageCard.update(with: snapshot, analyzing: CleanScanEngine.shared.isAnalyzing)
        categoryCards.forEach { card in
            // 分析一开始，还没出结果的卡片都播动画；某一类自己拿到数据后只改那一张
            let scanning = CleanScanEngine.shared.isKindStillScanning(card.category)
            let settled = CleanScanEngine.shared.isKindSettled(card.category)
            card.update(with: snapshot, isAnalyzing: scanning, isSettled: settled)
        }
    }

    /// 拒绝或受限时换成授权空态；授权后回到分类卡片。
    private var isPhotoAccessDenied: Bool {
        let status = PhotoLibraryPermission.currentStatus
        return status == .denied || status == .restricted
    }

    private func updateAccessState() {
        let denied = isPhotoAccessDenied
        accessPanel.isHidden = !denied
        scanStack.isHidden = denied
        // 设计稿里插画离存储卡比分类卡片略远一点
        bodyTopConstraint?.update(offset: denied ? 30.fit : 20.fit)
    }

    // MARK: - 跳转

    private func handleCategoryTap(_ category: CleanKind) {
        guard PhotoLibraryPermission.isAuthorized else {
            presentPermissionAlert()
            return
        }
        let snapshot = CleanScanEngine.shared.snapshot
        guard category.count(in: snapshot) > 0 else { return }
        CleanTrack.trackAIScanHomeClick(entrance: CleanTrack.CleanEntrance(category: category))
        let detail = CleanListController(category: category)
        navigationController?.pushViewController(detail, animated: true)
    }

    private func presentPermissionAlert() {
        let alert = UIAlertController(
            title: "Photo Access Required".aglocal,
            message: "Please allow access to your photos in Settings to continue scanning and organizing.".aglocal,
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel".aglocal, style: .cancel))
        alert.addAction(UIAlertAction(title: "Settings".aglocal, style: .default) { _ in
            PhotoLibraryPermission.openSettings()
        })
        present(alert, animated: true)
    }
}
