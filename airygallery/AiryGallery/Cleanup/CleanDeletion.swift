//
//  CleanDeletion.swift
//  AiryGallery
//
//  通用删除流程：
//  确认弹窗 → 系统删除确认 →（用户点删除后）等待页 → 完成页；
//  系统取消 / 失败则不展示等待页，仅 Toast。
//  等待页中间是 deleteLoading，完成页是 ic_success 加 Done。
//

import UIKit
import Photos
import SnapKit
import SwifterKnife
import Lottie

enum CleanDeletion {

    /// 启动删除流程。
    /// - Parameters:
    ///   - host: 发起页面
    ///   - identifiers: 待删除资源 localIdentifier
    ///   - estimatedBytes: 预计释放空间（用于完成页展示）
    ///   - unitName: 标题单位（如 "photos" / "videos"），对齐 Figma「Remove N Videos?」
    ///   - cleanupEntrance: 清理分类入口；传入时上报 clean_* 埋点
    ///   - reportsSkyDetailCleanup: 天空照片详情的删除。确认、等待和完成走 sky_clean_*，不再报 clean_*
    ///   - subscribeScene: 删除前要先过的订阅场景。不传则直接确认删除。
    ///   - completion: 成功删除后回调（已删数量, 释放字节）
    static func start(from host: UIViewController,
                      identifiers: [String],
                      estimatedBytes: Int64,
                      unitName: String = "photos".aglocal,
                      isVideo: Bool = false,
                      cleanupEntrance: CleanTrack.CleanEntrance? = nil,
                      reportsSkyDetailCleanup: Bool = false,
                      backgroundName: String = "bg_clean",
                      subscribeScene: SubscribeScene? = nil,
                      completion: @escaping (Int, Int64) -> Void) {
        guard !identifiers.isEmpty else { return }

        let confirm = {
            presentConfirmPopup(from: host,
                                identifiers: identifiers,
                                estimatedBytes: estimatedBytes,
                                unitName: unitName,
                                isVideo: isVideo,
                                cleanupEntrance: cleanupEntrance,
                                reportsSkyDetailCleanup: reportsSkyDetailCleanup,
                                backgroundName: backgroundName,
                                completion: completion)
        }
        // 订阅页打不开时直接进确认删除，避免开关关闭后删不掉照片。
        if let subscribeScene {
            SubManager.gate(subscribeScene, proceed: confirm)
        } else {
            confirm()
        }
    }

    /// 展示确认弹窗并在确认后走系统删除
    private static func presentConfirmPopup(from host: UIViewController,
                                            identifiers: [String],
                                            estimatedBytes: Int64,
                                            unitName: String,
                                            isVideo: Bool,
                                            cleanupEntrance: CleanTrack.CleanEntrance?,
                                            reportsSkyDetailCleanup: Bool,
                                            backgroundName: String,
                                            completion: @escaping (Int, Int64) -> Void) {
        let popup = CleanConfirmController(
            count: identifiers.count,
            unitName: unitName,
            isVideo: isVideo,
            cleanupEntrance: cleanupEntrance,
            reportsSkyDetailCleanup: reportsSkyDetailCleanup
        )
        popup.onConfirm = {
            // 先吊起系统删除；用户在系统框确认后才展示等待页
            performSystemDeleteThenWaiting(from: host,
                                           identifiers: identifiers,
                                           estimatedBytes: estimatedBytes,
                                           isVideo: isVideo,
                                           cleanupEntrance: cleanupEntrance,
                                           reportsSkyDetailCleanup: reportsSkyDetailCleanup,
                                           backgroundName: backgroundName,
                                           completion: completion)
        }
        host.present(popup, animated: false)
    }

    // MARK: - 系统删除 →（确认后）等待页 → 完成 / 失败 Toast

