//
//  YearbookPhotoController.swift
//  AiryGallery
//
//  年鉴二级页（对齐 Figma 753:5685）。
//  顶栏是分类名，下面是收藏缩略图，底部是收藏 / 删除 / 编辑。
//  中间白卡片跟清理详情一样：整张卡片横滑，并按照片宽高比缩放。
//

import UIKit
import Photos
import SnapKit
import SwifterKnife

final class YearbookPhotoController: UIViewController {

    /// 收藏或删除成功后通知年鉴列表重读。
    var onLibraryChange: (() -> Void)?

    private var identifiers: [String]
    private var currentIndex: Int
    private let titleText: String

    private let titleLabel = UILabel()
    private let favoriteButton = UIButton(type: .custom)
    private let favoriteIcon = UIImageView()
    /// 底部右侧涂鸦。当前是视频时藏起来。
    private var editButton: UIButton!
    private var pageCollection: UICollectionView!
    private var thumbCollection: UICollectionView!
    private var lastPageBounds: CGSize = .zero
    private var didAlignPageToCurrentIndex = false
    /// 宽 / 高。先用像素，再用小图方向校正。
    private var aspectRatios: [CGFloat] = []
    private var byteSizes: [String: Int64] = [:]
    private let aspectManager = PHImageManager()
    /// 收藏请求进行中时忽略重复点击。
    private var isUpdatingFavorite = false
    /// 正在取原图并进入涂鸦，避免连点推两页。
    private var isOpeningDraw = false

    init(titleText: String, identifiers: [String], startIndex: Int) {
        self.titleText = titleText
        self.identifiers = identifiers
        let last = max(identifiers.count - 1, 0)
        self.currentIndex = min(max(startIndex, 0), last)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupBackground()
        setupChrome()
        setupThumbs()
        setupActions()
        setupPages()
        cachePixelAspects()
        correctPhotoAspects()
        refreshFavoriteButton()
        DispatchQueue.main.async { [weak self] in
            self?.alignPageAndThumbToCurrentIndex(animated: false)
            self?.playVisibleVideoIfNeeded()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        pauseAllVisibleVideos()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Statistics.trackYearbookDetailShow()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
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

    private func setupBackground() {
        view.backgroundColor = Theme.Color.background
        let background = UIImageView(image: UIImage(named: "bg_yearbook"))
        if background.image == nil {
            print("[YearbookPhoto] bg_yearbook 资源缺失，页面只剩底色")
        }
        background.contentMode = .scaleAspectFill
        background.clipsToBounds = true
        view.addSubview(background)
        background.snp.makeConstraints { $0.edges.equalToSuperview() }
    }

    private func setupChrome() {
        let back = UIButton.secondaryBack(target: self, action: #selector(goBack))

        titleLabel.text = titleText
        titleLabel.font = Theme.Font.bold(20)
        titleLabel.textColor = Theme.Color.textPrimary
        titleLabel.textAlignment = .center

        let balance = UIView()
        view.addSubviews(back, titleLabel, balance)
        back.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.top.equalTo(view.safeAreaLayoutGuide)
            make.size.equalTo(44.fit)
        }
        balance.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-24.fit)
            make.centerY.equalTo(back)
            make.size.equalTo(44.fit)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalTo(back.snp.trailing).offset(8.fit)
            make.trailing.equalTo(balance.snp.leading).offset(-8.fit)
            make.centerY.equalTo(back)
        }
    }

