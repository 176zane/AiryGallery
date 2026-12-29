//
//  CleanViewerController.swift
//  AiryGallery
//
//  清理照片/视频详情页（对齐 Figma 754:6523）：
//  每一页是一整张白色卡片（照片、体积文案、勾选一起横滑）。
//  卡片按资源宽高比缩放，四周至少留 23。视频进入自动播放，点击切换播/停。
//

import UIKit
import Photos
import SnapKit
import SwifterKnife

final class CleanViewerController: UIViewController {

    private let items: [CleanAssetItem]
    private var currentIndex: Int
    private var selected: Set<String>

    /// 选中态变化时回调，供上一级页面同步
    var onSelectionChanged: ((Set<String>) -> Void)?

    // MARK: - 顶栏

    private let backButton = UIButton(type: .custom)
    private let titleLabel = UILabel()

    // MARK: - 主预览

    /// 整卡分页。一页一张白卡片，左右滑时卡片整体移动
    private var pageCollection: UICollectionView!

    // MARK: - 底部缩略图

    private var thumbCollection: UICollectionView?
    /// 多于 1 张时展示底栏（含大视频平铺列表）
    private var showsThumbStrip: Bool { items.count > 1 }
    /// 记录分页区尺寸，避免 layout 循环里反复 invalidate
    private var lastPageBounds: CGSize = .zero
    /// 主预览是否已按 currentIndex 对齐过（bounds 为 0 时 scroll 会失败）
    private var didAlignPageToCurrentIndex = false
    /// 分页区域：顶到标题下沿，底到缩略图上沿。23 的边距留在每一页卡片内部
    private let pageSlot = UILayoutGuide()
    /// 宽 / 高。先用 PHAsset 像素，照片再按方向校正
    private var aspectRatios: [CGFloat] = []
    private let aspectManager = PHImageManager()

    /// 兼容旧调用方参数（实际以 items.count 决定是否展示底栏）
    init(items: [CleanAssetItem], startIndex: Int, showsGroupNav: Bool, selected: Set<String>) {
        self.items = items
        self.currentIndex = max(0, min(startIndex, items.count - 1))
        self.selected = selected
        super.init(nibName: nil, bundle: nil)
        // 系统 TabBar 已由 MainTabBarController 屏蔽；勿再设 hidesBottomBarWhenPushed，
        // 否则 pop 回一级时系统会预留底部灰条占位。
        _ = showsGroupNav
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
        setupBackground()
        setupChrome()
        if showsThumbStrip { setupThumbStrip() }
        setupPreview()
        cachePixelAspects()
        correctPhotoAspects()
        updateForCurrentItem()
        // 首帧 layout 后再对齐；bounds 为 0 时 scrollToItem 会静默失败，导致大图停在第 0 张
        DispatchQueue.main.async { [weak self] in
            self?.alignPageAndThumbToCurrentIndex(animated: false)
            self?.playVisibleVideoIfNeeded()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        pauseAllVisibleVideos()
    }

    // MARK: - 背景

    private func setupBackground() {
        let background = UIImageView(image: UIImage(named: "bg_clean"))
        background.contentMode = .scaleAspectFill
        background.clipsToBounds = true
        view.addSubview(background)
        background.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // bounds 变化时刷新分页 cell 尺寸，并强制对齐到 currentIndex
        // （invalidate 后若不重设 offset，偶现大图页与底栏缩略图错位）
        let pageSize = pageCollection.bounds.size
        if pageSize.width > 0, pageSize != lastPageBounds {
            lastPageBounds = pageSize
            pageCollection.collectionViewLayout.invalidateLayout()
            pageCollection.layoutIfNeeded()
            syncPageOffsetToCurrentIndex(animated: false)
            didAlignPageToCurrentIndex = true
        } else if pageSize.width > 0, !didAlignPageToCurrentIndex {
            syncPageOffsetToCurrentIndex(animated: false)
            didAlignPageToCurrentIndex = true
        }
    }

    /// 主预览 + 底栏同步滚到 currentIndex（用 contentOffset，分页比 scrollToItem 更可靠）
    private func alignPageAndThumbToCurrentIndex(animated: Bool) {
        syncPageOffsetToCurrentIndex(animated: animated)
        let path = IndexPath(item: currentIndex, section: 0)
        if let thumbCollection,
           thumbCollection.numberOfItems(inSection: 0) > currentIndex {
            thumbCollection.scrollToItem(at: path, at: .centeredHorizontally, animated: animated)
        }
        if pageCollection.bounds.width > 0 {
            didAlignPageToCurrentIndex = true
        }
    }

    private func syncPageOffsetToCurrentIndex(animated: Bool) {
        guard items.indices.contains(currentIndex) else { return }
        guard pageCollection.bounds.width > 0 else { return }
        let target = CGPoint(x: pageCollection.pageOffsetX(forItem: currentIndex), y: 0)
        if animated {
            pageCollection.setContentOffset(target, animated: true)
        } else {
            pageCollection.setContentOffset(target, animated: false)
        }
    }

    // MARK: - 顶栏（返回 + 张数）

    private func setupChrome() {
        let image = UIImage(named: "ic_back")
        if image == nil {
            print("[CleanViewer] ic_back 资源缺失，详情页没有返回图标")
        }
        backButton.setBackgroundImage(image, for: .normal)
        backButton.adjustsImageWhenHighlighted = false
        backButton.addTarget(self, action: #selector(goBack), for: .touchUpInside)
        backButton.accessibilityLabel = "Back".aglocal

        titleLabel.font = Theme.Font.bold(20)
        titleLabel.textColor = Theme.Color.textPrimary
        titleLabel.textAlignment = .center
        titleLabel.text = groupTitle()

        view.addSubviews(backButton, titleLabel)

        backButton.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.top.equalTo(view.safeAreaLayoutGuide)
            make.size.equalTo(44.fit)
        }
        titleLabel.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.centerY.equalTo(backButton)
            make.leading.greaterThanOrEqualTo(backButton.snp.trailing).offset(8.fit)
            make.trailing.lessThanOrEqualToSuperview().offset(-(24 + 44).fit)
        }
    }

