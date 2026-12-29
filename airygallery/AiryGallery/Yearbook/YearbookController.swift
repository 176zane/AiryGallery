//
//  YearbookController.swift
//  AiryGallery
//
//  年鉴一级页（对齐 Figma 753:5559 / 753:5632）。
//  只展示天空扫描已经分好类、并且当前仍是系统收藏的照片。
//  内容区按分类左右翻页。滑停后，上面的分类标签才跟着点亮。
//  这一年还没扫到，或这一类没有收藏时，这一页显示默认空状态。
//

import UIKit
import Photos
import SnapKit
import SwifterKnife

/// 年鉴里一张收藏。日期只用于格子下方的文案，排序在装进数组之前完成。
private struct YearbookPhoto {
    let identifier: String
    /// 后台查好的 PHAsset。格子直接拿它取缩略图，主线程不用再逐张查相册。
    let asset: PHAsset
    let monthDay: String
    let isVideo: Bool
}

final class YearbookController: UIViewController {

    private let kinds = SkyKind.allCases
    /// 和天空页共用扫描引擎里的年份，两边改的是同一年。
    private var year: Int { SkyScanEngine.shared.year }
    private var selectedKind = SkyKind.riseSet
    /// 每个分类一页。没回来的分类先空着，避免把「还在查」画成「没有收藏」。
    private var pages: [SkyKind: [YearbookPhoto]] = [:]
    private var loadedKinds = Set<SkyKind>()
    /// 年份变了就整表重查。旧请求回来时对不上这次，直接丢掉。
    private var reloadGeneration = 0
    private var loadedYear: Int?
    /// 名单可能过期了。只有它为 true 或年份变了，切回年鉴时才重查，平时直接用上次的结果。
    private var needsReload = true
    /// 翻页格子的尺寸。高度也会变：iPhone 7 上系统底栏先把页面压矮，随后才铺满，不更新的话格子比屏幕矮，照片被裁。
    private var pagerSize: CGSize = .zero
    /// 点标签触发的翻页目标。动画被系统打断时，不能按当前偏移把标签打回第一页。
    private var pagerTargetIndex: Int?

    private let titleLabel = UILabel()
    private let yearButton = UIControl()
    private let yearLabel = UILabel()
    private let settingsView = UIImageView(image: UIImage(named: "ic_settings"))
    /// 设置按钮左侧的订阅入口。已订阅时这一行会把它收起。
    private let subscribeButton = SubscribeEntryButton()
    private var headerActions: UIStackView?
    private var filters: UICollectionView!
    private var pager: UICollectionView!