    private static func performSystemDeleteThenWaiting(from host: UIViewController,
                                                       identifiers: [String],
                                                       estimatedBytes: Int64,
                                                       isVideo: Bool,
                                                       cleanupEntrance: CleanTrack.CleanEntrance?,
                                                       reportsSkyDetailCleanup: Bool,
                                                       backgroundName: String,
                                                       completion: @escaping (Int, Int64) -> Void) {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
        guard assets.count > 0 else {
            host.showToast("Nothing to delete. Please try again.".aglocal)
            return
        }

        let deletedCount = assets.count
        let deletedIds = Set(identifiers)

        // 调系统删除前先展示系统 Loading。体积统计放后台，避免整批 PHAssetResource 卡住主线程。
        let loading = presentSystemLoading(over: host)

        DispatchQueue.global(qos: .userInitiated).async {
            // 必须在系统删除之前读完：删完后 PhotoKit 已无资源，存储卡只能靠这里回填。
            let mediaStats = collectMediaStats(from: assets)
            DispatchQueue.main.async {
                self.performPhotoLibraryDelete(
                    from: host,
                    assets: assets,
                    loading: loading,
                    deletedCount: deletedCount,
                    deletedIds: deletedIds,
                    mediaStats: mediaStats,
                    estimatedBytes: estimatedBytes,
                    isVideo: isVideo,
                    cleanupEntrance: cleanupEntrance,
                    reportsSkyDetailCleanup: reportsSkyDetailCleanup,
                    backgroundName: backgroundName,
                    completion: completion
                )
            }
        }
    }

    /// 统计完成后调系统删除。完成回调在用户点「删除」且操作结束后触发。
    private static func performPhotoLibraryDelete(
        from host: UIViewController,
        assets: PHFetchResult<PHAsset>,
        loading: UIView,
        deletedCount: Int,
        deletedIds: Set<String>,
        mediaStats: (photos: Int, videos: Int, screenshots: Int, photoBytes: Int64, videoBytes: Int64, screenshotBytes: Int64),
        estimatedBytes: Int64,
        isVideo: Bool,
        cleanupEntrance: CleanTrack.CleanEntrance?,
        reportsSkyDetailCleanup: Bool,
        backgroundName: String,
        completion: @escaping (Int, Int64) -> Void
    ) {
        PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets)
        } completionHandler: { success, _ in
            DispatchQueue.main.async {
                // 无论成功 / 取消 / 失败，都先关掉系统 Loading
                dismissSystemLoading(loading)

                if success {
                    // 系统删除成功：立刻清洗各首页模块缓存，避免等待动画期间仍展示已删资源
                    purgeHomeModuleCaches(identifiers: deletedIds, mediaStats: mediaStats)
                    // 再展示等待页，动画结束后进完成页
                    presentWaitingAndCompletion(from: host,
                                                deletedCount: deletedCount,
                                                estimatedBytes: estimatedBytes,
                                                isVideo: isVideo,
                                                cleanupEntrance: cleanupEntrance,
                                                reportsSkyDetailCleanup: reportsSkyDetailCleanup,
                                                backgroundName: backgroundName,
                                                completion: completion)
                } else {
                    // 系统取消 / 删除失败：不展示等待页，仅 Toast
                    host.showToast("Deletion cancelled. You can try again anytime.".aglocal)
                }
            }
        }
    }

    // MARK: - 系统 Loading（UIActivityIndicatorView）

    /// 在 host 所在 window 上盖一层半透明遮罩 + 系统转圈
    private static func presentSystemLoading(over host: UIViewController) -> UIView {
        let container = UIView()
        container.backgroundColor = UIColor.black.withAlphaComponent(0.25)
        container.isUserInteractionEnabled = true
        container.accessibilityViewIsModal = true

        let indicator = UIActivityIndicatorView(style: .large)
        indicator.color = .white
        indicator.hidesWhenStopped = true
        indicator.startAnimating()
        container.addSubview(indicator)

        // 优先挂 key window，保证盖住自定义确认弹窗消失后的过渡空隙
        let hostView: UIView = OverlayKeyWindowPresenter.preferredHostWindow ?? host.view
        hostView.addSubview(container)
        container.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        indicator.snp.makeConstraints { make in
            make.center.equalToSuperview()
        }
        return container
    }

    private static func dismissSystemLoading(_ loading: UIView) {
        loading.removeFromSuperview()
    }

    /// 统计待删资源的媒体类型和占用字节。存储卡要扣掉的是体积，不是张数。
    /// 必须在系统删除之前调用，否则资源已经不在相册里，读不到大小。
    private static func collectMediaStats(from assets: PHFetchResult<PHAsset>)
    -> (photos: Int, videos: Int, screenshots: Int, photoBytes: Int64, videoBytes: Int64, screenshotBytes: Int64) {
        var photos = 0, videos = 0, screenshots = 0
        var photoBytes: Int64 = 0, videoBytes: Int64 = 0, screenshotBytes: Int64 = 0
        assets.enumerateObjects { asset, _, _ in
            // 只统计这一批待删资源。缓存里有的直接用，没有的才解析文件大小。
            let size = CleanByteCache.shared.byteSize(for: asset)
            switch asset.mediaType {
            case .video:
                videos += 1
                videoBytes += max(size, 0)
            case .image:
                if asset.mediaSubtypes.contains(.photoScreenshot) {
                    screenshots += 1
                    screenshotBytes += max(size, 0)
                } else {
                    photos += 1
                    photoBytes += max(size, 0)
                }
            default:
                break
            }
        }
        return (photos, videos, screenshots, photoBytes, videoBytes, screenshotBytes)
    }

    /// 删除成功后剔除清理分析快照里的对应资源，并扣掉首页存储卡上的占用。
    private static func purgeHomeModuleCaches(
        identifiers: Set<String>,
        mediaStats: (photos: Int, videos: Int, screenshots: Int, photoBytes: Int64, videoBytes: Int64, screenshotBytes: Int64)
    ) {
        guard !identifiers.isEmpty else { return }
        CleanScanEngine.shared.applyDeletion(
            identifiers: identifiers,
            removedPhotos: mediaStats.photos,
            removedVideos: mediaStats.videos,
            removedScreenshots: mediaStats.screenshots,
            removedPhotoBytes: mediaStats.photoBytes,
            removedVideoBytes: mediaStats.videoBytes,
            removedScreenshotBytes: mediaStats.screenshotBytes
        )
        SkyScanEngine.shared.removeDeleted(identifiers: identifiers)
    }

    /// 系统删除成功后展示等待动画，再切入完成页
    private static func presentWaitingAndCompletion(from host: UIViewController,
                                                    deletedCount: Int,
                                                    estimatedBytes: Int64,
                                                    isVideo: Bool,
                                                    cleanupEntrance: CleanTrack.CleanEntrance?,
                                                    reportsSkyDetailCleanup: Bool,
                                                    backgroundName: String,
                                                    completion: @escaping (Int, Int64) -> Void) {
        let overlay = CleanResultController(
            deletedCount: deletedCount,
            freedBytes: estimatedBytes,
            isVideo: isVideo,
            cleanupEntrance: cleanupEntrance,
            reportsSkyDetailCleanup: reportsSkyDetailCleanup,
            backgroundName: backgroundName
        )
        overlay.modalPresentationStyle = .overFullScreen
        overlay.modalTransitionStyle = .crossDissolve
        // 弱引用：overlay 持有这个闭包，强引用会让完成页关掉后一直留在内存里。
        overlay.onFinished = { [weak overlay] in
            guard let overlay else {
                completion(deletedCount, estimatedBytes)
                return
            }
            overlay.dismiss(animated: true) {
                completion(deletedCount, estimatedBytes)
            }
        }

        host.present(overlay, animated: false) {
            // 删除已成功：播等待动画，完成后自动切到 Congratulations
            overlay.startWaitingAnimation()
            overlay.markDeleteSucceeded()
        }
    }
}