    /// 顶栏标题，如 "6 Photos"。整组都是视频时用 Videos。
    private func groupTitle() -> String {
        let count = items.count
        let key = items.allSatisfy(\.isVideo)
            ? (count == 1 ? "video" : "videos")
            : (count == 1 ? "photo" : "photos")
        let unit = key.aglocal
        let titled = unit.prefix(1).uppercased() + unit.dropFirst()
        return "%d %@".aglocalFormat(with: count, String(titled))
    }

    // MARK: - 主预览区

    private func setupPreview() {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0

        pageCollection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        // 阿拉伯语会把横向列表从右往左排。缩略图按数据下标描边，大图用下标乘宽度定位。
        // 两边方向不一致时，蓝框锁住的小图和中间大图就不是同一张。这两条固定从左到右。
        pageCollection.semanticContentAttribute = .forceLeftToRight
        pageCollection.isPagingEnabled = true
        pageCollection.backgroundColor = .clear
        pageCollection.showsHorizontalScrollIndicator = false
        pageCollection.contentInsetAdjustmentBehavior = .never
        pageCollection.dataSource = self
        pageCollection.delegate = self
        pageCollection.register(CleanViewerPage.self, forCellWithReuseIdentifier: CleanViewerPage.reuseID)

        view.addLayoutGuide(pageSlot)
        view.addSubview(pageCollection)

        // 分页区贴到标题和缩略图。23 的间距由每一页里的白卡片自己留。
        pageSlot.snp.makeConstraints { make in
            make.top.equalTo(titleLabel.snp.bottom)
            make.leading.trailing.equalToSuperview()
            if let thumbCollection {
                make.bottom.equalTo(thumbCollection.snp.top)
            } else {
                make.bottom.equalTo(view.safeAreaLayoutGuide)
            }
        }
        pageCollection.snp.makeConstraints { make in
            make.edges.equalTo(pageSlot)
        }
    }

