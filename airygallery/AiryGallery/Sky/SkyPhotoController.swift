//
//  SkyPhotoController.swift
//  AiryGallery
//
//  天空清理里点开的照片页（对齐 Figma 840:8886）。
//  中间白卡片跟清理详情一样：整张卡片横滑，并按照片宽高比缩放。
//  删除走现有确认流程，保留则看下一张。
//

import UIKit
import Photos
import SnapKit
import SwifterKnife

final class SkyPhotoController: UIViewController {

    var onLibraryChange: (() -> Void)?

    private var identifiers: [String]
    private var index: Int
    private let titleText: String

    private let titleLabel = UILabel()
    private var pageCollection: UICollectionView!
    private var thumbs: UICollectionView!
    private var actionRow: UIStackView!
    private var lastPageBounds: CGSize = .zero
    private var didAlignPageToCurrentIndex = false
    /// 宽 / 高。先用像素，再用小图方向校正。
    private var aspectRatios: [CGFloat] = []
    private var byteSizes: [String: Int64] = [:]
    private let aspectManager = PHImageManager()
    /// 正在改收藏的资源，避免连点打出两次请求。
    private var favoriteInFlight: Set<String> = []
    /// 正在取原图并进入涂鸦，避免连点推两页。
    private var isOpeningDraw = false

    init(titleText: String, identifiers: [String], startIndex: Int) {
        self.titleText = titleText
        self.identifiers = identifiers
        let last = max(identifiers.count - 1, 0)
        self.index = min(max(startIndex, 0), last)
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
        DispatchQueue.main.async { [weak self] in
            self?.alignPageAndThumbToCurrentIndex(animated: false)
            self?.playVisibleVideoIfNeeded()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Statistics.trackSkyDetailShow()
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

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        pauseAllVisibleVideos()
    }

    private func setupBackground() {
        view.backgroundColor = Theme.Color.background
        let background = UIImageView(image: UIImage(named: "bg_clean"))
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
        // 格子上下留出蓝边的位置。选中描边画在白底外面，不能被条的边缘切掉。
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
        collection.register(SkyPhotoThumbCell.self, forCellWithReuseIdentifier: SkyPhotoThumbCell.reuseID)
        thumbs = collection
        view.addSubview(collection)
        collection.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.top.equalTo(view.safeAreaLayoutGuide).offset((44 + 12).fit)
            make.height.equalTo(92.fit)
        }
    }

    private func setupActions() {
        let delete = UIButton(type: .custom)
        delete.setTitle("Delete".aglocal, for: .normal)
        delete.setTitleColor(.white, for: .normal)
        delete.titleLabel?.font = Theme.Font.bold(16)
        if let image = UIImage(named: "btn_delete")?.resizableImage(
            withCapInsets: UIEdgeInsets(top: 20, left: 36, bottom: 20, right: 36),
            resizingMode: .stretch) {
            delete.setBackgroundImage(image, for: .normal)
        } else {
            delete.backgroundColor = UIColor(hex: 0xFF7599)
            delete.layer.cornerRadius = 24.fit
            print("[SkyPhoto] btn_delete 资源缺失，删除按钮改用纯色")
        }
        delete.addTarget(self, action: #selector(deletePhoto), for: .touchUpInside)

        let keep = UIButton(type: .custom)
        keep.setTitle("Keep".aglocal, for: .normal)
        keep.setTitleColor(.white, for: .normal)
        keep.titleLabel?.font = Theme.Font.bold(16)
        // 切图是 165×48 的胶囊，左右圆角各约 24。只拉伸中间，避免两端被拉扁。
        if let image = UIImage(named: "btn_keep")?.resizableImage(
            withCapInsets: UIEdgeInsets(top: 20, left: 36, bottom: 20, right: 36),
            resizingMode: .stretch) {
            keep.setBackgroundImage(image, for: .normal)
        } else {
            keep.backgroundColor = Theme.Color.accent
            keep.layer.cornerRadius = 24.fit
            print("[SkyPhoto] btn_keep 资源缺失，保留按钮改用纯色")
        }
        keep.addTarget(self, action: #selector(keepPhoto), for: .touchUpInside)

        let row = UIStackView(arrangedSubviews: [delete, keep])
        row.axis = .horizontal
        row.spacing = 12.fit
        row.distribution = .fillEqually
        view.addSubview(row)
        row.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.bottom.equalTo(view.safeAreaLayoutGuide).offset(-8.fit)
            make.height.equalTo(48.fit)
        }
        actionRow = row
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
        collection.alwaysBounceVertical = false
        collection.dataSource = self
        collection.delegate = self
        collection.register(SkyPhotoPage.self, forCellWithReuseIdentifier: SkyPhotoPage.reuseID)
        pageCollection = collection
        view.addSubview(collection)
        collection.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.equalTo(thumbs.snp.bottom)
            make.bottom.equalTo(actionRow.snp.top).offset(-16.fit)
        }
        view.bringSubviewToFront(actionRow)
    }

