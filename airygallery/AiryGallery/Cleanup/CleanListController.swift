//
//  CleanListController.swift
//  AiryGallery
//
//  清理二级页（对齐 Figma 754:6025）：
//  ic_back 返回 + 白色 Select All 胶囊 + 图标标题 + 蓝灰统计；
//  分组白卡片（截图按日期）；模糊和大视频 2 列，其余 3 列；
//  底部蓝色 Clean 按钮。本页不显示底部 TabBar。
//

import UIKit
import Photos
import SnapKit
import SwifterKnife

final class CleanListController: UIViewController {

    private let category: CleanKind

    private var groups: [CleanAssetGroup] = []
    private var selected = Set<String>()
    private var sortOption: CleanSort = .newest

    // MARK: - 顶栏（返回 / Select All / 图标标题）

    private let backButton = UIButton(type: .custom)
    private let deselectButton = UIButton(type: .custom)
    private let titleIcon = UIImageView()
    private let titleLabel = UILabel()
    private let overviewLabel = UILabel()

    // MARK: - 列表

    private var collectionView: UICollectionView!
    private let loadingIndicator = UIActivityIndicatorView(style: .large)

    // MARK: - 底部删除栏

    /// 弹出按钮底下的蒙层。切图自带渐变，点击要落到列表上。
    private let deleteFade = UIImageView()
    /// 承载阴影（按钮自身 clips 圆角后阴影会被裁掉）
    private let deleteShadow = UIView()
    private let deleteButton = UIButton(type: .custom)
    /// 删除栏相对 safeArea 底边的约束（弹出 / 收起动画用）
    private var deleteBottomConstraint: Constraint?
    /// 当前删除栏是否处于可见（弹出）状态
    private var isDeleteBarVisible = false

    init(category: CleanKind) {
        self.category = category
        super.init(nibName: nil, bundle: nil)
        // 勿设 hidesBottomBarWhenPushed：系统 Tab 已由 MainTabBarController 屏蔽，设了 pop 后会留灰条
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupBackground()
        setupChrome()
        setupCollectionView()
        setupDeleteBar()
        loadData(applyDefaultSelection: true)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // 自绘顶栏，始终隐藏系统导航栏
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // 埋点：清理二级结果页展示，入口 1–5
        CleanTrack.trackAIScanPageView(entrance: CleanTrack.CleanEntrance(category: category))
    }

    // MARK: - 背景

    /// 和清理首页同一张底图。列表和底栏是后加上的，这张图留在最底层。
    private func setupBackground() {
        view.backgroundColor = Theme.Color.background
        let background = UIImageView(image: UIImage(named: "bg_clean"))
        if background.image == nil {
            print("[CleanList] bg_clean 资源缺失，页面只剩底色")
        }
        background.contentMode = .scaleAspectFill
        background.clipsToBounds = true
        view.addSubview(background)
        background.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }

    // MARK: - 顶栏 / 标题