// MARK: - 删除等待页 / 完成页（同一全屏容器切换）

/// 全屏等待页和完成页。等待时播放 deleteLoading，完成后换成成功图标和 Done。
private final class CleanResultController: UIViewController {

    var onFinished: (() -> Void)?

    private let deletedCount: Int
    private let freedBytes: Int64
    private let isVideo: Bool
    /// 清理分类入口（有值且不是天空详情时上报 loading / finish）
    private let cleanupEntrance: CleanTrack.CleanEntrance?
    /// 天空照片详情的删除走 sky_clean_loading / sky_clean_finish。
    private let reportsSkyDetailCleanup: Bool
    /// 年鉴删除用 bg_yearbook，清理和天空仍用 bg_clean。
    private let backgroundName: String

    private let mediaHost = UIView()
    /// 等待态中间的 deleteLoading。资源缺失时为空，进度条仍会走完。
    private var animationView: LottieAnimationView?
    private let successIcon = UIImageView(image: UIImage(named: "ic_success"))
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let progressTrack = UIView()
    private let progressFill = UIView()
    private let progressGradient = CAGradientLayer()
    private let percentLabel = UILabel()
    private let confirmButton = UIButton(type: .custom)
    private var progressFillWidth: Constraint?

    /// 进度条走完才进入完成页。删除在进入这一页之前已经成功。
    private var didEnterCompletion = false
    private var progressFinished = false
    private var deleteSucceeded = false
    /// 已经点过 Done，后面的点击都忽略。
    private var didFinish = false
    private var progressLink: CADisplayLink?
    private var progressStartedAt: CFTimeInterval = 0
    private let progressDuration: CFTimeInterval = 3.3
    /// 序列帧共 70 帧。第 0 帧和 58...69 帧全透明，播进去会空一下再重开。
    private let loadingStartFrame: AnimationFrameTime = 1
    /// 最后一张有内容的是第 57 帧，播放区间取到它的出点。
    private let loadingEndFrame: AnimationFrameTime = 58