    override func viewDidLoad() {
        super.viewDidLoad()
        setupBackground()
        setupHeader()
        setupFilters()
        setupPager()
        NotificationCenter.default.addObserver(
            self, selector: #selector(onScanUpdate),
            name: .skyScanDidUpdate, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(markNeedsReload),
            name: .assetFavoriteDidChange, object: nil)
        // 用户可能在系统相册里改了收藏。回到前台后下次出现时重查。
        NotificationCenter.default.addObserver(
            self, selector: #selector(markNeedsReload),
            name: UIApplication.willEnterForegroundNotification, object: nil)
        reload()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
        subscribeButton.refresh()
        // 天空页可能刚改过年份，回来时标题和名单都跟引擎对齐。
        // 年份变了要马上清掉旧年的照片，不能先露出上一年的内容。
        applyYearTitle()
        if loadedYear != year {
            reload()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Statistics.trackHomeShow(.yearbook)
        Statistics.trackYearbookShow(selectedKind)
        guard needsReload else { return }
        // 等切过来的这一帧画完再查，避免和切 tab 抢主线程。
        DispatchQueue.main.async { [weak self] in
            guard let self, self.needsReload else { return }
            self.reload()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // 标签条要压在翻页容器上面。页宽和屏幕差一点时，容器会盖住胶囊，点下去没有反应。
        // 已经在最前就不要反复挪，否则每次布局都会再触发一次布局。
        if view.subviews.last !== headerActions {
            view.bringSubviewToFront(filters)
            view.bringSubviewToFront(titleLabel)
            view.bringSubviewToFront(yearButton)
            if let headerActions {
                view.bringSubviewToFront(headerActions)
            }
        }
        let size = pager.bounds.size
        guard size.width > 1, size.height > 1 else { return }
        let widthChanged = abs(size.width - pagerSize.width) > 0.5
        let heightChanged = abs(size.height - pagerSize.height) > 0.5
        guard widthChanged || heightChanged else { return }
        pagerSize = size
        pager.collectionViewLayout.invalidateLayout()
        pager.layoutIfNeeded()
        // 手指还在拖时不要把页拉回去。
        guard !pager.isDragging, !pager.isDecelerating else { return }
        alignPager(animated: false)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setupBackground() {
        view.backgroundColor = Theme.Color.background
        let background = UIImageView(image: UIImage(named: "bg_yearbook"))
        if background.image == nil {
            print("[Yearbook] bg_yearbook 资源缺失，页面只剩底色")
        }
        background.contentMode = .scaleAspectFill
        background.clipsToBounds = true
        view.addSubview(background)
        background.snp.makeConstraints { $0.edges.equalToSuperview() }
    }

    private func setupHeader() {
        titleLabel.text = "My Year book".aglocal
        titleLabel.font = Theme.Font.bold(28)
        titleLabel.textColor = Theme.Color.textPrimary
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7

        yearLabel.font = Theme.Font.bold(12)
        yearLabel.textColor = Theme.Color.textPrimary.withAlphaComponent(0.7)
        let chevron = UIImageView(image: UIImage(named: "ic_year_select"))
        chevron.contentMode = .scaleAspectFit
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
        applyYearTitle()

        settingsView.contentMode = .scaleAspectFit
        settingsView.isUserInteractionEnabled = true
        settingsView.accessibilityLabel = "Settings".aglocal
        settingsView.addGestureRecognizer(
            UITapGestureRecognizer(target: self, action: #selector(openSettings)))
        let headerActions = subscribeButton.placed(before: settingsView)
        self.headerActions = headerActions

        view.addSubviews(titleLabel, yearButton, headerActions)
        titleLabel.snp.makeConstraints { make in
            make.leading.equalTo(view.safeAreaLayoutGuide).offset(28.fit)
            // 三个一级页标题都距安全区顶 8pt。这里不在滚动内容里，直接钉在安全区上。
            make.top.equalTo(view.safeAreaLayoutGuide).offset(8.fit)
        }
        yearButton.snp.makeConstraints { make in
            make.leading.equalTo(titleLabel.snp.trailing).offset(8.fit)
            make.centerY.equalTo(titleLabel).offset(2.fit)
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
    }

    private func setupFilters() {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 12.fit
        layout.minimumInteritemSpacing = 12.fit
        layout.itemSize = CGSize(width: 106.fit, height: 36.fit)
        let collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        collection.clipsToBounds = false
        collection.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 24.fit)
        collection.dataSource = self
        collection.delegate = self
        collection.register(YearbookFilterCell.self, forCellWithReuseIdentifier: YearbookFilterCell.reuseID)
        filters = collection
        view.addSubview(collection)
        collection.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview()
            make.top.equalTo(titleLabel.snp.bottom).offset(24.fit)
            make.height.equalTo(36.fit)
        }
    }

    /// 一页一个分类，页宽等于内容区宽度，才能按页停下。
    private func setupPager() {
        let collection = UICollectionView(frame: .zero, collectionViewLayout: YearbookPagerLayout())
        collection.backgroundColor = .clear
        // 系统分页的减速率是 fast。自己算落点会用普通减速，松手后要滑很久才停。
        collection.isPagingEnabled = true
        collection.decelerationRate = .fast
        collection.showsHorizontalScrollIndicator = false
        collection.showsVerticalScrollIndicator = false
        collection.alwaysBounceHorizontal = true
        collection.isDirectionalLockEnabled = true
        collection.allowsSelection = false
        collection.contentInsetAdjustmentBehavior = .never
        collection.insetsLayoutMarginsFromSafeArea = false
        collection.dataSource = self
        collection.delegate = self
        collection.register(YearbookPageCell.self, forCellWithReuseIdentifier: YearbookPageCell.reuseID)
        pager = collection
        view.addSubview(collection)
        collection.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.top.equalTo(titleLabel.snp.bottom).offset(84.fit)
        }
    }

    private func applyYearTitle() {
        yearLabel.text = "in %d".aglocalFormat(with: year)
    }

    /// 六个分类一起查，翻页时旁边那页已经有数据。
    /// 先把六类的 id 收齐，再合成一次相册查询：同一张照片可能在好几类里，只查一遍。
    private func reload() {
        needsReload = false
        let year = self.year
        if loadedYear != year {
            loadedYear = year
            pages = [:]
            loadedKinds = []
            pager.reloadData()
            // reloadData 会回到第一页。年份变了也停在用户正在看的分类上。
            alignPager(animated: false)
        }
        reloadGeneration += 1
        let generation = reloadGeneration
        let group = DispatchGroup()
        var idsByKind: [SkyKind: [String]] = [:]
        for kind in kinds {
            group.enter()
            // 回调都在主线程，直接写字典不会并发。
            SkyScanEngine.shared.skyIdentifiers(year: year, kind: kind) { ids in
                idsByKind[kind] = ids
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            guard let self, generation == self.reloadGeneration, year == self.year else { return }
            self.keepFavorites(idsByKind, generation: generation, year: year)
        }
    }

    private func keepFavorites(_ idsByKind: [SkyKind: [String]], generation: Int, year: Int) {
        let kinds = self.kinds
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "MM.dd"
            var seen = Set<String>()
            var unique: [String] = []
            for kind in kinds {
                for id in idsByKind[kind] ?? [] where seen.insert(id).inserted {
                    unique.append(id)
                }
            }
            var favorites: [String: (asset: PHAsset, date: Date)] = [:]
            if !unique.isEmpty {
                let fetched = PHAsset.fetchAssets(withLocalIdentifiers: unique, options: nil)
                fetched.enumerateObjects { asset, _, _ in
                    guard asset.isFavorite, let date = asset.creationDate else { return }
                    favorites[asset.localIdentifier] = (asset, date)
                }
            }
            var result: [SkyKind: [YearbookPhoto]] = [:]
            for kind in kinds {
                // 扫描会把后发现的照片插到队首，不能当时间顺序。这里按拍摄时间从早到晚排。
                result[kind] = (idsByKind[kind] ?? [])
                    .compactMap { id -> (String, PHAsset, Date)? in
                        guard let hit = favorites[id] else { return nil }
                        return (id, hit.asset, hit.date)
                    }
                    .sorted { lhs, rhs in
                        if lhs.2 != rhs.2 { return lhs.2 < rhs.2 }
                        return lhs.0 < rhs.0
                    }
                    .map { id, asset, date in
                        YearbookPhoto(
                            identifier: id,
                            asset: asset,
                            monthDay: formatter.string(from: date),
                            isVideo: asset.mediaType == .video)
                    }
            }
            DispatchQueue.main.async {
                guard let self, generation == self.reloadGeneration, year == self.year else { return }
                for kind in kinds {
                    self.publish(kind: kind, photos: result[kind] ?? [])
                }
            }
        }
    }

    /// 只刷新已经出现的那一页。翻页容器本身不 reload，避免滑到一半被拉回去。
    private func publish(kind: SkyKind, photos: [YearbookPhoto]) {
        let previous = pages[kind] ?? []
        let alreadyLoaded = loadedKinds.contains(kind)
        let same = alreadyLoaded
            && previous.map(\.identifier) == photos.map(\.identifier)
            && previous.map(\.monthDay) == photos.map(\.monthDay)
            && previous.map(\.isVideo) == photos.map(\.isVideo)
        pages[kind] = photos
        loadedKinds.insert(kind)
        guard !same, let index = kinds.firstIndex(of: kind) else { return }
        let path = IndexPath(item: index, section: 0)
        guard let cell = pager.cellForItem(at: path) as? YearbookPageCell else { return }
        cell.apply(photos: photos, showsEmpty: photos.isEmpty)
    }

    /// 点标签立刻点亮，并翻到那一页。滑动手势要等页面停住再点亮。
    private func selectKind(_ kind: SkyKind, scrollPager: Bool) {
        guard kinds.contains(kind) else { return }
        let changed = kind != selectedKind
        selectedKind = kind
        if changed {
            Statistics.trackYearbookTypeSwitch(kind)
            refreshVisibleFilters()
            revealSelectedFilter()
        }
        guard scrollPager else { return }
        alignPager(animated: true)
    }

    private func alignPager(animated: Bool) {
        guard let index = kinds.firstIndex(of: selectedKind) else { return }
        let width = pager.bounds.width
        guard width > 1, pager.numberOfItems(inSection: 0) > index else { return }
        let offset = CGPoint(x: CGFloat(index) * width, y: 0)
        guard abs(pager.contentOffset.x - offset.x) > 0.5 else {
            pagerTargetIndex = nil
            return
        }
        pagerTargetIndex = index
        pager.setContentOffset(offset, animated: animated)
        if !animated {
            pagerTargetIndex = nil
        }
    }

    private func refreshVisibleFilters() {
        for path in filters.indexPathsForVisibleItems {
            guard let cell = filters.cellForItem(at: path) as? YearbookFilterCell,
                  kinds.indices.contains(path.item) else { continue }
            let kind = kinds[path.item]
            cell.configure(title: kind.title, selected: kind == selectedKind)
        }
    }

    /// 选中的标签如果在屏幕外，把它滚进标签条。头尾贴边，中间的居中。
    private func revealSelectedFilter() {
        guard let index = kinds.firstIndex(of: selectedKind) else { return }
        let position: UICollectionView.ScrollPosition
        if index == 0 {
            position = .left
        } else if index == kinds.count - 1 {
            position = .right
        } else {
            position = .centeredHorizontally
        }
        filters.scrollToItem(at: IndexPath(item: index, section: 0), at: position, animated: true)
    }

    /// 按页宽算出停住的分类。拖到一半松手弹回去时，算出来的还是原来那一页。
    private func settlePager() {
        // 点标签的翻页还没落地，这时的偏移经常还在第一页，不能拿来改选中项。
        guard pagerTargetIndex == nil else { return }
        let width = pager.bounds.width
        guard width > 1 else { return }
        let index = Int((pager.contentOffset.x + width * 0.5) / width)
        guard kinds.indices.contains(index) else {
            print("[Yearbook] 翻页停在了无效下标 \(index)，标签保持 \(selectedKind.title)")
            return
        }
        selectKind(kinds[index], scrollPager: false)
    }

    /// 点标签的动画结束。偏移没落到目标页就再对齐一次，避免标签和内容各算各的。
    private func finishProgrammaticPage() {
        guard let index = pagerTargetIndex, kinds.indices.contains(index) else { return }
        pagerTargetIndex = nil
        let width = pager.bounds.width
        guard width > 1 else { return }
        let expected = CGFloat(index) * width
        if abs(pager.contentOffset.x - expected) > 1 {
            pager.setContentOffset(CGPoint(x: expected, y: 0), animated: false)
        }
    }

    private func openPhoto(kind: SkyKind, index: Int) {
        let photos = pages[kind] ?? []
        guard photos.indices.contains(index) else {
            print("[Yearbook] 打开详情失败，\(kind.title) 没有第 \(index) 张")
            return
        }
        let viewer = YearbookPhotoController(
            titleText: kind.title,
            identifiers: photos.map(\.identifier),
            startIndex: index)
        viewer.onLibraryChange = { [weak self] in
            self?.reload()
        }
        navigationController?.pushViewController(viewer, animated: true)
    }

    /// 不在屏幕上时只记一笔，等切回来再查。
    @objc private func onScanUpdate() {
        guard view.window != nil else {
            needsReload = true
            return
        }
        applyYearTitle()
        reload()
    }

    @objc private func markNeedsReload() {
        needsReload = true
    }

    @objc private func openSettings() {
        navigationController?.pushViewController(
            SettingsController(backgroundName: "bg_yearbook"),
            animated: true
        )
    }

    @objc private func showYearPicker() {
        SkyYearPickerController.present(from: self)
    }
}

extension YearbookController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        kinds.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        if collectionView === filters {
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: YearbookFilterCell.reuseID, for: indexPath) as! YearbookFilterCell
            let kind = kinds[indexPath.item]
            cell.configure(title: kind.title, selected: kind == selectedKind)
            return cell
        }
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: YearbookPageCell.reuseID, for: indexPath) as! YearbookPageCell
        let kind = kinds[indexPath.item]
        let photos = pages[kind] ?? []
        let showsEmpty = loadedKinds.contains(kind) && photos.isEmpty
        cell.apply(photos: photos, showsEmpty: showsEmpty)
        cell.onSelectPhoto = { [weak self] index in
            self?.openPhoto(kind: kind, index: index)
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        CGSize(width: 106.fit, height: 36.fit)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard collectionView === filters, kinds.indices.contains(indexPath.item) else { return }
        let kind = kinds[indexPath.item]
        guard kind != selectedKind else { return }
        selectKind(kind, scrollPager: true)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === pager, abs(scrollView.contentOffset.y) > 0.5 else { return }
        // 分页滚动时系统会把 y 带偏，第一排就被裁。只改 y，不打断横向翻页。
        var offset = scrollView.contentOffset
        offset.y = 0
        scrollView.contentOffset = offset
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard scrollView === pager else { return }
        // 手指接管之后，点标签的目标页作废，松手再按实际停的位置点亮标签。
        pagerTargetIndex = nil
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView === pager else { return }
        if pagerTargetIndex != nil {
            finishProgrammaticPage()
            return
        }
        settlePager()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard scrollView === pager, pagerTargetIndex == nil, !decelerate else { return }
        settlePager()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        guard scrollView === pager else { return }
        if pagerTargetIndex != nil {
            finishProgrammaticPage()
            return
        }
        settlePager()
    }
}