    private func setupThumbs() {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 10.fit
        layout.itemSize = CGSize(width: 72.fit, height: 72.fit)
        let verticalInset = (92.fit - 72.fit) / 2
        layout.sectionInset = UIEdgeInsets(top: verticalInset, left: 0, bottom: verticalInset, right: 0)

        let collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        // 阿拉伯语会把横向列表从右往左排。缩略图按数据下标描边，大图用下标乘宽度定位。
        // 两边方向不一致时，蓝框锁住的小图和中间大图就不是同一张。这两条固定从左到右。
        collection.semanticContentAttribute = .forceLeftToRight
        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        collection.clipsToBounds = false
        collection.contentInsetAdjustmentBehavior = .never
        collection.dataSource = self
        collection.delegate = self
        collection.register(YearbookPhotoThumbCell.self, forCellWithReuseIdentifier: YearbookPhotoThumbCell.reuseID)
        thumbCollection = collection
        view.addSubview(collection)
        collection.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.top.equalTo(view.safeAreaLayoutGuide).offset((44 + 12).fit)
            make.height.equalTo(92.fit)
        }
    }

    private func setupActions() {
        favoriteIcon.contentMode = .scaleAspectFit
        favoriteIcon.isUserInteractionEnabled = false
        styleActionButton(favoriteButton, icon: favoriteIcon, imageName: "ic_secondary_favourite")
        favoriteButton.accessibilityLabel = "Remove".aglocal
        favoriteButton.addTarget(self, action: #selector(toggleFavorite), for: .touchUpInside)

        let delete = makeActionButton(imageName: "ic_secondary_delete", label: "Delete".aglocal, action: #selector(deletePhoto))
        let edit = makeActionButton(imageName: "ic_secondary_edit", label: "Edit".aglocal, action: #selector(editPhoto))
        editButton = edit

        let row = UIStackView(arrangedSubviews: [favoriteButton, delete, edit])
        row.axis = .horizontal
        row.spacing = 48.fit
        row.alignment = .center
        view.addSubview(row)
        row.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.bottom.equalTo(view.safeAreaLayoutGuide).offset(-18.fit)
        }
    }

    private func setupPages() {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0

        let collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.semanticContentAttribute = .forceLeftToRight
        collection.isPagingEnabled = true
        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        collection.contentInsetAdjustmentBehavior = .never
        collection.dataSource = self
        collection.delegate = self
        collection.register(YearbookPhotoPage.self, forCellWithReuseIdentifier: YearbookPhotoPage.reuseID)
        pageCollection = collection
        view.addSubview(collection)
        collection.alwaysBounceVertical = false
        collection.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.equalTo(thumbCollection.snp.bottom)
            make.bottom.equalTo(favoriteButton.snp.top)
        }
        if let row = favoriteButton.superview {
            view.bringSubviewToFront(row)
        }
    }

    private func styleActionButton(_ button: UIButton, icon: UIImageView, imageName: String) {
        button.backgroundColor = UIColor.white.withAlphaComponent(0.82)
        button.layer.cornerRadius = 30.fit
        button.layer.borderWidth = 1
        button.layer.borderColor = UIColor.white.cgColor
        button.layer.shadowColor = UIColor(hex: 0x5B8ED5).cgColor
        button.layer.shadowOpacity = 0.15
        button.layer.shadowRadius = 21.fit
        button.layer.shadowOffset = CGSize(width: 0, height: 8.fit)
        button.clipsToBounds = false
        if let image = UIImage(named: imageName) {
            icon.image = image
        } else {
            print("[YearbookPhoto] \(imageName) 资源缺失")
        }
        button.addSubview(icon)
        icon.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(24.fit)
        }
        button.snp.makeConstraints { $0.size.equalTo(60.fit) }
    }

    private func makeActionButton(imageName: String, label: String, action: Selector) -> UIButton {
        let button = UIButton(type: .custom)
        let icon = UIImageView()
        styleActionButton(button, icon: icon, imageName: imageName)
        button.accessibilityLabel = label
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    private func alignPageAndThumbToCurrentIndex(animated: Bool) {
        syncPageOffsetToCurrentIndex(animated: animated)
        guard thumbCollection.numberOfItems(inSection: 0) > currentIndex else { return }
        thumbCollection.scrollToItem(
            at: IndexPath(item: currentIndex, section: 0),
            at: .centeredHorizontally,
            animated: animated)
        if pageCollection.bounds.width > 0 {
            didAlignPageToCurrentIndex = true
        }
    }

    private func syncPageOffsetToCurrentIndex(animated: Bool) {
        guard identifiers.indices.contains(currentIndex) else { return }
        guard pageCollection.bounds.width > 0 else { return }
        let target = CGPoint(x: pageCollection.pageOffsetX(forItem: currentIndex), y: 0)
        pageCollection.setContentOffset(target, animated: animated)
    }

    private func cachePixelAspects() {
        let ids = identifiers
        let fetch = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var map: [String: CGFloat] = [:]
        fetch.enumerateObjects { asset, _, _ in
            map[asset.localIdentifier] = Self.pixelAspect(of: asset)
        }
        aspectRatios = ids.map { map[$0] ?? 1 }
    }

    /// 像素宽高不含旋转方向，用小图实际尺寸校正后再重排可见卡片。
    private func correctPhotoAspects() {
        let ids = identifiers
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let fetch = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
            var map: [String: CGFloat] = [:]
            fetch.enumerateObjects { asset, _, _ in
                map[asset.localIdentifier] = self.orientedAspect(of: asset)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                var changed = false
                for (index, id) in self.identifiers.enumerated() {
                    guard let ratio = map[id], self.aspectRatios.indices.contains(index) else { continue }
                    guard abs(ratio - self.aspectRatios[index]) > 0.02 else { continue }
                    self.aspectRatios[index] = ratio
                    changed = true
                }
                guard changed else { return }
                for cell in self.pageCollection.visibleCells {
                    guard let page = cell as? YearbookPhotoPage,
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

    private func pageIndexFromOffset() -> Int {
        pageCollection.pageItemNearestCenter(count: identifiers.count)
    }

    private func jumpToPage(_ index: Int, animated: Bool) {
        guard identifiers.indices.contains(index), index != currentIndex else { return }
        pauseAllVisibleVideos()
        currentIndex = index
        syncPageOffsetToCurrentIndex(animated: animated)
        applyThumbSelection()
        refreshFavoriteButton()
        // 滑完再播当前页。无动画时下一轮再播，等 cell 先出现。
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

    private func applyThumbSelection() {
        for cell in thumbCollection.visibleCells {
            guard let thumb = cell as? YearbookPhotoThumbCell,
                  let indexPath = thumbCollection.indexPath(for: cell) else { continue }
            thumb.setSelected(indexPath.item == currentIndex)
        }
    }

    private func refreshFavoriteButton() {
        guard identifiers.indices.contains(currentIndex) else { return }
        let identifier = identifiers[currentIndex]
        let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject
        let favorite = asset?.isFavorite ?? false
        let name = favorite ? "ic_secondary_favourite" : "ic_secondary_favourite_inactive"
        favoriteIcon.image = UIImage(named: name)
        favoriteButton.accessibilityLabel = favorite ? "Remove".aglocal : "Keep".aglocal
        let video = asset?.mediaType == .video
        editButton.isHidden = video
        editButton.isUserInteractionEnabled = !video
    }

    /// 从当前名单拿掉一张。删掉的是当前张时，停在原来的位置（下一张补上来）。
    private func removeIdentifier(_ identifier: String) {
        guard let removed = identifiers.firstIndex(of: identifier) else { return }
        identifiers.remove(at: removed)
        if aspectRatios.indices.contains(removed) {
            aspectRatios.remove(at: removed)
        }
        byteSizes.removeValue(forKey: identifier)
        onLibraryChange?()
        guard !identifiers.isEmpty else {
            navigationController?.popViewController(animated: true)
            return
        }
        if currentIndex > removed {
            currentIndex -= 1
        }
        currentIndex = min(currentIndex, identifiers.count - 1)
        pageCollection.reloadData()
        thumbCollection.reloadData()
        pageCollection.layoutIfNeeded()
        syncPageOffsetToCurrentIndex(animated: false)
        alignPageAndThumbToCurrentIndex(animated: false)
        refreshFavoriteButton()
        playVisibleVideoIfNeeded()
    }

    @objc private func goBack() {
        navigationController?.popViewController(animated: true)
    }

    @objc private func toggleFavorite() {
        guard !isUpdatingFavorite, identifiers.indices.contains(currentIndex) else { return }
        let identifier = identifiers[currentIndex]
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else {
            showToast("Nothing to delete. Please try again.".aglocal)
            return
        }
        let next = !asset.isFavorite
        // 取消收藏先确认。加入收藏仍然直接写入。表里只统计取消收藏这一下。
        guard next else {
            Statistics.trackYearbookDetailClick(.unfavorite)
            confirmUnfavorite(isVideo: asset.mediaType == .video) { [weak self] in
                self?.applyFavoriteChange(identifier: identifier, next: false)
            }
            return
        }
        applyFavoriteChange(identifier: identifier, next: true)
    }

    /// 弹窗点确定后才改系统收藏。弹窗已经在显示时不再叠一层。
    private func confirmUnfavorite(isVideo: Bool, onConfirm: @escaping () -> Void) {
        guard presentedViewController == nil else { return }
        Statistics.trackYearbookUnfavoriteShow()
        let dialog = UnfavoriteConfirmController(isVideo: isVideo)
        dialog.onConfirm = {
            Statistics.trackYearbookUnfavoriteConfirm()
            onConfirm()
        }
        present(dialog, animated: false)
    }

    private func applyFavoriteChange(identifier: String, next: Bool) {
        guard !isUpdatingFavorite else { return }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else {
            showToast("Nothing to delete. Please try again.".aglocal)
            print("[YearbookPhoto] 收藏失败，资源已经不在相册里: \(identifier)")
            return
        }
        isUpdatingFavorite = true
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest(for: asset).isFavorite = next
        }) { [weak self] success, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isUpdatingFavorite = false
                guard success else {
                    let message = error?.localizedDescription ?? "Nothing to delete. Please try again.".aglocal
                    self.showToast(message)
                    print("[YearbookPhoto] 修改收藏失败: \(message)")
                    return
                }
                NotificationCenter.default.post(name: .assetFavoriteDidChange, object: nil)
                // 年鉴只收收藏。取消收藏后这张离开当前名单；重新收藏则留在这里。
                if next {
                    self.refreshFavoriteButton()
                    self.onLibraryChange?()
                } else {
                    self.removeIdentifier(identifier)
                }
            }
        }
    }

    @objc private func deletePhoto() {
        guard identifiers.indices.contains(currentIndex) else { return }
        Statistics.trackYearbookDetailClick(.delete)
        let identifier = identifiers[currentIndex]
        let cached = byteSizes[identifier]
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject
            let bytes = cached ?? asset.map { CleanScanEngine.resourceByteSize(for: $0) } ?? 0
            let isVideo = asset?.mediaType == .video
            DispatchQueue.main.async {
                guard let self else { return }
                guard self.identifiers.contains(identifier) else { return }
                CleanDeletion.start(
                    from: self,
                    identifiers: [identifier],
                    estimatedBytes: bytes,
                    unitName: (isVideo ? "videos" : "photos").aglocal,
                    isVideo: isVideo,
                    backgroundName: "bg_yearbook",
                    // 和天空详情删除、清理页删除同一场景。没买就停在这里，不进确认框。
                    subscribeScene: .clean
                ) { [weak self] _, _ in
                    self?.removeIdentifier(identifier)
                }
            }
        }
    }

    @objc private func editPhoto() {
        guard !isOpeningDraw, identifiers.indices.contains(currentIndex) else { return }
        Statistics.trackYearbookDetailClick(.edit)
        let identifier = identifiers[currentIndex]
        guard AssetImageLoader.shared.asset(for: identifier)?.mediaType != .video else { return }
        isOpeningDraw = true
        AssetImageLoader.shared.requestOriginalImage(for: identifier) { [weak self] image in
            guard let self else { return }
            self.isOpeningDraw = false
            guard let image else {
                self.showToast("Couldn't load the photo. Please try again.".aglocal)
                print("[YearbookPhoto] 进入涂鸦失败，原图没有取到: \(identifier)")
                return
            }
            let editor = DrawEditorController(image: image, backgroundName: "bg_yearbook", editEntrance: .detail)
            self.navigationController?.pushViewController(editor, animated: true)
        }
    }
}