    // MARK: - 底部缩略图条

    private func setupThumbStrip() {
        let layout = CenteredHorizontalFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 10.fit
        layout.sectionInset = UIEdgeInsets(top: 0, left: 20.fit, bottom: 0, right: 20.fit)

        let collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.semanticContentAttribute = .forceLeftToRight
        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        collection.clipsToBounds = false
        collection.contentInsetAdjustmentBehavior = .never
        collection.dataSource = self
        collection.delegate = self
        collection.tag = 99
        // 完全禁用系统选中机制，避免 didSelect 收尾重置 cell 外观
        collection.allowsSelection = false
        collection.register(CleanViewerThumb.self, forCellWithReuseIdentifier: CleanViewerThumb.reuseID)
        view.addSubview(collection)
        thumbCollection = collection

        collection.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            // 选中格是 92，蓝边还要再伸出 3。条加高，上下才切不掉描边。
            make.height.equalTo(98.fit)
            make.bottom.equalTo(view.safeAreaLayoutGuide).offset(-8.fit)
        }
    }

    // MARK: - 按资源宽高比适配卡片

    /// 先用像素宽高占位，避免首帧没有比例。
    private func cachePixelAspects() {
        let ids = items.map(\.identifier)
        let fetch = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var map: [String: CGFloat] = [:]
        fetch.enumerateObjects { asset, _, _ in
            map[asset.localIdentifier] = Self.pixelAspect(of: asset)
        }
        aspectRatios = ids.map { map[$0] ?? 1 }
    }

    /// 照片的像素宽高不含旋转方向，用小图的实际尺寸校正。
    private func correctPhotoAspects() {
        let ids = items.map(\.identifier)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let fetch = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
            var map: [String: CGFloat] = [:]
            fetch.enumerateObjects { asset, _, _ in
                guard asset.mediaType == .image else { return }
                map[asset.localIdentifier] = self.orientedAspect(of: asset)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                var changed = false
                for (index, id) in ids.enumerated() where index < self.aspectRatios.count {
                    guard let ratio = map[id], abs(ratio - self.aspectRatios[index]) > 0.02 else { continue }
                    self.aspectRatios[index] = ratio
                    changed = true
                }
                guard changed else { return }
                for cell in self.pageCollection.visibleCells {
                    guard let page = cell as? CleanViewerPage,
                          let index = self.pageCollection.indexPath(for: cell)?.item,
                          self.aspectRatios.indices.contains(index) else { continue }
                    page.updateAspect(self.aspectRatios[index])
                }
            }
        }
    }

    private static func pixelAspect(of asset: PHAsset) -> CGFloat {
        let width = CGFloat(asset.pixelWidth)
        let height = CGFloat(asset.pixelHeight)
        guard width > 0, height > 0 else { return 1 }
        return width / height
    }

    /// 同步取一张小图，UIImage.size 已包含方向。失败时退回像素比例。
    private func orientedAspect(of asset: PHAsset) -> CGFloat {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.deliveryMode = .fastFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        var ratio = Self.pixelAspect(of: asset)
        aspectManager.requestImage(
            for: asset,
            targetSize: CGSize(width: 64, height: 64),
            contentMode: .aspectFit,
            options: options
        ) { image, _ in
            guard let image, image.size.width > 0, image.size.height > 0 else { return }
            ratio = image.size.width / image.size.height
        }
        return ratio.isFinite && ratio > 0 ? ratio : 1
    }

    private func aspectRatio(at index: Int) -> CGFloat {
        guard aspectRatios.indices.contains(index) else { return 1 }
        let ratio = aspectRatios[index]
        return ratio.isFinite && ratio > 0 ? ratio : 1
    }

    // MARK: - 状态刷新

    private func updateForCurrentItem() {
        guard items.indices.contains(currentIndex) else { return }
        updatePageSelection()
        syncThumbStrip(scrollToCurrent: true)
    }

    /// 同步底栏：先刷所有可见 cell 的描边/勾选，再滚动到当前项
    private func syncThumbStrip(scrollToCurrent: Bool) {
        guard let thumbCollection else { return }
        // 当前项变大，需要按新的格子尺寸重排
        thumbCollection.collectionViewLayout.invalidateLayout()
        applyStripSelectionStates()
        if scrollToCurrent,
           thumbCollection.numberOfItems(inSection: 0) > currentIndex {
            thumbCollection.scrollToItem(
                at: IndexPath(item: currentIndex, section: 0),
                at: .centeredHorizontally,
                animated: true)
        }
    }

    /// 直接操作可见 cell 的 layer 设置描边/勾选态，不经过 UICollectionView 选中机制
    private func applyStripSelectionStates() {
        guard let thumbCollection else { return }
        for cell in thumbCollection.visibleCells {
            guard let stripCell = cell as? CleanViewerThumb,
                  let indexPath = thumbCollection.indexPath(for: cell),
                  items.indices.contains(indexPath.item) else { continue }
            let item = items[indexPath.item]
            stripCell.applySelectionState(
                isSelected: selected.contains(item.identifier),
                isCurrent: indexPath.item == currentIndex
            )
        }
    }

    /// 勾选画在每一张卡片上，滑动时要跟着卡片走
    private func updatePageSelection() {
        for cell in pageCollection.visibleCells {
            guard let page = cell as? CleanViewerPage,
                  let index = pageCollection.indexPath(for: cell)?.item,
                  items.indices.contains(index) else { continue }
            page.setSelected(selected.contains(items[index].identifier))
        }
    }

    // MARK: - 视频播放控制

    /// 对当前页可见的视频 cell 发起自动播放
    private func playVisibleVideoIfNeeded() {
        let path = IndexPath(item: currentIndex, section: 0)
        guard let cell = pageCollection.cellForItem(at: path) as? CleanViewerPage else { return }
        cell.autoPlayIfVideo()
    }

    private func pauseAllVisibleVideos() {
        for cell in pageCollection.visibleCells {
            (cell as? CleanViewerPage)?.pausePlayback()
        }
    }

    // MARK: - 动作

    @objc private func goBack() {
        onSelectionChanged?(selected)
        navigationController?.popViewController(animated: true)
    }

    private func toggleSelection(at index: Int) {
        guard items.indices.contains(index) else { return }
        let item = items[index]
        // Best 项在详情页同样允许勾选 / 取消勾选
        if selected.contains(item.identifier) {
            selected.remove(item.identifier)
        } else {
            selected.insert(item.identifier)
        }
        updatePageSelection()
        syncThumbStrip(scrollToCurrent: false)
        onSelectionChanged?(selected)
    }

    private func jumpToPage(_ index: Int, animated: Bool) {
        guard items.indices.contains(index) else { return }
        pauseAllVisibleVideos()
        guard index != currentIndex else {
            syncThumbStrip(scrollToCurrent: false)
            return
        }
        currentIndex = index
        syncPageOffsetToCurrentIndex(animated: animated)
        updateForCurrentItem()
        // 滚动结束后再播；无动画时立即播
        if animated {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.playVisibleVideoIfNeeded()
            }
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.playVisibleVideoIfNeeded()
            }
        }
    }

    /// 根据主预览 contentOffset 反推页码，保证与可见大图一致
    private func pageIndexFromOffset() -> Int {
        pageCollection.pageItemNearestCenter(count: items.count)
    }
}