/// 年鉴的横向翻页布局。每页从容器左上角开始，宽高都等于容器。
/// 不用系统流式布局：它会把单列格子上下居中，格子比容器高一点时整页往上偏，第一排照片顶部被裁。
private final class YearbookPagerLayout: UICollectionViewLayout {

    private var attributes: [UICollectionViewLayoutAttributes] = []
    private var pageSize: CGSize = .zero

    override func prepare() {
        super.prepare()
        guard let collectionView else {
            attributes = []
            pageSize = .zero
            return
        }
        pageSize = collectionView.bounds.size
        let count = collectionView.numberOfSections > 0 ? collectionView.numberOfItems(inSection: 0) : 0
        attributes = (0..<count).map { item in
            let attr = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: item, section: 0))
            attr.frame = CGRect(
                x: CGFloat(item) * pageSize.width,
                y: 0,
                width: pageSize.width,
                height: pageSize.height)
            return attr
        }
    }

    /// 内容高度等于容器高度，翻页容器不会有纵向偏移。
    override var collectionViewContentSize: CGSize {
        CGSize(width: pageSize.width * CGFloat(attributes.count), height: pageSize.height)
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        attributes.filter { $0.frame.intersects(rect) }
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        attributes.indices.contains(indexPath.item) ? attributes[indexPath.item] : nil
    }

    /// 只有尺寸变了才重排。横向滚动时 bounds 原点一直在变，每帧重排会掉帧。
    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        abs(newBounds.width - pageSize.width) > 0.5 || abs(newBounds.height - pageSize.height) > 0.5
    }
}