    private func alignPageAndThumbToCurrentIndex(animated: Bool) {
        syncPageOffsetToCurrentIndex(animated: animated)
        guard thumbs.numberOfItems(inSection: 0) > index else { return }
        thumbs.scrollToItem(
            at: IndexPath(item: index, section: 0),
            at: .centeredHorizontally,
            animated: animated)
        if pageCollection.bounds.width > 0 {
            didAlignPageToCurrentIndex = true
        }
    }

    private func syncPageOffsetToCurrentIndex(animated: Bool) {
        guard identifiers.indices.contains(index) else { return }
        guard pageCollection.bounds.width > 0 else { return }
        let target = CGPoint(x: pageCollection.pageOffsetX(forItem: index), y: 0)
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
                for (offset, id) in self.identifiers.enumerated() {
                    guard let ratio = map[id], self.aspectRatios.indices.contains(offset) else { continue }
                    guard abs(ratio - self.aspectRatios[offset]) > 0.02 else { continue }
                    self.aspectRatios[offset] = ratio
                    changed = true
                }
                guard changed else { return }
                for cell in self.pageCollection.visibleCells {
                    guard let page = cell as? SkyPhotoPage,
                          let item = self.pageCollection.indexPath(for: cell)?.item,
                          self.aspectRatios.indices.contains(item) else { continue }
                    page.updateAspect(self.aspectRatios[item])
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

    private func aspectRatio(at item: Int) -> CGFloat {
        guard aspectRatios.indices.contains(item) else { return 1 }
        let ratio = aspectRatios[item]
        return ratio.isFinite && ratio > 0 ? ratio : 1
    }

    private func pageIndexFromOffset() -> Int {
        pageCollection.pageItemNearestCenter(count: identifiers.count)
    }

    private func jumpToPage(_ item: Int, animated: Bool) {
        guard identifiers.indices.contains(item), item != index else { return }
        pauseAllVisibleVideos()
        index = item
        syncPageOffsetToCurrentIndex(animated: animated)
        applyThumbSelection()
        guard thumbs.numberOfItems(inSection: 0) > index else { return }
        thumbs.scrollToItem(
            at: IndexPath(item: index, section: 0),
            at: .centeredHorizontally,
            animated: animated)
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
        for cell in thumbs.visibleCells {
            guard let thumb = cell as? SkyPhotoThumbCell,
                  let indexPath = thumbs.indexPath(for: cell) else { continue }
            thumb.setSelected(indexPath.item == index)
        }
    }

    private func pageCell(for identifier: String) -> SkyPhotoPage? {
        for cell in pageCollection.visibleCells {
            guard let page = cell as? SkyPhotoPage, page.currentIdentifier == identifier else { continue }
            return page
        }
        return nil
    }

    /// 从当天名单拿掉一张。删的是当前张时，停在原位置，下一张补上来。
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
        if index > removed {
            index -= 1
        }
        index = min(index, identifiers.count - 1)
        pageCollection.reloadData()
        thumbs.reloadData()
        pageCollection.layoutIfNeeded()
        alignPageAndThumbToCurrentIndex(animated: false)
        playVisibleVideoIfNeeded()
    }

    @objc private func goBack() {
        navigationController?.popViewController(animated: true)
    }

    @objc private func keepPhoto() {
        Statistics.trackSkyDetailClick(.keep)
        if index + 1 < identifiers.count {
            jumpToPage(index + 1, animated: true)
        } else {
            goBack()
        }
    }

    @objc private func deletePhoto() {
        guard identifiers.indices.contains(index) else { return }
        Statistics.trackSkyDetailClick(.delete)
        let identifier = identifiers[index]
        let cached = byteSizes[identifier]
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject
            let bytes = cached ?? asset.map { CleanScanEngine.resourceByteSize(for: $0) } ?? 0
            let isVideo = asset?.mediaType == .video
            DispatchQueue.main.async {
                guard let self, self.identifiers.contains(identifier) else { return }
                CleanDeletion.start(
                    from: self,
                    identifiers: [identifier],
                    estimatedBytes: bytes,
                    unitName: (isVideo ? "videos" : "photos").aglocal,
                    isVideo: isVideo,
                    reportsSkyDetailCleanup: true,
                    subscribeScene: .clean
                ) { [weak self] _, _ in
                    self?.removeIdentifier(identifier)
                }
            }
        }
    }