// MARK: - UICollectionView

extension CleanViewerController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        items.count
    }

    func collectionView(_ collectionView: UICollectionView,
                        cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        if collectionView.tag == 99 {
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: CleanViewerThumb.reuseID,
                for: indexPath) as! CleanViewerThumb
            let item = items[indexPath.item]
            cell.configure(
                item: item,
                isSelected: selected.contains(item.identifier),
                isCurrent: indexPath.item == currentIndex)
            cell.onToggle = { [weak self] in
                self?.toggleSelection(at: indexPath.item)
            }
            cell.onTap = { [weak self] in
                self?.jumpToPage(indexPath.item, animated: true)
            }
            return cell
        }

        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: CleanViewerPage.reuseID,
            for: indexPath) as! CleanViewerPage
        let item = items[indexPath.item]
        cell.configure(
            item: item,
            aspect: aspectRatio(at: indexPath.item),
            position: indexPath.item + 1,
            total: items.count,
            isSelected: selected.contains(item.identifier))
        cell.onToggle = { [weak self] in
            self?.toggleSelection(at: indexPath.item)
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        if collectionView.tag == 99 {
            let side: CGFloat = indexPath.item == currentIndex ? 92.fit : 80.fit
            return CGSize(width: side, height: side)
        }
        return collectionView.bounds.size
    }

    func collectionView(_ collectionView: UICollectionView,
                        willDisplay cell: UICollectionViewCell,
                        forItemAt indexPath: IndexPath) {
        // 底栏 cell 上屏前强制对齐描边/勾选态（覆盖滚动中复用带来的旧状态）
        if collectionView.tag == 99,
           let stripCell = cell as? CleanViewerThumb,
           items.indices.contains(indexPath.item) {
            let item = items[indexPath.item]
            stripCell.applySelectionState(
                isSelected: selected.contains(item.identifier),
                isCurrent: indexPath.item == currentIndex
            )
            return
        }
        // 仅当前页视频自动播放，避免预取 cell 抢播
        guard collectionView === pageCollection,
              indexPath.item == currentIndex,
              let mediaCell = cell as? CleanViewerPage else { return }
        mediaCell.autoPlayIfVideo()
    }

    func collectionView(_ collectionView: UICollectionView,
                        didEndDisplaying cell: UICollectionViewCell,
                        forItemAt indexPath: IndexPath) {
        guard collectionView === pageCollection else { return }
        (cell as? CleanViewerPage)?.pausePlayback()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        if scrollView === thumbCollection {
            applyStripSelectionStates()
            return
        }
        guard scrollView === pageCollection else { return }
        let page = pageIndexFromOffset()
        if page != currentIndex {
            currentIndex = page
            updateForCurrentItem()
        } else {
            syncThumbStrip(scrollToCurrent: false)
        }
        playVisibleVideoIfNeeded()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        // 底栏 scrollToItem 动画结束后再校正一次描边
        if scrollView === thumbCollection {
            applyStripSelectionStates()
            return
        }
        guard scrollView === pageCollection else { return }
        // 该回调只由 jumpToPage 的 setContentOffset(animated:) 触发，目标就是 currentIndex。
        // 分页动画偶现提前回调（offset 还停在旧页附近），此时若按 offset 反推回写
        // currentIndex，标题/勾选/描边会被整体打回旧值 —— 必须以 currentIndex 为准。
        updateForCurrentItem()
        playVisibleVideoIfNeeded()
    }
}