extension YearbookPhotoController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        identifiers.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        if collectionView === thumbCollection {
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: YearbookPhotoThumbCell.reuseID, for: indexPath) as! YearbookPhotoThumbCell
            cell.configure(
                identifier: identifiers[indexPath.item],
                selected: indexPath.item == currentIndex)
            return cell
        }
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: YearbookPhotoPage.reuseID, for: indexPath) as! YearbookPhotoPage
        let identifier = identifiers[indexPath.item]
        cell.configure(
            identifier: identifier,
            aspect: aspectRatio(at: indexPath.item),
            position: indexPath.item + 1,
            total: identifiers.count,
            byteSize: byteSizes[identifier])
        cell.onByteSize = { [weak self] id, bytes in
            self?.byteSizes[id] = bytes
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        if collectionView === thumbCollection {
            return CGSize(width: 72.fit, height: 72.fit)
        }
        return collectionView.bounds.size
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard collectionView === thumbCollection else { return }
        jumpToPage(indexPath.item, animated: true)
    }

    func collectionView(_ collectionView: UICollectionView,
                        willDisplay cell: UICollectionViewCell,
                        forItemAt indexPath: IndexPath) {
        guard collectionView === pageCollection,
              indexPath.item == currentIndex,
              let page = cell as? YearbookPhotoPage else { return }
        page.autoPlayIfVideo()
    }

    func collectionView(_ collectionView: UICollectionView,
                        didEndDisplaying cell: UICollectionViewCell,
                        forItemAt indexPath: IndexPath) {
        guard collectionView === pageCollection else { return }
        (cell as? YearbookPhotoPage)?.pausePlayback()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView === pageCollection else { return }
        let page = pageIndexFromOffset()
        if page != currentIndex {
            currentIndex = page
            Statistics.trackYearbookDetailSwipe()
        }
        applyThumbSelection()
        playVisibleVideoIfNeeded()
        refreshFavoriteButton()
        guard thumbCollection.numberOfItems(inSection: 0) > currentIndex else { return }
        thumbCollection.scrollToItem(
            at: IndexPath(item: currentIndex, section: 0),
            at: .centeredHorizontally,
            animated: true)
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        guard scrollView === pageCollection else { return }
        applyThumbSelection()
        playVisibleVideoIfNeeded()
        refreshFavoriteButton()
    }

    /// 只播当前这一页。旁边预取出来的视频 cell 停掉。
    private func playVisibleVideoIfNeeded() {
        let path = IndexPath(item: currentIndex, section: 0)
        guard let page = pageCollection.cellForItem(at: path) as? YearbookPhotoPage else { return }
        page.autoPlayIfVideo()
    }

    private func pauseAllVisibleVideos() {
        for cell in pageCollection.visibleCells {
            (cell as? YearbookPhotoPage)?.pausePlayback()
        }
    }
}