    private func toggleFavorite(_ identifier: String) {
        guard !favoriteInFlight.contains(identifier) else { return }
        
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else {
            showToast("Nothing to delete. Please try again.".aglocal)
            return
        }
        let next = !asset.isFavorite
        // 取消收藏先确认。加入收藏仍然直接写入。
        guard next else {
            confirmUnfavorite(isVideo: asset.mediaType == .video) { [weak self] in
                self?.applyFavoriteChange(identifier: identifier, next: false)
            }
            return
        }
        Statistics.trackSkyDetailClick(.favorite)
        applyFavoriteChange(identifier: identifier, next: true)
    }

    /// 弹窗点确定后才改系统收藏。弹窗已经在显示时不再叠一层。
    private func confirmUnfavorite(isVideo: Bool, onConfirm: @escaping () -> Void) {
        guard presentedViewController == nil else { return }
        let dialog = UnfavoriteConfirmController(isVideo: isVideo)
        dialog.onConfirm = onConfirm
        present(dialog, animated: false)
    }

    private func applyFavoriteChange(identifier: String, next: Bool) {
        guard !favoriteInFlight.contains(identifier) else { return }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else {
            showToast("Nothing to delete. Please try again.".aglocal)
            print("[SkyPhoto] 收藏失败，资源已经不在相册里: \(identifier)")
            return
        }
        favoriteInFlight.insert(identifier)
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest(for: asset).isFavorite = next
        }) { [weak self] success, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.favoriteInFlight.remove(identifier)
                guard success else {
                    let message = error?.localizedDescription ?? "Nothing to delete. Please try again.".aglocal
                    self.showToast(message)
                    print("[SkyPhoto] 修改收藏失败: \(message)")
                    return
                }
                self.pageCell(for: identifier)?.setFavorite(next)
                NotificationCenter.default.post(name: .assetFavoriteDidChange, object: nil)
                self.onLibraryChange?()
            }
        }
    }

    private func editPhoto(_ identifier: String) {
        guard !isOpeningDraw else { return }
        Statistics.trackSkyDetailClick(.edit)
        isOpeningDraw = true
        AssetImageLoader.shared.requestOriginalImage(for: identifier) { [weak self] image in
            guard let self else { return }
            self.isOpeningDraw = false
            guard let image else {
                self.showToast("Couldn't load the photo. Please try again.".aglocal)
                print("[SkyPhoto] 进入涂鸦失败，原图没有取到: \(identifier)")
                return
            }
            let editor = DrawEditorController(image: image, editEntrance: .detail)
            self.navigationController?.pushViewController(editor, animated: true)
        }
    }
}