/// 竖向照片网格。横向拖动不接手势，外层才能马上按页左右滑。
private final class YearbookVerticalGrid: UICollectionView {

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === panGestureRecognizer,
              let pan = gestureRecognizer as? UIPanGestureRecognizer else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        let velocity = pan.velocity(in: self)
        if abs(velocity.x) > abs(velocity.y) { return false }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }
}

/// 一个分类的内容页：照片竖着滚，没有收藏时显示空状态。横向滑动交给外层翻页。
private final class YearbookPageCell: UICollectionViewCell, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    static let reuseID = "YearbookPageCell"

    var onSelectPhoto: ((Int) -> Void)?

    private var photos: [YearbookPhoto] = []
    private var grid: UICollectionView!
    private let emptyStack = UIStackView()
    private let arrowView = UIImageView(image: UIImage(named: "img_yearbook_arrow"))
    private var gridWidth: CGFloat = 0
    /// 避免铺满 contentView 之后再布局时又走进来。
    private var isFixingContentView = false
    /// 用户还没拖过照片列表。这段时间系统会把偏移改成正数，第一排被顶出去。
    private var gridPinnedToTop = true
    /// 布局结束后系统还会再改一次偏移，补一次钉顶。
    private var didScheduleGridPin = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        // 格子会继承整页的安全区。iPhone 7 顶部状态栏加底部底栏把 contentView 压矮，第一排照片就被裁掉。
        insetsLayoutMarginsFromSafeArea = false
        contentView.insetsLayoutMarginsFromSafeArea = false
        contentView.clipsToBounds = true
        setupGrid()
        setupEmpty()
    }

    override var safeAreaInsets: UIEdgeInsets { .zero }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        onSelectPhoto = nil
        photos = []
        gridPinnedToTop = true
        didScheduleGridPin = false
        grid.setContentOffset(gridTopOffset, animated: false)
        grid.reloadData()
        grid.isHidden = false
        emptyStack.isHidden = true
        arrowView.isHidden = true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !isFixingContentView else { return }
        // 系统会按安全区把 contentView 缩进去。铺满后再排一次，网格才是整页宽度，第一排才不会被裁。
        if contentView.frame != bounds {
            contentView.frame = bounds
            isFixingContentView = true
            contentView.layoutIfNeeded()
            isFixingContentView = false
        }
        let width = grid.bounds.width
        if width > 1, abs(width - gridWidth) > 0.5 {
            gridWidth = width
            grid.collectionViewLayout.invalidateLayout()
        }
        pinGridToTopIfNeeded()
        guard gridPinnedToTop, !didScheduleGridPin else { return }
        didScheduleGridPin = true
        DispatchQueue.main.async { [weak self] in
            self?.pinGridToTopIfNeeded()
        }
    }

    /// 列表真正的顶部。有顶部内边距时是负的，不能写成 0，否则第一排会藏到可视区域上面。
    private var gridTopOffset: CGPoint {
        CGPoint(x: 0, y: -grid.adjustedContentInset.top)
    }

    private func pinGridToTopIfNeeded() {
        guard gridPinnedToTop else { return }
        guard !grid.isTracking, !grid.isDragging, !grid.isDecelerating else { return }
        let top = gridTopOffset
        guard abs(grid.contentOffset.y - top.y) > 0.5 else { return }
        grid.setContentOffset(top, animated: false)
    }

    /// showsEmpty 为 false 且名单还空时，保持空白，不提前弹出「没有收藏」。
    func apply(photos: [YearbookPhoto], showsEmpty: Bool) {
        let same = self.photos.map(\.identifier) == photos.map(\.identifier)
            && self.photos.map(\.monthDay) == photos.map(\.monthDay)
            && self.photos.map(\.isVideo) == photos.map(\.isVideo)
        self.photos = photos
        emptyStack.isHidden = !showsEmpty
        arrowView.isHidden = !showsEmpty
        grid.isHidden = showsEmpty
        if !same {
            grid.reloadData()
            pinGridToTopIfNeeded()
        }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard scrollView === grid else { return }
        gridPinnedToTop = false
    }

    private func setupGrid() {
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 8.fit
        layout.minimumLineSpacing = 12.fit
        layout.sectionInset = .zero
        layout.sectionInsetReference = .fromContentInset
        let collection = YearbookVerticalGrid(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.alwaysBounceVertical = true
        collection.alwaysBounceHorizontal = false
        collection.showsVerticalScrollIndicator = false
        collection.isDirectionalLockEnabled = true
        collection.contentInsetAdjustmentBehavior = .never
        collection.insetsLayoutMarginsFromSafeArea = false
        collection.dataSource = self
        collection.delegate = self
        collection.register(YearbookPhotoCell.self, forCellWithReuseIdentifier: YearbookPhotoCell.reuseID)
        grid = collection
        contentView.addSubview(collection)
        collection.snp.makeConstraints { make in
            make.top.bottom.equalToSuperview()
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
        }
        let tabClearance = AGCustomTabBar.barHeight.fit + 16.fit
        collection.contentInset.bottom = tabClearance
        collection.verticalScrollIndicatorInsets.bottom = tabClearance
    }

    private func setupEmpty() {
        let title = UILabel()
        title.text = "No collection here.".aglocal
        title.font = Theme.Font.semibold(20)
        title.textColor = UIColor(hex: 0x83A0DB)
        title.textAlignment = .center
        title.numberOfLines = 0

        let hint = UILabel()
        hint.text = "Go to Sky Gallery to find one!".aglocal
        hint.font = Theme.Font.semibold(16)
        hint.textColor = UIColor(hex: 0x83A0DB)
        hint.textAlignment = .center
        hint.numberOfLines = 0

        emptyStack.axis = .vertical
        emptyStack.spacing = 20.fit
        emptyStack.alignment = .fill
        emptyStack.isHidden = true
        emptyStack.addArrangedSubview(title)
        emptyStack.addArrangedSubview(hint)

        arrowView.contentMode = .scaleAspectFit
        arrowView.isHidden = true
        if arrowView.image == nil {
            print("[Yearbook] img_yearbook_arrow 资源缺失，空状态没有箭头")
        }
        contentView.addSubviews(emptyStack, arrowView)
       
        arrowView.snp.makeConstraints { make in
            make.left.equalToSuperview().offset(84.fit)
            make.bottom.equalToSuperview().offset(-AGCustomTabBar.barHeight.fit)
            make.width.equalTo(87.fit)
            make.height.equalTo(196.fit)
        }
        emptyStack.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.bottom.equalTo(arrowView.snp.top).offset(-50.fit)
            make.leading.greaterThanOrEqualToSuperview().offset(28.fit)
            make.trailing.lessThanOrEqualToSuperview().offset(-28.fit)
        }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        photos.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: YearbookPhotoCell.reuseID, for: indexPath) as! YearbookPhotoCell
        let photo = photos[indexPath.item]
        cell.configure(photo)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let spacing = 8.fit
        let columns: CGFloat = 3
        // 用这一页的宽度减左右边距，不用网格此刻的 bounds。网格第一次布局时 bounds 还是整页宽，三列会排出去，最右边一张被裁掉。
        let pageWidth = bounds.width > 1 ? bounds.width : collectionView.bounds.width
        let available = max(pageWidth - 24.fit * 2, 0)
        var width = floor((available - spacing * (columns - 1)) / columns)
        let used = width * columns + spacing * (columns - 1)
        if width > 0, used > available + 0.5 {
            width -= 1
        }
        return CGSize(width: max(width, 0), height: YearbookPhotoCell.preferredHeight)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard photos.indices.contains(indexPath.item) else { return }
        onSelectPhoto?(indexPath.item)
    }
}