    init(deletedCount: Int,
         freedBytes: Int64,
         isVideo: Bool,
         cleanupEntrance: CleanTrack.CleanEntrance? = nil,
         reportsSkyDetailCleanup: Bool = false,
         backgroundName: String = "bg_clean") {
        self.deletedCount = deletedCount
        self.freedBytes = freedBytes
        self.isVideo = isVideo
        self.cleanupEntrance = cleanupEntrance
        self.reportsSkyDetailCleanup = reportsSkyDetailCleanup
        self.backgroundName = backgroundName
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        progressLink?.invalidate()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard isBeingDismissed else { return }
        progressLink?.invalidate()
        progressLink = nil
        animationView?.stop()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupChrome()
        setupWaitingContent()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // 渐变按整条轨道铺开，填充变宽时只露出左侧，颜色不会被压扁。
        progressGradient.frame = CGRect(x: 0, y: 0, width: progressTrack.bounds.width, height: progressTrack.bounds.height)
        let radius = progressTrack.bounds.height / 2
        progressTrack.layer.cornerRadius = radius
        progressFill.layer.cornerRadius = radius
        progressGradient.cornerRadius = radius
    }

    // MARK: - 布局

    private func setupChrome() {
        view.backgroundColor = Theme.Color.background
        let background = UIImageView(image: UIImage(named: backgroundName))
        if background.image == nil {
            print("[CleanResult] \(backgroundName) 资源缺失，页面只剩底色")
        }
        background.contentMode = .scaleAspectFill
        background.clipsToBounds = true
        view.addSubview(background)
        background.snp.makeConstraints { $0.edges.equalToSuperview() }
    }

    private func setupWaitingContent() {
        mediaHost.isUserInteractionEnabled = false
        view.addSubview(mediaHost)
        if let path = Lotties.deleteLoading.path {
            // 这是 70 张序列帧。Core Animation 在循环收尾和 pause() 时会拆掉每层的隐藏动画，
            // 所有图片会叠在一起。主线程引擎按当前帧逐张显示，不会叠帧。
            let lottie = LottieAnimationView(
                filePath: path,
                configuration: LottieConfiguration(renderingEngine: .mainThread)
            )
            lottie.contentMode = .scaleAspectFit
            lottie.backgroundColor = .clear
            lottie.loopMode = .loop
            lottie.backgroundBehavior = .pauseAndRestore
            mediaHost.addSubview(lottie)
            lottie.snp.makeConstraints { $0.edges.equalToSuperview() }
            animationView = lottie
        } else {
            print("[CleanDeletion] deleteLoading Lottie 资源缺失，等待页只显示进度")
        }

        successIcon.contentMode = .scaleAspectFit
        successIcon.isHidden = true
        view.addSubview(successIcon)
        successIcon.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalTo(view.safeAreaLayoutGuide).offset(195.fit)
            make.size.equalTo(72.fit)
        }

        titleLabel.attributedText = styledText(
            "Deleting…Please wait…".aglocal,
            font: Theme.Font.bold(24),
            color: Theme.Color.textPrimary,
            lineHeight: 32
        )
        titleLabel.numberOfLines = 0

        detailLabel.attributedText = styledText(
            movingMessage(),
            font: Theme.Font.medium(14),
            color: Theme.Color.textSecondary,
            lineHeight: 20
        )
        detailLabel.numberOfLines = 0