/// 一页一张白卡片。照片、体积和「第几张」一起横滑，卡片按宽高比居中。视频自动播放。
private final class YearbookPhotoPage: UICollectionViewCell {

    static let reuseID = "YearbookPhotoPage"

    var onByteSize: ((String, Int64) -> Void)?
    var displayedImage: UIImage? { imageView.image }

    private let card = UIView()
    private let photoFrame = UIView()
    private let imageView = UIImageView()
    private let playerContainer = UIView()
    private let playButton = UIImageView(image: UIImage(named: "btn_scan_video_play_large"))
    /// 视频的请求、播放器创建和释放都交给它。播放时隐藏中间的播放按钮。
    private lazy var videoPlayer: AssetVideoPlayer = {
        let player = AssetVideoPlayer(container: playerContainer, logTag: "YearbookPhoto")
        player.onPlayingChanged = { [weak self] playing in
            guard let self else { return }
            self.playButton.isHidden = playing || !self.isVideo
        }
        return player
    }()
    private var isVideo = false
    private let metaLabel = UILabel()
    private var requestID: PHImageRequestID?
    private var currentId: String?
    private var aspect: CGFloat = 1
    private var position = 1
    private var total = 1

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
        if playButton.image == nil {
            print("[YearbookPhoto] btn_scan_video_play_large 资源缺失，视频播放按钮不显示")
        }