extension SkyPhotoController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        identifiers.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        if collectionView === thumbs {
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: SkyPhotoThumbCell.reuseID, for: indexPath) as! SkyPhotoThumbCell
            cell.configure(
                identifier: identifiers[indexPath.item],
                selected: indexPath.item == index)
            return cell
        }
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: SkyPhotoPage.reuseID, for: indexPath) as! SkyPhotoPage
        let identifier = identifiers[indexPath.item]
        let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject
        cell.configure(
            identifier: identifier,
            aspect: aspectRatio(at: indexPath.item),
            position: indexPath.item + 1,
            total: identifiers.count,
            byteSize: byteSizes[identifier],
            isFavorite: asset?.isFavorite == true)
        cell.onByteSize = { [weak self] id, bytes in
            self?.byteSizes[id] = bytes
        }
        cell.onFavorite = { [weak self] id in
            self?.toggleFavorite(id)
        }
        cell.onEdit = { [weak self] id in
            self?.editPhoto(id)
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        if collectionView === thumbs {
            return CGSize(width: 72.fit, height: 72.fit)
        }
        return collectionView.bounds.size
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard collectionView === thumbs else { return }
        jumpToPage(indexPath.item, animated: true)
    }

    func collectionView(_ collectionView: UICollectionView,
                        willDisplay cell: UICollectionViewCell,
                        forItemAt indexPath: IndexPath) {
        guard collectionView === pageCollection,
              indexPath.item == index,
              let page = cell as? SkyPhotoPage else { return }
        page.autoPlayIfVideo()
    }

    func collectionView(_ collectionView: UICollectionView,
                        didEndDisplaying cell: UICollectionViewCell,
                        forItemAt indexPath: IndexPath) {
        guard collectionView === pageCollection else { return }
        (cell as? SkyPhotoPage)?.pausePlayback()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView === pageCollection else { return }
        let page = pageIndexFromOffset()
        if page != index {
            index = page
            Statistics.trackSkyDetailSwipe()
        }
        applyThumbSelection()
        playVisibleVideoIfNeeded()
        guard thumbs.numberOfItems(inSection: 0) > index else { return }
        thumbs.scrollToItem(
            at: IndexPath(item: index, section: 0),
            at: .centeredHorizontally,
            animated: true)
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        guard scrollView === pageCollection else { return }
        applyThumbSelection()
        playVisibleVideoIfNeeded()
    }

    /// 只播当前这一页。旁边预取出来的视频 cell 停掉。
    private func playVisibleVideoIfNeeded() {
        let path = IndexPath(item: index, section: 0)
        guard let page = pageCollection.cellForItem(at: path) as? SkyPhotoPage else { return }
        page.autoPlayIfVideo()
    }

    private func pauseAllVisibleVideos() {
        for cell in pageCollection.visibleCells {
            (cell as? SkyPhotoPage)?.pausePlayback()
        }
    }
}

/// 一页一张白卡片。照片、体积和收藏、编辑一起横滑，卡片按宽高比居中。
private final class SkyPhotoPage: UICollectionViewCell {

    static let reuseID = "SkyPhotoPage"

    var onByteSize: ((String, Int64) -> Void)?
    var onFavorite: ((String) -> Void)?
    var onEdit: ((String) -> Void)?
    var displayedImage: UIImage? { imageView.image }
    private(set) var currentIdentifier: String?