/// 天气分类胶囊。选中用 btn_active（图里已含阴影），未选中是白底。
private final class YearbookFilterCell: UICollectionViewCell {

    static let reuseID = "YearbookFilterCell"

    private let activeView = UIImageView()
    private let fill = UIView()
    private let titleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.clipsToBounds = false
        clipsToBounds = false

        // 切图 130×60，中间实心胶囊是 106×36。多出来的是上 6、左右 12、下 18 的阴影。
        activeView.image = UIImage(named: "btn_active")
        activeView.contentMode = .scaleToFill
        activeView.isHidden = true

        fill.layer.cornerRadius = 18.fit
        fill.clipsToBounds = true

        titleLabel.textAlignment = .center
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7
        titleLabel.numberOfLines = 1

        contentView.addSubviews(activeView, fill)
        fill.addSubview(titleLabel)
        activeView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(-12.fit)
            make.trailing.equalToSuperview().offset(12.fit)
            make.top.equalToSuperview().offset(-6.fit)
            make.bottom.equalToSuperview().offset(18.fit)
        }
        fill.snp.makeConstraints { $0.edges.equalToSuperview() }
        titleLabel.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.leading.greaterThanOrEqualToSuperview().offset(8.fit)
            make.trailing.lessThanOrEqualToSuperview().offset(-8.fit)
        }

        contentView.layer.shadowOffset = CGSize(width: 0, height: 7.fit)
        contentView.layer.shadowRadius = 6.fit
        contentView.backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        contentView.layer.shadowPath = UIBezierPath(
            roundedRect: contentView.bounds, cornerRadius: 18.fit).cgPath
    }

    func configure(title: String, selected: Bool) {
        titleLabel.text = title
        activeView.isHidden = !selected
        if selected {
            fill.backgroundColor = .clear
            fill.layer.borderWidth = 0
            titleLabel.font = Theme.Font.bold(14)
            titleLabel.textColor = .white
            contentView.layer.shadowOpacity = 0
        } else {
            fill.backgroundColor = UIColor.white.withAlphaComponent(0.88)
            fill.layer.borderWidth = 1
            fill.layer.borderColor = UIColor.white.cgColor
            titleLabel.font = Theme.Font.semibold(14)
            titleLabel.textColor = Theme.Color.textPrimary.withAlphaComponent(0.7)
            contentView.layer.shadowColor = UIColor(hex: 0x7F9FBF).cgColor
            contentView.layer.shadowOpacity = 0.14
        }
    }
}