        metaLabel.font = Theme.Font.semibold(14)
        metaLabel.textColor = Theme.Color.textSecondary
        metaLabel.numberOfLines = 1

        contentView.addSubview(card)
        card.addSubviews(photoFrame, metaLabel)
        photoFrame.addSubview(imageView)
        photoFrame.addSubview(playerContainer)
        photoFrame.addSubview(playButton)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleVideoTap))
        photoFrame.addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutCard()
    }

    /// 白卡片在页内居中，离页边至少 23。照片在上，体积文案在照片下方。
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
        videoPlayer.layout()
        let playSide = 55.fit
        playButton.frame = CGRect(
            x: (photoW - playSide) / 2,
            y: (photoH - playSide) / 2,
            width: playSide,
            height: playSide)

        let metaX = 20.fit
        metaLabel.frame = CGRect(
            x: metaX,
            y: photoFrame.frame.maxY + 20.fit,
            width: max(cardW - metaX * 2, 0),
            height: 16.fit)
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
        onByteSize = nil
    }

    func configure(identifier: String,
                   aspect: CGFloat,
                   position: Int,
                   total: Int,
                   byteSize: Int64?) {
        let nextAspect = aspect.isFinite && aspect > 0 ? aspect : 1
        if abs(self.aspect - nextAspect) > 0.01 {
            self.aspect = nextAspect
            setNeedsLayout()
        }
        self.position = position
        self.total = total
        applyMeta(byteSize)

        let asset = AssetImageLoader.shared.asset(for: identifier)
        let video = asset?.mediaType == .video
        // 同一张已经显示出来时，不要把正在播的视频拆掉再要一次。
        if currentId == identifier, imageView.image != nil {
            isVideo = video
            if !videoPlayer.isPlaying { playButton.isHidden = !video }
            return
        }

        AssetImageLoader.shared.cancel(requestID)
        requestID = nil
        imageView.image = nil
        currentId = identifier
        isVideo = video
        playButton.isHidden = !video
        setNeedsLayout()
        // 只取视频资源，不建播放器。真正滑到这一页才开播。
        videoPlayer.load(video ? asset : nil)

        guard let asset else { return }
        let expectedId = identifier
        requestID = AssetImageLoader.shared.requestFullImage(for: asset) { [weak self] image in
            guard let self, self.currentId == expectedId else { return }
            self.imageView.image = image
        }
        guard byteSize == nil else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let bytes = CleanScanEngine.resourceByteSize(for: asset)
            DispatchQueue.main.async {
                guard let self, self.currentId == expectedId else { return }
                self.applyMeta(bytes)
                self.onByteSize?(expectedId, bytes)
            }
        }
    }

    /// 滑到这一页时自动播。资源还没到就先记着，到了再播。
    func autoPlayIfVideo() {
        guard isVideo else { return }
        videoPlayer.play()
    }

    /// 滑走或页面消失时调用：停播并释放播放器，解码器还给系统。
    func pausePlayback() {
        videoPlayer.stop()
    }

    /// 点画面切换播放 / 暂停。暂停保留进度。
    @objc private func handleVideoTap() {
        guard isVideo else { return }
        if videoPlayer.isPlaying {
            videoPlayer.pause()
        } else {
            videoPlayer.play()
        }
    }

    func updateAspect(_ aspect: CGFloat) {
        let next = aspect.isFinite && aspect > 0 ? aspect : 1
        guard abs(self.aspect - next) > 0.01 else { return }
        self.aspect = next
        setNeedsLayout()
    }

    private func applyMeta(_ bytes: Int64?) {
        let size = bytes.map { Formatters.displayByteSize($0) } ?? "—"
        metaLabel.text = "%1$@ · %2$d of %3$d".aglocalFormat(with: size, position, total)
    }
}