    private let card = UIView()
    private let photoFrame = UIView()
    private let imageView = UIImageView()
    private let playerContainer = UIView()
    private let playButton = UIImageView(image: UIImage(named: "btn_scan_video_play_large"))
    /// 视频的请求、播放器创建和释放都交给它。播放时隐藏中间的播放按钮。
    private lazy var videoPlayer: AssetVideoPlayer = {
        let player = AssetVideoPlayer(container: playerContainer, logTag: "SkyPhoto")
        player.onPlayingChanged = { [weak self] playing in
            guard let self else { return }
            self.playButton.isHidden = playing || !self.isVideo
        }
        return player
    }()
    private var isVideo = false
    /// 叠在照片上的 Vision 标签。只有调试开关打开时才显示。
    private let visionBadge = UIView()
    private let visionLabel = UILabel()
    private let metaLabel = UILabel()
    private let favoriteButton = UIButton(type: .custom)
    private let favoriteIcon = UIImageView()
    private let editButton = UIButton(type: .custom)
    private var requestID: PHImageRequestID?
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
            print("[SkyPhoto] btn_scan_video_play_large 资源缺失，视频播放按钮不显示")
        }

        metaLabel.font = Theme.Font.semibold(14)
        metaLabel.textColor = Theme.Color.textSecondary
        metaLabel.numberOfLines = 1

        favoriteIcon.contentMode = .scaleAspectFit
        favoriteIcon.isUserInteractionEnabled = false
        favoriteButton.addSubview(favoriteIcon)
        favoriteIcon.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(24.fit)
        }
        favoriteButton.addTarget(self, action: #selector(tapFavorite), for: .touchUpInside)

        let editIcon = UIImageView(image: UIImage(named: "ic_secondary_edit"))
        editIcon.contentMode = .scaleAspectFit
        editIcon.isUserInteractionEnabled = false
        if editIcon.image == nil {
            print("[SkyPhoto] ic_secondary_edit 资源缺失")
        }
        editButton.addSubview(editIcon)
        editIcon.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(24.fit)
        }
        editButton.accessibilityLabel = "Edit".aglocal
        editButton.addTarget(self, action: #selector(tapEdit), for: .touchUpInside)

        contentView.addSubview(card)
        card.addSubviews(photoFrame, metaLabel, favoriteButton, editButton)
        visionBadge.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        visionBadge.layer.cornerRadius = 8.fit
        visionBadge.clipsToBounds = true
        visionBadge.isUserInteractionEnabled = false
        visionBadge.isHidden = true

        visionLabel.font = Theme.Font.medium(12)
        visionLabel.textColor = .white
        visionLabel.numberOfLines = 0

        photoFrame.addSubview(imageView)
        photoFrame.addSubview(playerContainer)
        photoFrame.addSubview(playButton)
        photoFrame.addSubview(visionBadge)
        visionBadge.addSubview(visionLabel)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleVideoTap))
        photoFrame.addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutCard()
    }

    /// 白卡片在页内居中，离页边至少 23。照片在上，体积和收藏、编辑在照片下方。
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
        layoutVisionBadge(photoWidth: photoW, photoHeight: photoH)

        let tool = 36.fit
        let iconGap = 8.fit
        let trailing = 8.fit
        let toolsY = photoFrame.frame.maxY + 14.fit
        let editX = cardW - trailing - tool
        // 视频没有涂鸦。收藏贴到原来涂鸦的位置，避免右下角空一格。
        let favoriteX = isVideo ? editX : editX - iconGap - tool
        editButton.isHidden = isVideo
        editButton.isUserInteractionEnabled = !isVideo
        editButton.frame = CGRect(x: editX, y: toolsY, width: tool, height: tool)
        favoriteButton.frame = CGRect(x: favoriteX, y: toolsY, width: tool, height: tool)

        let metaX = 20.fit
        let metaW = favoriteButton.frame.minX - 8.fit - metaX
        metaLabel.frame = CGRect(
            x: metaX,
            y: toolsY + (tool - 16.fit) / 2,
            width: max(metaW, 0),
            height: 16.fit)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        videoPlayer.reset()
        AssetImageLoader.shared.cancel(requestID)
        requestID = nil
        imageView.image = nil
        visionLabel.text = nil
        visionBadge.isHidden = true
        currentIdentifier = nil
        isVideo = false
        editButton.isHidden = false
        editButton.isUserInteractionEnabled = true
        playButton.isHidden = true
        onByteSize = nil
        onFavorite = nil
        onEdit = nil
    }

    func configure(identifier: String,
                   aspect: CGFloat,
                   position: Int,
                   total: Int,
                   byteSize: Int64?,
                   isFavorite: Bool) {
        let nextAspect = aspect.isFinite && aspect > 0 ? aspect : 1
        if abs(self.aspect - nextAspect) > 0.01 {
            self.aspect = nextAspect
            setNeedsLayout()
        }
        self.position = position
        self.total = total
        setFavorite(isFavorite)
        applyMeta(byteSize)
        applyVisionLabels(for: identifier)

        let asset = AssetImageLoader.shared.asset(for: identifier)
        let video = asset?.mediaType == .video
        // 同一张已经显示出来时，不要把正在播的视频拆掉再要一次。
        if currentIdentifier == identifier, imageView.image != nil {
            isVideo = video
            if !videoPlayer.isPlaying { playButton.isHidden = !video }
            if editButton.isHidden != video { setNeedsLayout() }
            return
        }

        AssetImageLoader.shared.cancel(requestID)
        requestID = nil
        imageView.image = nil
        currentIdentifier = identifier
        isVideo = video
        playButton.isHidden = !video
        setNeedsLayout()
        // 只取视频资源，不建播放器。真正滑到这一页才开播。
        videoPlayer.load(video ? asset : nil)

        guard let asset else { return }
        let expectedId = identifier
        requestID = AssetImageLoader.shared.requestFullImage(for: asset) { [weak self] image in
            guard let self, self.currentIdentifier == expectedId else { return }
            self.imageView.image = image
        }
        guard byteSize == nil else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let bytes = CleanScanEngine.resourceByteSize(for: asset)
            DispatchQueue.main.async {
                guard let self, self.currentIdentifier == expectedId else { return }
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

    func setFavorite(_ isFavorite: Bool) {
        let name = isFavorite ? "ic_secondary_favourite" : "ic_secondary_favourite_inactive"
        favoriteIcon.image = UIImage(named: name)
        favoriteButton.accessibilityLabel = isFavorite ? "Remove".aglocal : "Keep".aglocal
    }

    /// 调试开关打开时，把这张照片命中的 Vision identifier 叠在画面左上角。
    /// 没有标签时显示横线，方便确认是开关开了但缓存里没有标签。
    private func applyVisionLabels(for identifier: String) {
        guard DebugFlags.showVisionLabels else {
            visionBadge.isHidden = true
            visionLabel.text = nil
            return
        }
        let labels = SkyScanEngine.shared.labels(for: identifier)
        visionLabel.text = labels.isEmpty ? "—" : labels.joined(separator: "\n")
        visionBadge.isHidden = false
        setNeedsLayout()
    }

    private func layoutVisionBadge(photoWidth: CGFloat, photoHeight: CGFloat) {
        guard !visionBadge.isHidden else { return }
        let inset = 10.fit
        let pad = 8.fit
        let maxTextWidth = max(photoWidth - inset * 2 - pad * 2, 1)
        let textSize = visionLabel.sizeThatFits(CGSize(width: maxTextWidth, height: photoHeight * 0.5))
        let badgeWidth = min(photoWidth - inset * 2, textSize.width + pad * 2)
        let badgeHeight = min(photoHeight - inset * 2, textSize.height + pad * 2)
        visionBadge.frame = CGRect(x: inset, y: inset, width: max(badgeWidth, 0), height: max(badgeHeight, 0))
        visionLabel.frame = CGRect(x: pad, y: pad, width: max(badgeWidth - pad * 2, 0), height: max(badgeHeight - pad * 2, 0))
    }

    private func applyMeta(_ bytes: Int64?) {
        let size = bytes.map { Formatters.displayByteSize($0) } ?? "—"
        metaLabel.text = "%1$@ · %2$d of %3$d".aglocalFormat(with: size, position, total)
    }

    @objc private func tapFavorite() {
        guard let currentIdentifier else { return }
        onFavorite?(currentIdentifier)
    }

    @objc private func tapEdit() {
        guard !isVideo, let currentIdentifier else { return }
        onEdit?(currentIdentifier)
    }
}

private final class SkyPhotoThumbCell: UICollectionViewCell {

    static let reuseID = "SkyPhotoThumbCell"

    private let photoView = UIImageView()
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
        contentView.addSubview(photoView)

        selectionStroke.borderColor = UIColor(hex: 0x639FFF).cgColor
        selectionStroke.borderWidth = 3.fit
        selectionStroke.isHidden = true
        layer.insertSublayer(selectionStroke, at: 0)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        clipsToBounds = false
        photoView.frame = contentView.bounds.insetBy(dx: 3.fit, dy: 3.fit)
        let line = selectionStroke.borderWidth
        selectionStroke.frame = bounds.insetBy(dx: -line, dy: -line)
        selectionStroke.cornerRadius = contentView.layer.cornerRadius + line
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        if let requestID {
            AssetImageLoader.shared.cancel(requestID)
            self.requestID = nil
        }
        identifier = nil
        photoView.image = nil
    }

    func configure(identifier: String, selected: Bool) {
        setSelected(selected)
        if self.identifier == identifier, photoView.image != nil { return }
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