        progressTrack.backgroundColor = .white
        progressTrack.clipsToBounds = true
        progressFill.backgroundColor = .clear
        progressFill.clipsToBounds = true
        progressGradient.colors = [
            UIColor(hex: 0x61A5FD).cgColor,
            UIColor(hex: 0x5893FF).cgColor
        ]
        progressGradient.startPoint = CGPoint(x: 0, y: 0.5)
        progressGradient.endPoint = CGPoint(x: 1, y: 0.5)
        progressFill.layer.addSublayer(progressGradient)

        percentLabel.text = "0%"
        percentLabel.font = Theme.Font.bold(28)
        percentLabel.textColor = Theme.Color.accent
        percentLabel.textAlignment = .center

        confirmButton.setTitle("Done".aglocal, for: .normal)
        confirmButton.setTitleColor(.white, for: .normal)
        confirmButton.titleLabel?.font = Theme.Font.bold(16)
        if let image = UIImage(named: "btn_l")?.resizableImage(
            withCapInsets: UIEdgeInsets(top: 28, left: 40, bottom: 28, right: 40),
            resizingMode: .stretch) {
            confirmButton.setBackgroundImage(image, for: .normal)
        } else {
            confirmButton.backgroundColor = Theme.Color.accent
            confirmButton.layer.cornerRadius = 29.fit
            print("[CleanDeletion] btn_l 资源缺失，完成按钮改用纯色")
        }
        confirmButton.isHidden = true
        confirmButton.addTarget(self, action: #selector(tapConfirm), for: .touchUpInside)

        view.addSubviews(titleLabel, detailLabel, progressTrack, percentLabel, confirmButton)
        progressTrack.addSubview(progressFill)

        // 设计稿插画距屏幕顶 131，状态栏约 48，所以从安全区再往下 83。
        mediaHost.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalTo(view.safeAreaLayoutGuide).offset(83.fit)
            make.width.equalTo(390.fit)
            make.height.equalTo(317.fit)
        }
        titleLabel.snp.makeConstraints { make in
            make.top.equalTo(mediaHost.snp.bottom).offset(27.fit)
            make.centerX.equalToSuperview()
            make.width.equalTo(342.fit)
        }
        detailLabel.snp.makeConstraints { make in
            make.top.equalTo(titleLabel.snp.bottom).offset(8.fit)
            make.centerX.width.equalTo(titleLabel)
        }
        progressTrack.snp.makeConstraints { make in
            make.top.equalTo(detailLabel.snp.bottom).offset(24.fit)
            make.centerX.equalToSuperview()
            make.width.equalTo(286.fit)
            make.height.equalTo(10.fit)
        }
        progressFill.snp.makeConstraints { make in
            make.leading.top.bottom.equalToSuperview()
            progressFillWidth = make.width.equalTo(0).constraint
        }
        percentLabel.snp.makeConstraints { make in
            make.top.equalTo(progressTrack.snp.bottom).offset(14.fit)
            make.centerX.width.equalTo(progressTrack)
        }
        confirmButton.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(32.fit)
            make.trailing.equalToSuperview().offset(-32.fit)
            make.height.equalTo(58.fit)
            make.bottom.equalTo(view.safeAreaLayoutGuide).offset(-16.fit)
        }
    }

    // MARK: - 等待动画 / 删除结果

    /// 进入等待态：进度条和百分比一起走到 100%。
    func startWaitingAnimation() {
        if reportsSkyDetailCleanup {
            Statistics.trackSkyCleanLoading()
        } else if let cleanupEntrance {
            CleanTrack.trackAIScanLoading(entrance: cleanupEntrance)
        }
        view.layoutIfNeeded()
        // 不要从第 0 帧起播。那一帧是空的，循环回到开头时会闪一下。
        animationView?.currentFrame = loadingStartFrame
        animationView?.play(
            fromFrame: loadingStartFrame,
            toFrame: loadingEndFrame,
            loopMode: .loop
        ) { finished in
            if !finished {
                print("[CleanDeletion] deleteLoading 被打断，进度条继续走完")
            }
        }
        progressStartedAt = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(tickProgress))
        link.add(to: .main, forMode: .common)
        progressLink = link
    }

    @objc private func tickProgress() {
        let elapsed = CACurrentMediaTime() - progressStartedAt
        let progress = min(1, elapsed / progressDuration)
        let width = progressTrack.bounds.width * CGFloat(progress)
        progressFillWidth?.update(offset: width)
        percentLabel.text = "\(Int((progress * 100).rounded()))%"
        view.layoutIfNeeded()
        guard progress >= 1 else { return }
        progressLink?.invalidate()
        progressLink = nil
        progressFinished = true
        tryEnterCompletion()
    }

    /// 系统删除成功：进度走完后进入完成页。
    func markDeleteSucceeded() {
        deleteSucceeded = true
        tryEnterCompletion()
    }

    private func tryEnterCompletion() {
        guard deleteSucceeded, progressFinished, !didEnterCompletion else { return }
        didEnterCompletion = true
        showCompletion()
    }

    /// 切换到清理完成页（Figma 968:4486）。
    private func showCompletion() {
        if reportsSkyDetailCleanup {
            Statistics.trackSkyCleanFinish()
        } else if let cleanupEntrance {
            CleanTrack.trackAIScanFinish(entrance: cleanupEntrance)
        }
        // stop() 会把画面拉回第 0 帧。第 0 帧是空的，交叉溶解会把这一帧拍进去，结束时闪一下。
        animationView?.pause()
        mediaHost.isHidden = true
        successIcon.isHidden = false
        progressTrack.isHidden = true
        percentLabel.isHidden = true
        confirmButton.isHidden = false

        titleLabel.attributedText = styledText(
            "Congratulations!".aglocal,
            font: Theme.Font.bold(24),
            color: Theme.Color.textPrimary,
            lineHeight: 32
        )
        detailLabel.attributedText = makeCompletionDetail()

        titleLabel.snp.remakeConstraints { make in
            make.top.equalTo(successIcon.snp.bottom).offset(28.fit)
            make.centerX.equalToSuperview()
            make.width.equalTo(342.fit)
        }

        UIView.transition(with: view, duration: 0.28, options: .transitionCrossDissolve) {
            self.view.layoutIfNeeded()
        }
    }

    private func movingMessage() -> String {
        let key: String
        if isVideo {
            key = deletedCount == 1
                ? "Moving %d video to\nRecently Deleted."
                : "Moving %d videos to\nRecently Deleted."
        } else {
            key = deletedCount == 1
                ? "Moving %d photo to\nRecently Deleted."
                : "Moving %d photos to\nRecently Deleted."
        }
        return String(format: key.aglocal, deletedCount)
    }

    /// 「You have deleted 10 photos and / saved 99.9 MB of storage space.」数量和体积用蓝色粗体。
    private func makeCompletionDetail() -> NSAttributedString {
        let sizeText = Formatters.byteSize(freedBytes)
        let key: String
        if isVideo {
            key = deletedCount == 1
                ? "You have deleted %1$d video and\nsaved %2$@ of storage space."
                : "You have deleted %1$d videos and\nsaved %2$@ of storage space."
        } else {
            key = deletedCount == 1
                ? "You have deleted %1$d photo and\nsaved %2$@ of storage space."
                : "You have deleted %1$d photos and\nsaved %2$@ of storage space."
        }
        let full = String(format: key.aglocal, deletedCount, sizeText)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.minimumLineHeight = 28.fit
        paragraph.maximumLineHeight = 28.fit
        let result = NSMutableAttributedString(string: full, attributes: [
            .font: Theme.Font.medium(14),
            .foregroundColor: Theme.Color.textSecondary,
            .paragraphStyle: paragraph
        ])
        let highlight: [NSAttributedString.Key: Any] = [
            .font: Theme.Font.bold(20),
            .foregroundColor: Theme.Color.accent
        ]
        if let range = full.range(of: "\(deletedCount)") {
            result.addAttributes(highlight, range: NSRange(range, in: full))
        }
        if let range = full.range(of: sizeText) {
            result.addAttributes(highlight, range: NSRange(range, in: full))
        }
        return result
    }

    private func styledText(_ text: String, font: UIFont, color: UIColor, lineHeight: CGFloat) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.minimumLineHeight = lineHeight.fit
        paragraph.maximumLineHeight = lineHeight.fit
        return NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ])
    }

    /// Done 只认第一次。连点会重复 dismiss，删除回调也会跑两遍，
    /// 上一页会在关页动画中途被刷新两次。
    @objc private func tapConfirm() {
        guard !didFinish else { return }
        didFinish = true
        let finished = onFinished
        onFinished = nil
        finished?()
    }
}