/// 一张收藏：圆角图、左下角爱心、下方日期。视频在画面中间放播放按钮，和天空列表一样。
private final class YearbookPhotoCell: UICollectionViewCell {

    static let reuseID = "YearbookPhotoCell"

    /// 图高 124，下面留出日期的真实行高。只留 15 时，字号的行高比格子高，日期会被裁没。
    static var preferredHeight: CGFloat {
        let line = ceil(Theme.Font.semibold(12).lineHeight)
        return 124.fit + 8.fit + line + 4
    }

    private let photoView = UIImageView()
    private let heartView = UIImageView(image: UIImage(named: "ic_yearbook_heart"))
    private let playView = UIImageView(image: UIImage(named: "btn_scan_video"))
    private let dateLabel = UILabel()
    private var identifier: String?
    private var requestID: PHImageRequestID?

    override init(frame: CGRect) {
        super.init(frame: frame)
        insetsLayoutMarginsFromSafeArea = false
        contentView.insetsLayoutMarginsFromSafeArea = false
        photoView.contentMode = .scaleAspectFill
        photoView.clipsToBounds = true
        photoView.layer.cornerRadius = 12.fit
        photoView.backgroundColor = Theme.Color.emptyFill

        heartView.contentMode = .scaleAspectFit
        dateLabel.font = Theme.Font.semibold(12)
        dateLabel.textColor = Theme.Color.textSecondary
        dateLabel.textAlignment = .center

        playView.contentMode = .scaleAspectFit
        playView.isHidden = true
        playView.isUserInteractionEnabled = false
        if playView.image == nil {
            print("[Yearbook] btn_scan_video 资源缺失，视频播放按钮不显示")
        }

        contentView.addSubviews(photoView, heartView, dateLabel)
        photoView.addSubview(playView)
        photoView.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
            make.height.equalTo(124.fit)
        }
        heartView.snp.makeConstraints { make in
            make.leading.equalTo(photoView).offset(8.fit)
            make.bottom.equalTo(photoView).offset(-8.fit)
            make.size.equalTo(20.fit)
        }
        playView.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(20.fit)
        }
        dateLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        dateLabel.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.equalTo(photoView.snp.bottom).offset(8.fit)
            make.bottom.lessThanOrEqualToSuperview()
        }
    }

    override var safeAreaInsets: UIEdgeInsets { .zero }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard contentView.frame != bounds else { return }
        contentView.frame = bounds
        contentView.layoutIfNeeded()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        if let requestID {
            AssetImageLoader.shared.cancel(requestID)
            self.requestID = nil
        }
        identifier = nil
        photoView.image = nil
        dateLabel.text = nil
        playView.isHidden = true
    }

    func configure(_ photo: YearbookPhoto) {
        let identifier = photo.identifier
        dateLabel.text = photo.monthDay
        playView.isHidden = !photo.isVideo
        if self.identifier == identifier, photoView.image != nil { return }
        AssetImageLoader.shared.cancel(requestID)
        self.identifier = identifier
        photoView.image = nil
        requestID = AssetImageLoader.shared.requestThumbnail(
            for: photo.asset,
            targetSize: CGSize(width: 120.fit, height: 124.fit)
        ) { [weak self] image in
            guard let self, self.identifier == identifier else { return }
            self.photoView.image = image
        }
    }
}