// MARK: - 主预览 Cell（图片 / 视频）

private final class CleanViewerPage: UICollectionViewCell {
    static let reuseID = "CleanViewerPage"

    /// 点卡片右下角勾选
    var onToggle: (() -> Void)?

    private let card = UIView()
    private let photoFrame = UIView()
    private let imageView = UIImageView()
    private let metaLabel = UILabel()
    private let checkboxButton = UIButton(type: .custom)
    private let checkIcon = UIImageView()
    private let playerContainer = UIView()
    private let playButton = UIImageView(image: UIImage(named: "btn_scan_video_play_large"))
    /// 视频的请求、播放器创建和释放都交给它。播放时隐藏中间的播放按钮。
    private lazy var videoPlayer: AssetVideoPlayer = {
        let player = AssetVideoPlayer(container: playerContainer, logTag: "CleanViewerPage")
        player.onPlayingChanged = { [weak self] playing in
            guard let self else { return }
            self.playButton.isHidden = playing || !self.isVideo
        }
        return player
    }()
    private var requestID: PHImageRequestID?
    private var currentId: String?
    private var isVideo = false
    /// 宽 / 高，用来决定这张白卡片的大小
    private var aspect: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .clear
        clipsToBounds = false
        contentView.clipsToBounds = false

        card.backgroundColor = UIColor.white.withAlphaComponent(0.9)
        card.layer.cornerRadius = 30.fit
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.white.cgColor
        card.layer.shadowColor = UIColor(hex: 0x5B8ED5).cgColor
        card.layer.shadowOpacity = 0.15
        card.layer.shadowRadius = 20.fit
        card.layer.shadowOffset = CGSize(width: 0, height: 8.fit)