    private func setupChrome() {
        // ic_back 自带白圆和箭头，不再另画圆底和阴影。
        let image = UIImage(named: "ic_back")
        if image == nil {
            print("[CleanList] ic_back 资源缺失，列表页没有返回图标")
        }
        backButton.setBackgroundImage(image, for: .normal)
        backButton.adjustsImageWhenHighlighted = false
        backButton.accessibilityLabel = "Back".aglocal
        backButton.addTarget(self, action: #selector(goBack), for: .touchUpInside)

        // 白色胶囊：无选中显示 Select All，有选中显示 Deselect All
        deselectButton.setTitleColor(Theme.Color.textPrimary, for: .normal)
        deselectButton.titleLabel?.font = Theme.Font.medium(14)
        deselectButton.titleLabel?.adjustsFontSizeToFitWidth = true
        deselectButton.titleLabel?.minimumScaleFactor = 0.7
        deselectButton.backgroundColor = .white
        deselectButton.layer.cornerRadius = 17.fit
        applyCardShadow(on: deselectButton.layer)
        deselectButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14.fit, bottom: 0, right: 14.fit)
        deselectButton.addTarget(self, action: #selector(toggleSelectAllTapped), for: .touchUpInside)
        deselectButton.setTitle("Select All".aglocal, for: .normal)

        titleIcon.image = UIImage(named: category.iconName)
        titleIcon.contentMode = .scaleAspectFit

        titleLabel.text = category.title
        titleLabel.font = Theme.Font.bold(26)
        titleLabel.textColor = Theme.Color.textPrimary
        titleLabel.numberOfLines = 1
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7

        overviewLabel.numberOfLines = 1
        overviewLabel.adjustsFontSizeToFitWidth = true
        overviewLabel.minimumScaleFactor = 0.7

        view.addSubviews(backButton, deselectButton, titleIcon, titleLabel, overviewLabel)

        backButton.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.top.equalTo(view.safeAreaLayoutGuide).offset(8.fit)
            make.size.equalTo(44.fit)
        }
        deselectButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-24.fit)
            make.centerY.equalTo(backButton)
            make.height.equalTo(34.fit)
            make.leading.greaterThanOrEqualTo(backButton.snp.trailing).offset(12.fit)
        }
        titleIcon.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.top.equalTo(backButton.snp.bottom).offset(12.fit)
            make.size.equalTo(26.fit)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalTo(titleIcon.snp.trailing).offset(8.fit)
            make.trailing.lessThanOrEqualToSuperview().offset(-24.fit)
            make.centerY.equalTo(titleIcon)
        }
        overviewLabel.snp.makeConstraints { make in
            // 副标题左缘跟标题行前面的图标对齐，不跟标题文字对齐。五个分类共用这一页。
            make.leading.equalTo(titleIcon).offset(4.fit)
            make.trailing.lessThanOrEqualToSuperview().offset(-24.fit)
            make.top.equalTo(titleLabel.snp.bottom).offset(6.fit)
        }
    }

    /// 顶栏白控件共用的浅蓝色投影
    private func applyCardShadow(on layer: CALayer) {
        layer.shadowColor = UIColor(hex: 0x5B8ED5).cgColor
        layer.shadowOpacity = 0.12
        layer.shadowRadius = 8.fit
        layer.shadowOffset = CGSize(width: 0, height: 4.fit)
    }

    // MARK: - 列表

    private func setupCollectionView() {
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
        collectionView.backgroundColor = .clear
        collectionView.alwaysBounceVertical = true
        collectionView.showsVerticalScrollIndicator = false
        // 底部为 Clean 按钮留白
        collectionView.contentInset = UIEdgeInsets(top: 8.fit, left: 0, bottom: 100.fit, right: 0)
        collectionView.scrollIndicatorInsets = collectionView.contentInset
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(CleanGridCell.self, forCellWithReuseIdentifier: CleanGridCell.reuseID)
        collectionView.register(CleanSectionHeader.self,
                                forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
                                withReuseIdentifier: CleanSectionHeader.reuseID)

        loadingIndicator.color = Theme.Color.textSecondary
        loadingIndicator.hidesWhenStopped = true

        view.addSubviews(collectionView, loadingIndicator)
        collectionView.snp.makeConstraints { make in
            make.top.equalTo(overviewLabel.snp.bottom).offset(16.fit)
            make.leading.trailing.bottom.equalToSuperview()
        }
        loadingIndicator.snp.makeConstraints { make in
            make.center.equalTo(collectionView)
        }
    }

    /// 每个分类都是白卡片：头（上内边距 + 标题行 + 与网格的间距）+ 网格 + 下内边距。
    private func makeLayout() -> UICollectionViewLayout {
        let columns = category.gridColumns
        let spacing: CGFloat = (columns == 2 ? 12 : 6).fit
        // 卡片距屏幕 24，网格距卡片内边 13
        let sideInset: CGFloat = (24 + 13).fit
        let headerHeight: CGFloat = (13 + 20 + 12).fit

        let layout = UICollectionViewCompositionalLayout { [weak self] _, env in
            guard self != nil else { return nil }
            let totalWidth = env.container.effectiveContentSize.width - sideInset * 2
            let itemSide = floor((totalWidth - spacing * CGFloat(columns - 1)) / CGFloat(columns))

            let item = NSCollectionLayoutItem(layoutSize: .init(
                widthDimension: .absolute(itemSide),
                heightDimension: .absolute(itemSide)))
            let row = NSCollectionLayoutGroup.horizontal(
                layoutSize: .init(widthDimension: .fractionalWidth(1.0),
                                  heightDimension: .absolute(itemSide)),
                subitems: Array(repeating: item, count: columns))
            row.interItemSpacing = .fixed(spacing)

            let section = NSCollectionLayoutSection(group: row)
            section.interGroupSpacing = spacing
            section.contentInsets = NSDirectionalEdgeInsets(
                top: 0,
                leading: sideInset,
                bottom: 13.fit,
                trailing: sideInset)

            let header = NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: .init(widthDimension: .fractionalWidth(1.0),
                                  heightDimension: .absolute(headerHeight)),
                elementKind: UICollectionView.elementKindSectionHeader,
                alignment: .top)
            // 分组头跟照片列同一套左右内边距，标题自己不再加屏幕边距。
            section.supplementariesFollowContentInsets = true
            section.boundarySupplementaryItems = [header]

            let card = NSCollectionLayoutDecorationItem.background(elementKind: CleanGroupCardView.kind)
            card.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 24.fit, bottom: 0, trailing: 24.fit)
            card.zIndex = -1
            section.decorationItems = [card]
            return section
        }
        layout.register(CleanGroupCardView.self, forDecorationViewOfKind: CleanGroupCardView.kind)
        let config = UICollectionViewCompositionalLayoutConfiguration()
        config.interSectionSpacing = 20.fit
        layout.configuration = config
        return layout
    }

    // MARK: - 底部删除栏

    private func setupDeleteBar() {
        // bottomMask 是 1170×342 @3x，对应 390×114。贴在屏幕底，按钮从上面弹出来。
        deleteFade.image = UIImage(named: "bottomMask")
        deleteFade.contentMode = .scaleToFill
        deleteFade.backgroundColor = .clear
        deleteFade.isOpaque = false
        deleteFade.isUserInteractionEnabled = false
        deleteFade.alpha = 0
        if deleteFade.image == nil {
            print("[CleanList] bottomMask 资源缺失，底部按钮蒙层不会显示")
        }

        deleteShadow.backgroundColor = .clear
        deleteShadow.isUserInteractionEnabled = false

        // btn_l 是 326×58 的蓝色胶囊切图，两端保持圆角
        if let image = UIImage(named: "btn_l") {
            let cap = image.resizableImage(
                withCapInsets: UIEdgeInsets(top: 28, left: 40, bottom: 28, right: 40),
                resizingMode: .stretch)
            deleteButton.setBackgroundImage(cap, for: .normal)
        }
        deleteButton.backgroundColor = .clear
        deleteButton.setTitleColor(.white, for: .normal)
        deleteButton.titleLabel?.font = Theme.Font.semibold(16)
        deleteButton.titleLabel?.adjustsFontSizeToFitWidth = true
        deleteButton.titleLabel?.minimumScaleFactor = 0.7
        deleteButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 16.fit, bottom: 0, right: 16.fit)
        deleteButton.addTarget(self, action: #selector(tapDelete), for: .touchUpInside)

        view.addSubviews(deleteFade, deleteShadow)
        deleteShadow.addSubview(deleteButton)
        deleteButton.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        // 初始收起在屏幕底部外（完全看不见）
        deleteShadow.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(32.fit)
            make.trailing.equalToSuperview().offset(-32.fit)
            make.height.equalTo(58.fit)
            deleteBottomConstraint = make.bottom.equalTo(view.safeAreaLayoutGuide)
                .offset(deleteHiddenBottomOffset).constraint
        }
        deleteFade.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.height.equalTo(114.fit)
        }
    }

    /// 收起时相对 safeArea 底边的正偏移：按钮完整滑出可视区域
    private var deleteHiddenBottomOffset: CGFloat {
        // 按钮高度 + 可见时底边距 + 额外余量，确保完全在屏幕外
        58.fit + 8.fit + 24.fit
    }

    // MARK: - 数据

    private func loadData(applyDefaultSelection: Bool) {
        loadingIndicator.startAnimating()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            var (builtGroups, defaultSel) = CleanListBuilder.build(category: self.category)
            builtGroups = self.applySort(to: builtGroups)
            DispatchQueue.main.async {
                self.loadingIndicator.stopAnimating()
                self.groups = builtGroups
                if applyDefaultSelection {
                    self.selected = defaultSel
                }
                self.collectionView.reloadData()
                self.updateOverview()
                // 首次加载不动画，避免删除栏闪入再闪出
                self.updateSelectionChrome(animated: false)
            }
        }
    }

    private func applySort(to groups: [CleanAssetGroup]) -> [CleanAssetGroup] {
        if category.isGrouped {
            return CleanListBuilder.sort(groups: groups, by: sortOption)
        }
        // 截图按日期分成多组：组顺序保持，只排组内
        return groups.map { group in
            var copy = group
            copy.items = CleanListBuilder.sort(items: group.items, by: sortOption)
            return copy
        }
    }

    private func updateOverview() {
        let count = groups.reduce(0) { $0 + $1.items.count }
        let bytes = groups.reduce(Int64(0)) { acc, g in
            acc + g.items.reduce(Int64(0)) { $0 + $1.byteSize }
        }
        let countText = NSAttributedString(
            string: Formatters.count(count),
            attributes: [
                .font: Theme.Font.bold(12),
                .foregroundColor: Theme.Color.accent
            ])
        let rest = NSAttributedString(
            string: " \(category.unitName(count: count)) / \(Formatters.byteSize(bytes))",
            attributes: [
                .font: Theme.Font.medium(12),
                .foregroundColor: Theme.Color.textSecondary
            ])
        let text = NSMutableAttributedString(attributedString: countText)
        text.append(rest)
        overviewLabel.attributedText = text
    }

    /// 同步顶栏「Select All / Deselect All」与底部 Delete 栏（有选中从底部弹出，无选中滑出屏幕）
    /// - Parameter animated: 首次加载用 false，避免闪一下
    private func updateSelectionChrome(animated: Bool = true) {
        let selectedItems = allItems().filter { selected.contains($0.identifier) }
        let count = selectedItems.count
        let hasSelection = count > 0

        // 无选中 → Select All；有选中 → Deselect All
        deselectButton.setTitle(hasSelection ? "Deselect All".aglocal : "Select All".aglocal, for: .normal)

        if hasSelection {
            let totalBytes = selectedItems.reduce(Int64(0)) { $0 + $1.byteSize }
            let unit = category.unitName(count: count).capitalized
            deleteButton.setTitle(
                "Clean %d %@ / %@".aglocalFormat(with: count, unit, Formatters.byteSize(totalBytes)),
                for: .normal)
            deleteButton.isEnabled = true
        }

        // inset 变更立即落地且不动画，避免随后删除栏动画带动网格 cell（尺寸文案闪烁）
        UIView.performWithoutAnimation {
            self.collectionView.contentInset.bottom = hasSelection ? 100.fit : 24.fit
            self.collectionView.scrollIndicatorInsets.bottom = self.collectionView.contentInset.bottom
            self.collectionView.layoutIfNeeded()
        }

        setDeleteBarVisible(hasSelection, animated: animated)
    }

    /// 删除栏从底部弹出 / 滑出至完全不可见
    private func setDeleteBarVisible(_ visible: Bool, animated: Bool) {
        // 显隐未变：只同步交互，避免重复播放动画
        if visible == isDeleteBarVisible {
            deleteShadow.isUserInteractionEnabled = visible
            return
        }
        isDeleteBarVisible = visible

        let targetOffset: CGFloat = visible ? -8.fit : deleteHiddenBottomOffset
        deleteBottomConstraint?.update(offset: targetOffset)
        deleteShadow.isUserInteractionEnabled = visible

        let animations = {
            self.view.layoutIfNeeded()
            self.deleteFade.alpha = visible ? 1 : 0
        }

        if animated {
            UIView.animate(withDuration: 0.32,
                           delay: 0,
                           usingSpringWithDamping: 0.9,
                           initialSpringVelocity: 0.4,
                           options: [.curveEaseInOut, .allowUserInteraction, .beginFromCurrentState],
                           animations: animations)
        } else {
            UIView.performWithoutAnimation(animations)
        }
    }

    private func updateDeleteButton() {
        updateSelectionChrome(animated: true)
    }

    /// 可批量勾选的项：全选时排除 Best（最佳照片），其余全部可选
    private func selectableIdentifiers() -> [String] {
        allItems().compactMap { item in
            if item.isBest { return nil }
            return item.identifier
        }
    }

    private func allItems() -> [CleanAssetItem] {
        groups.flatMap { $0.items }
    }

    /// 当前网格单元边长（用于缩略图请求尺寸）
    private func currentItemSide() -> CGFloat {
        let columns = CGFloat(category.gridColumns)
        let spacing: CGFloat = (category.gridColumns == 2 ? 12 : 6).fit
        let sideInset: CGFloat = (24 + 13).fit
        let totalWidth = view.bounds.width - sideInset * 2
        return floor((totalWidth - spacing * (columns - 1)) / columns)
    }

    // MARK: - 动作

    @objc private func goBack() {
        navigationController?.popViewController(animated: true)
    }

    /// 顶栏按钮：无选中时全选，有选中时全部取消（对齐 Figma Select All / Deselect All）
    @objc private func toggleSelectAllTapped() {
        let selectable = selectableIdentifiers()
        if selected.isEmpty {
            // Select All：除 Best 外全部选中
            selectable.forEach { selected.insert($0) }
        } else {
            // Deselect All：清空全部勾选
            selected.removeAll()
        }
        // 原地刷新勾选态，避免整表 reload 导致尺寸文案闪烁
        refreshVisibleSelectionStates()
        for section in groups.indices {
            refreshGroupHeader(at: section)
        }
        updateSelectionChrome()
    }

    @objc private func tapDelete() {
        let selectedItems = allItems().filter { selected.contains($0.identifier) }
        guard !selectedItems.isEmpty else { return }
        let ids = selectedItems.map { $0.identifier }
        let bytes = selectedItems.reduce(Int64(0)) { $0 + $1.byteSize }

        let unit = category.unitName(count: ids.count)
        let entrance = CleanTrack.CleanEntrance(category: category)
        // 埋点：点击清理按钮
        CleanTrack.trackAIScanPageDetect(entrance: entrance)
        CleanDeletion.start(
            from: self,
            identifiers: ids,
            estimatedBytes: bytes,
            unitName: unit,
            isVideo: category.isVideo,
            cleanupEntrance: entrance,
            subscribeScene: .clean
        ) { [weak self] _, _ in
            guard let self else { return }
            // 各模块缓存已在 CleanDeletion 删除成功时统一剔除
            self.selected.subtract(ids)
            self.loadData(applyDefaultSelection: false)
        }
    }

    private func toggle(_ identifier: String) {
        if selected.contains(identifier) {
            selected.remove(identifier)
        } else {
            selected.insert(identifier)
        }
        updateDeleteButton()
    }

    private func toggleGroupSelection(_ section: Int) {
        guard groups.indices.contains(section) else { return }
        let toggleable = groups[section].items.filter { !$0.isBest }.map { $0.identifier }
        let allSelected = !toggleable.isEmpty && toggleable.allSatisfy { selected.contains($0) }
        if allSelected {
            toggleable.forEach { selected.remove($0) }
        } else {
            toggleable.forEach { selected.insert($0) }
        }
        // 原地刷新可见 cell / 组头，避免 reloadSections 导致尺寸文案闪空
        refreshVisibleSelectionStates(in: section)
        refreshGroupHeader(at: section)
        updateDeleteButton()
    }

    /// 更新指定 section（或全部）可见 cell 的勾选态，不 reload
    private func refreshVisibleSelectionStates(in section: Int? = nil) {
        for indexPath in collectionView.indexPathsForVisibleItems {
            if let section, indexPath.section != section { continue }
            guard let cell = collectionView.cellForItem(at: indexPath) as? CleanGridCell,
                  groups.indices.contains(indexPath.section),
                  groups[indexPath.section].items.indices.contains(indexPath.item) else { continue }
            let id = groups[indexPath.section].items[indexPath.item].identifier
            cell.setSelectedState(selected.contains(id))
        }
    }
}