/// 顶栏缩略图。选中描蓝边，左下角是收藏爱心。
private final class YearbookPhotoThumbCell: UICollectionViewCell {

    static let reuseID = "YearbookPhotoThumbCell"

    private let photoView = UIImageView()
    private let heartView = UIImageView(image: UIImage(named: "ic_yearbook_heart"))
    /// 选中时的蓝边。画在白色圆角底的外面，不占照片四周的白边。
    private let selectionStroke = CALayer()
    private var identifier: String?
    private var requestID: PHImageRequestID?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        contentView.backgroundColor = UIColor.white.withAlphaComponent(0.6)
        contentView.layer.cornerRadius = 20.fit
        contentView.layer.masksToBounds = true

        photoView.contentMode = .scaleAspectFill
        photoView.clipsToBounds = true
        photoView.layer.cornerRadius = 17.fit

        heartView.contentMode = .scaleAspectFit
        heartView.isUserInteractionEnabled = false

        contentView.addSubviews(photoView, heartView)
        photoView.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(3.fit)
        }
        heartView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(8.fit)
            make.bottom.equalToSuperview().offset(-8.fit)
            make.size.equalTo(20.fit)
        }

        selectionStroke.borderColor = UIColor(hex: 0x639FFF).cgColor
        selectionStroke.borderWidth = 3.fit
        selectionStroke.isHidden = true
        layer.insertSublayer(selectionStroke, at: 0)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        clipsToBounds = false
        let line = selectionStroke.borderWidth
        selectionStroke.frame = bounds.insetBy(dx: -line, dy: -line)
        selectionStroke.cornerRadius = contentView.layer.cornerRadius + line
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        AssetImageLoader.shared.cancel(requestID)
        requestID = nil
        identifier = nil
        photoView.image = nil
    }

    func configure(identifier: String, selected: Bool) {
        setSelected(selected)
        guard self.identifier != identifier || photoView.image == nil else { return }
        self.identifier = identifier
        photoView.image = nil
        requestID = AssetImageLoader.shared.requestThumbnail(
            for: identifier,
            targetSize: CGSize(width: 66.fit, height: 66.fit)
        ) { [weak self] image in
            guard let self, self.identifier == identifier else { return }
            self.photoView.image = image
        }
    }

    func setSelected(_ selected: Bool) {
        selectionStroke.isHidden = !selected
        setNeedsLayout()
    }
}