        photoFrame.backgroundColor = Theme.Color.separator
        photoFrame.layer.cornerRadius = 20.fit
        photoFrame.clipsToBounds = true

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true

        playerContainer.backgroundColor = .black
        playerContainer.isHidden = true
        playerContainer.clipsToBounds = true

        playButton.contentMode = .scaleAspectFit
        playButton.isHidden = true
        playButton.isUserInteractionEnabled = false

        metaLabel.font = Theme.Font.semibold(14)
        metaLabel.textColor = Theme.Color.textSecondary

        checkIcon.contentMode = .scaleAspectFit
        checkIcon.isUserInteractionEnabled = false
        checkboxButton.addTarget(self, action: #selector(toggleSelection), for: .touchUpInside)
        checkboxButton.accessibilityLabel = "Toggle selection".aglocal
        checkboxButton.addSubview(checkIcon)

        contentView.addSubview(card)
        card.addSubviews(photoFrame, metaLabel, checkboxButton)
        photoFrame.addSubviews(imageView, playerContainer, playButton)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        photoFrame.addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutCard()
        videoPlayer.layout()
    }

    /// 白卡片在页内居中，并保证离页边至少 23。照片、文案、勾选都在这张卡片里。
    private func layoutCard() {
        let bounds = contentView.bounds
        let margin = 23.fit
        let horizontalPad = 12.fit
        let topPad = 12.fit
        let bottomPad = 60.fit
        let maxPhotoW = bounds.width - margin * 2 - horizontalPad * 2
        let maxPhotoH = bounds.height - margin * 2 - topPad - bottomPad
        guard maxPhotoW > 1, maxPhotoH > 1, aspect > 0 else { return }

        var photoW = maxPhotoW
        var photoH = photoW / aspect
        if photoH > maxPhotoH {
            photoH = maxPhotoH
            photoW = photoH * aspect
        }
        let scale = UIScreen.main.scale
        photoW = (photoW * scale).rounded(.down) / scale
        photoH = (photoH * scale).rounded(.down) / scale

        let cardW = photoW + horizontalPad * 2
        let cardH = photoH + topPad + bottomPad
        card.frame = CGRect(
            x: (bounds.width - cardW) / 2,
            y: (bounds.height - cardH) / 2,
            width: cardW,
            height: cardH)
        photoFrame.frame = CGRect(x: horizontalPad, y: topPad, width: photoW, height: photoH)
        imageView.frame = photoFrame.bounds
        playerContainer.frame = photoFrame.bounds

        let playSide = 55.fit
        playButton.frame = CGRect(
            x: (photoW - playSide) / 2,
            y: (photoH - playSide) / 2,
            width: playSide,
            height: playSide)

        let checkSide = 28.fit
        checkboxButton.frame = CGRect(
            x: cardW - 18.fit - checkSide,
            y: cardH - 18.fit - checkSide,
            width: checkSide,
            height: checkSide)
        checkIcon.frame = checkboxButton.bounds

        let metaX = 20.fit
        let metaH = 20.fit
        let metaW = checkboxButton.frame.minX - 8.fit - metaX
        metaLabel.frame = CGRect(
            x: metaX,
            y: checkboxButton.frame.midY - metaH / 2,
            width: max(metaW, 0),
            height: metaH)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        videoPlayer.reset()
        AssetImageLoader.shared.cancel(requestID)
        requestID = nil
        imageView.image = nil
        currentId = nil
        isVideo = false
        playButton.isHidden = true
        onToggle = nil
    }