// MARK: - UICollectionViewDataSource / Delegate

extension CleanListController: UICollectionViewDataSource, UICollectionViewDelegate {

    func numberOfSections(in collectionView: UICollectionView) -> Int {
        groups.count
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        groups[section].items.count
    }

    func collectionView(_ collectionView: UICollectionView,
                        cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: CleanGridCell.reuseID, for: indexPath) as! CleanGridCell
        let item = groups[indexPath.section].items[indexPath.item]
        let side = currentItemSide()
        // 请求稍大一点的缩略图，避免 Retina 模糊
        let pixel = side * UIScreen.main.scale
        cell.configure(with: item,
                       selected: selected.contains(item.identifier),
                       targetSize: CGSize(width: pixel, height: pixel))
        cell.onToggle = { [weak self] in
            guard let self else { return }
            self.toggle(item.identifier)
            // 仅刷新当前 cell，避免整表闪烁
            if let visible = collectionView.cellForItem(at: indexPath) as? CleanGridCell {
                visible.setSelectedState(self.selected.contains(item.identifier))
            } else {
                collectionView.reloadItems(at: [indexPath])
            }
            // 同步组头「All」勾选态（不 reload section，避免闪烁）
            self.refreshGroupHeader(at: indexPath.section)
        }
        return cell
    }

    /// 原地更新分组头勾选态
    private func refreshGroupHeader(at section: Int) {
        guard groups.indices.contains(section) else { return }
        let indexPath = IndexPath(item: 0, section: section)
        guard let header = collectionView.supplementaryView(
            forElementKind: UICollectionView.elementKindSectionHeader,
            at: indexPath) as? CleanSectionHeader else { return }
        let toggleable = groups[section].items.filter { !$0.isBest }.map { $0.identifier }
        let allSelected = !toggleable.isEmpty && toggleable.allSatisfy { selected.contains($0) }
        header.configure(title: groups[section].title, allSelected: allSelected, section: section)
    }

    func collectionView(_ collectionView: UICollectionView,
                        viewForSupplementaryElementOfKind kind: String,
                        at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(
            ofKind: kind, withReuseIdentifier: CleanSectionHeader.reuseID,
            for: indexPath) as! CleanSectionHeader
        guard groups.indices.contains(indexPath.section) else { return header }
        let group = groups[indexPath.section]
        let toggleable = group.items.filter { !$0.isBest }.map { $0.identifier }
        let allSelected = !toggleable.isEmpty && toggleable.allSatisfy { selected.contains($0) }
        header.configure(title: group.title, allSelected: allSelected, section: indexPath.section)
        header.onToggleSelectAll = { [weak self] section in
            self?.toggleGroupSelection(section)
        }
        return header
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard groups.indices.contains(indexPath.section),
              groups[indexPath.section].items.indices.contains(indexPath.item) else { return }
        let group = groups[indexPath.section]
        // 底栏缩略图：组内多图 / 大视频等平铺列表均展示（由详情页按 count>1 决定）
        let detail = CleanViewerController(
            items: group.items,
            startIndex: indexPath.item,
            showsGroupNav: true,
            selected: selected)
        detail.onSelectionChanged = { [weak self] newSelected in
            guard let self else { return }
            self.selected = newSelected
            // 详情页返回后只刷勾选态，避免整表 reload 让尺寸文案闪烁
            self.refreshVisibleSelectionStates()
            for section in self.groups.indices {
                self.refreshGroupHeader(at: section)
            }
            self.updateDeleteButton()
        }
        // 勿设 hidesBottomBarWhenPushed：系统 Tab 已屏蔽，设了 pop 后会留灰条
        navigationController?.pushViewController(detail, animated: true)
    }
}

/// 分组白卡片：圆角 24、白边、浅蓝投影。阴影不能被 masksToBounds 裁掉。
private final class CleanGroupCardView: UICollectionReusableView {

    static let kind = "CleanGroupCardView"

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.white.withAlphaComponent(0.92)
        layer.cornerRadius = 24.fit
        layer.borderWidth = 1
        layer.borderColor = UIColor.white.cgColor
        layer.shadowColor = UIColor(hex: 0x5B8ED5).cgColor
        layer.shadowOpacity = 0.12
        layer.shadowRadius = 10.fit
        layer.shadowOffset = CGSize(width: 0, height: 6.fit)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