    func configure(item: CleanAssetItem,
                   aspect: CGFloat,
                   position: Int,
                   total: Int,
                   isSelected: Bool) {
        let nextAspect = aspect.isFinite && aspect > 0 ? aspect : 1
        if abs(self.aspect - nextAspect) > 0.01 {
            self.aspect = nextAspect
            setNeedsLayout()
        }
        metaLabel.text = "%1$@ · %2$d of %3$d".aglocalFormat(
            with: Formatters.byteSize(item.byteSize),
            position,
            total)
        setSelected(isSelected)
        guard currentId != item.identifier else { return }

        AssetImageLoader.shared.cancel(requestID)
        requestID = nil
        imageView.image = nil

        currentId = item.identifier
        isVideo = item.isVideo
        playButton.isHidden = !item.isVideo

        let asset = AssetImageLoader.shared.asset(for: item.identifier)
        // 只取视频资源，不建播放器。真正滑到这一页才开播。
        videoPlayer.load(item.isVideo ? asset : nil)
        guard let asset else { return }
        let expectedId = item.identifier
        requestID = AssetImageLoader.shared.requestFullImage(for: asset) { [weak self] img in
            guard let self, self.currentId == expectedId else { return }
            self.imageView.image = img
        }
    }

    func updateAspect(_ aspect: CGFloat) {
        let next = aspect.isFinite && aspect > 0 ? aspect : 1
        guard abs(self.aspect - next) > 0.01 else { return }
        self.aspect = next
        setNeedsLayout()
    }

    func setSelected(_ isSelected: Bool) {
        let name = isSelected ? "checkbox_inner_on" : "checkbox_inner_off"
        checkIcon.image = UIImage(named: name)
    }

    @objc private func toggleSelection() {
        onToggle?()
    }

    /// 进入可见且为视频时自动播放（若 AVAsset 未就绪则记下标记，就绪后补播）
    func autoPlayIfVideo() {
        guard isVideo else { return }
        videoPlayer.play()
    }

    /// 滑走或页面消失时调用：停播并释放播放器，解码器还给系统。
    func pausePlayback() {
        videoPlayer.stop()
    }

    /// 点画面切换播放 / 暂停。暂停保留进度。
    @objc private func handleTap() {
        guard isVideo else { return }
        if videoPlayer.isPlaying {
            videoPlayer.pause()
        } else {
            videoPlayer.play()
        }
    }
}

// MARK: - 底部缩略图 Cell

private final class CleanViewerThumb: UICollectionViewCell {
    static let reuseID = "CleanViewerThumb"

    private let thumb = CleanThumbView()
    /// 当前页的蓝边。画在白色圆角底的外面，不占照片四周的白边。
    private let selectionStroke = CALayer()
    private let checkIcon = UIImageView()
    private let checkboxButton = UIButton(type: .custom)
    /// 整格点击按钮（在 checkboxButton 之下，避免手势吞掉勾选按钮的触摸）
    private let tapButton = UIButton(type: .custom)
    /// 最佳照片角标。切图自带渐变底、圆角和星星，不再用代码拼。
    private let bestBadge = UIImageView()
    /// 当前缩略图的照片圆角
    private var photoCorner: CGFloat = 17.fit

    /// 右下角勾选回调
    var onToggle: (() -> Void)?
    /// 整格点击回调（跳转预览页）
    var onTap: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupUI() {
        clipsToBounds = false
        contentView.backgroundColor = UIColor.white.withAlphaComponent(0.6)
        contentView.layer.cornerRadius = 20.fit
        contentView.layer.masksToBounds = true
        selectionStroke.borderColor = UIColor(hex: 0x639FFF).cgColor
        selectionStroke.borderWidth = 3.fit
        selectionStroke.isHidden = true
        layer.insertSublayer(selectionStroke, at: 0)

        thumb.clipsToBounds = true
        thumb.contentMode = .scaleAspectFill

        checkIcon.contentMode = .scaleAspectFit
        checkIcon.isUserInteractionEnabled = false
        checkboxButton.addTarget(self, action: #selector(tapCheckbox), for: .touchUpInside)
        tapButton.addTarget(self, action: #selector(handleCellTap), for: .touchUpInside)

        // 设计稿 26pt，贴在照片左上角。资源是 @3x 78×78，对应 26pt。
        bestBadge.isHidden = true
        bestBadge.isUserInteractionEnabled = false
        bestBadge.contentMode = .scaleAspectFit
        bestBadge.image = UIImage(named: "ic_best_marker")
        if bestBadge.image == nil {
            print("[CleanViewer] ic_best_marker 资源缺失，最佳照片角标不显示")
        }

        contentView.addSubviews(thumb, checkIcon, tapButton, checkboxButton, bestBadge)

        thumb.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(3.fit)
        }
        tapButton.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        checkIcon.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-9.fit)
            make.bottom.equalToSuperview().offset(-9.fit)
            make.size.equalTo(20.fit)
        }
        checkboxButton.snp.makeConstraints { make in
            make.center.equalTo(checkIcon)
            make.size.equalTo(32.fit)
        }
        bestBadge.snp.makeConstraints { make in
            make.leading.top.equalTo(thumb)
            make.size.equalTo(26.fit)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        clipsToBounds = false
        let line = selectionStroke.borderWidth
        selectionStroke.frame = bounds.insetBy(dx: -line, dy: -line)
        selectionStroke.cornerRadius = contentView.layer.cornerRadius + line
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        thumb.prepareForReuse()
        bestBadge.isHidden = true
        selectionStroke.isHidden = true
        onToggle = nil
        onTap = nil
    }

    func configure(item: CleanAssetItem, isSelected: Bool, isCurrent: Bool) {
        let side: CGFloat = isCurrent ? 92.fit : 80.fit
        thumb.configure(identifier: item.identifier, targetSize: CGSize(width: side, height: side))
        bestBadge.isHidden = !item.isBest
        checkboxButton.isEnabled = true
        applySelectionState(isSelected: isSelected, isCurrent: isCurrent)
    }

    func applySelectionState(isSelected: Bool, isCurrent: Bool) {
        let photoInset: CGFloat = 3.fit
        let checkTrailing: CGFloat = isCurrent ? 10.fit : 9.fit
        let checkBottom: CGFloat = isCurrent ? 16.fit : 9.fit
        photoCorner = isCurrent ? 21.fit : 17.fit

        thumb.layer.cornerRadius = photoCorner
        thumb.snp.remakeConstraints { make in
            make.edges.equalToSuperview().inset(photoInset)
        }
        checkIcon.snp.remakeConstraints { make in
            make.trailing.equalToSuperview().offset(-checkTrailing)
            make.bottom.equalToSuperview().offset(-checkBottom)
            make.size.equalTo(20.fit)
        }
        checkIcon.image = UIImage(named: isSelected ? "checkbox_inner_on" : "checkbox_inner_off")

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contentView.backgroundColor = isCurrent ? .white : UIColor.white.withAlphaComponent(0.6)
        contentView.layer.cornerRadius = isCurrent ? 24.fit : 20.fit
        selectionStroke.isHidden = !isCurrent
        CATransaction.commit()
        setNeedsLayout()
    }

    @objc private func tapCheckbox() { onToggle?() }
    @objc private func handleCellTap() { onTap?() }
}

/// 横滑缩略条：格子高度不同，垂直居中，避免当前项变大后顶对齐。
private final class CenteredHorizontalFlowLayout: UICollectionViewFlowLayout {

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        guard let source = super.layoutAttributesForElements(in: rect) else { return nil }
        let copied = source.compactMap { $0.copy() as? UICollectionViewLayoutAttributes }
        copied.forEach(centerVertically)
        return copied
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard let attr = super.layoutAttributesForItem(at: indexPath)?.copy()
                as? UICollectionViewLayoutAttributes else { return nil }
        centerVertically(attr)
        return attr
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        true
    }

    private func centerVertically(_ attributes: UICollectionViewLayoutAttributes) {
        guard attributes.representedElementCategory == .cell,
              let height = collectionView?.bounds.height,
              height > 0 else { return }
        attributes.center.y = height / 2
    }
}
