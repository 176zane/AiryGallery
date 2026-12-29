//
//  CollageSelectController.swift
//  AiryGallery
//
//  拼图选图页（对齐 Figma 907:10001 / 907:9780）。
//  最多 9 张，至少 2 张才能开始。底部版式只能选不超过已选张数的格子，
//  选图数量变化时版式自动跟到当前张数。逻辑对齐 tidyalbums 的选图页。
//

import UIKit
import Photos
import SnapKit
import SwifterKnife

final class CollageSelectController: UIViewController {

    private static let minimumCount = 2
    private static let maximumCount = 9
    private static let layoutCounts = Array(minimumCount ... maximumCount)

    private var assets: [PHAsset] = []
    /// 按点选顺序保存。开始拼图时取前 selectedLayoutCount 张。
    private var selected: [PHAsset] = []
    private var selectedLayoutCount = minimumCount
    private var isLoadingImages = false
    private var didLoadLibrary = false

    private var photos: UICollectionView!
    private var layouts: UICollectionView!
    /// 底部版式条底下的蒙层。切图 1170×342 @3x，上半段才从透明过渡到实色。
    private let bottomMask = UIImageView()
    /// 切图大约 47pt 后才完全不透明。蒙层要比版式条再高出这段，渐变才盖得到照片。
    private let bottomMaskFade: CGFloat = 48
    /// 版式条白卡片，要压在蒙层上面
    private let layoutCard = UIView()
    private let startButton = UIButton(type: .custom)
    private let emptyLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .large)

    override func viewDidLoad() {
        super.viewDidLoad()
        setupBackground()
        setupChrome()
        setupLayoutBar()
        setupGrid()
        setupEmpty()
        // 网格和空态后加，会盖住蒙层。蒙层盖在照片上，版式卡片再盖在蒙层上。
        view.insertSubview(bottomMask, aboveSubview: photos)
        view.insertSubview(layoutCard, aboveSubview: bottomMask)
        view.bringSubviewToFront(emptyLabel)
        view.bringSubviewToFront(spinner)
        loadLibrary()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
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

        let title = UILabel()
        title.text = "Select 2–9 Photos".aglocal
        title.font = Theme.Font.bold(20)
        title.textColor = Theme.Color.textPrimary
        title.textAlignment = .center
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.7

        startButton.setTitle("Start".aglocal, for: .normal)
        startButton.setTitleColor(.white, for: .normal)
        startButton.titleLabel?.font = Theme.Font.bold(12)
        if let image = UIImage(named: "btn_draw_save") {
            startButton.setBackgroundImage(image, for: .normal)
        } else {
            startButton.backgroundColor = Theme.Color.accent
            startButton.layer.cornerRadius = 20.fit
            print("[CollageSelect] btn_draw_save 资源缺失，开始按钮改用纯色")
        }
        startButton.isHidden = true
        startButton.addTarget(self, action: #selector(startCollage), for: .touchUpInside)

        view.addSubviews(back, title, startButton)
        back.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.top.equalTo(view.safeAreaLayoutGuide)
            make.size.equalTo(44.fit)
        }
        startButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-24.fit)
            make.centerY.equalTo(back)
            make.width.equalTo(60.fit)
            make.height.equalTo(40.fit)
        }
        title.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.centerY.equalTo(back)
            make.leading.greaterThanOrEqualTo(back.snp.trailing).offset(8.fit)
            make.trailing.lessThanOrEqualTo(startButton.snp.leading).offset(-8.fit)
        }
    }

    private func setupLayoutBar() {
        // 蒙层贴屏幕底，并高出版式条一截。点击落到照片上，版式条自己接收触摸。
        bottomMask.image = UIImage(named: "bottomMask")
        bottomMask.contentMode = .scaleToFill
        bottomMask.backgroundColor = .clear
        bottomMask.isOpaque = false
        bottomMask.isUserInteractionEnabled = false
        if bottomMask.image == nil {
            print("[CollageSelect] bottomMask 资源缺失，底部照片会被直接截断")
        }

        let card = layoutCard
        card.backgroundColor = UIColor.white.withAlphaComponent(0.9)
        card.layer.cornerRadius = 30.fit
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.white.cgColor
        card.layer.shadowColor = UIColor(hex: 0x5B8ED5).cgColor
        card.layer.shadowOpacity = 0.15
        card.layer.shadowRadius = 20.fit
        card.layer.shadowOffset = CGSize(width: 0, height: 8.fit)

        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 8.fit
        layout.itemSize = CGSize(width: 57.2.fit, height: 60.fit)
        let collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        collection.contentInsetAdjustmentBehavior = .never
        collection.dataSource = self
        collection.delegate = self
        collection.register(CollageLayoutCell.self, forCellWithReuseIdentifier: CollageLayoutCell.reuseID)
        layouts = collection

        view.addSubview(bottomMask)
        view.addSubview(card)
        card.addSubview(collection)
        bottomMask.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.top.equalTo(card.snp.top).offset(-bottomMaskFade.fit)
        }
        card.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.bottom.equalTo(view.safeAreaLayoutGuide).offset(-8.fit)
            make.height.equalTo(76.fit)
        }
        collection.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(12.fit)
            make.trailing.equalToSuperview().offset(-12.fit)
            make.centerY.equalToSuperview()
            make.height.equalTo(60.fit)
        }
    }

    private func setupGrid() {
        let layout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = 8.fit
        layout.minimumInteritemSpacing = 8.fit
        let collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.showsVerticalScrollIndicator = false
        collection.contentInsetAdjustmentBehavior = .never
        collection.dataSource = self
        collection.delegate = self
        collection.register(CollagePhotoCell.self, forCellWithReuseIdentifier: CollagePhotoCell.reuseID)
        photos = collection
        view.addSubview(collection)
        collection.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.top.equalTo(view.safeAreaLayoutGuide).offset((44 + 20).fit)
            // 铺到屏幕底，最后一行从蒙层下面穿过去，不再在版式条上方被裁成一条直线。
            make.bottom.equalToSuperview()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // 滚到底时，最后一行的底边停在版式条上沿。再往下是蒙层和卡片，点不到。
        let covered = view.safeAreaInsets.bottom + (76 + 8).fit
        guard abs(photos.contentInset.bottom - covered) > 0.5 else { return }
        photos.contentInset.bottom = covered
        photos.verticalScrollIndicatorInsets.bottom = covered
    }

    private func setupEmpty() {
        emptyLabel.text = "No photos detected yet.".aglocal
        emptyLabel.font = Theme.Font.semibold(16)
        emptyLabel.textColor = UIColor(hex: 0x83A0DB)
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true
        view.addSubview(emptyLabel)
        // 照片区铺到屏幕底，空态文案放在版式条上方这段可见区域的中间。
        let visibleArea = UILayoutGuide()
        view.addLayoutGuide(visibleArea)
        visibleArea.snp.makeConstraints { make in
            make.top.equalTo(photos)
            make.bottom.equalTo(layoutCard.snp.top)
            make.leading.trailing.equalTo(photos)
        }
        emptyLabel.snp.makeConstraints { make in
            make.center.equalTo(visibleArea)
            make.leading.trailing.equalTo(photos)
        }

        spinner.hidesWhenStopped = true
        spinner.color = Theme.Color.accent
        view.addSubview(spinner)
        spinner.snp.makeConstraints { $0.center.equalToSuperview() }
    }

    /// 相册里的照片，新的在前。截图也算照片，和参考工程的选图池一致。
    private func loadLibrary() {
        spinner.startAnimating()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            let result = PHAsset.fetchAssets(with: .image, options: options)
            var list: [PHAsset] = []
            list.reserveCapacity(result.count)
            result.enumerateObjects { asset, _, _ in
                list.append(asset)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.spinner.stopAnimating()
                self.didLoadLibrary = true
                self.assets = list
                self.emptyLabel.isHidden = !list.isEmpty
                self.photos.reloadData()
            }
        }
    }

    private func isSelected(_ asset: PHAsset) -> Bool {
        selected.contains { $0.localIdentifier == asset.localIdentifier }
    }

    /// 已选张数变化后，版式跟到当前张数；不足 2 张时没有可选版式。
    private func syncLayoutCount() {
        guard selected.count >= Self.minimumCount else { return }
        selectedLayoutCount = min(selected.count, Self.maximumCount)
    }

    private func refreshSelectionChrome(scrollLayout: Bool) {
        let canStart = selected.count >= Self.minimumCount
            && selectedLayoutCount >= Self.minimumCount
            && selectedLayoutCount <= selected.count
        startButton.isHidden = !canStart
        layouts.reloadData()
        guard scrollLayout, canStart,
              let item = Self.layoutCounts.firstIndex(of: selectedLayoutCount) else { return }
        layouts.scrollToItem(
            at: IndexPath(item: item, section: 0),
            at: .centeredHorizontally,
            animated: true)
    }

    @objc private func goBack() {
        navigationController?.popViewController(animated: true)
    }

    @objc private func startCollage() {
        guard !isLoadingImages else { return }
        guard selected.count >= Self.minimumCount,
              selectedLayoutCount >= Self.minimumCount,
              selectedLayoutCount <= selected.count else { return }
        let assets = Array(selected.prefix(selectedLayoutCount))
        isLoadingImages = true
        startButton.isEnabled = false
        spinner.startAnimating()
        loadFullImages(assets) { [weak self] images in
            guard let self else { return }
            self.spinner.stopAnimating()
            self.isLoadingImages = false
            self.startButton.isEnabled = true
            guard let images else {
                self.showToast("Couldn't load the photos. Please try again.".aglocal)
                print("[CollageSelect] 原图加载失败，张数 \(assets.count)")
                return
            }
            let poster = CollagePosterController(images: images)
            self.navigationController?.pushViewController(poster, animated: true)
        }
    }

    /// 每张只收一次高清结果。有一张失败就整组失败，避免拼图缺格。
    private func loadFullImages(_ assets: [PHAsset], completion: @escaping ([UIImage]?) -> Void) {
        let manager = PHImageManager()
        var images = [UIImage?](repeating: nil, count: assets.count)
        var finished = Array(repeating: false, count: assets.count)
        let group = DispatchGroup()
        for (index, asset) in assets.enumerated() {
            group.enter()
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            manager.requestImage(
                for: asset,
                targetSize: PHImageManagerMaximumSize,
                contentMode: .aspectFit,
                options: options
            ) { image, info in
                DispatchQueue.main.async {
                    if finished[index] { return }
                    let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                    if degraded { return }
                    finished[index] = true
                    images[index] = image
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) {
            let ready = images.compactMap { $0 }
            completion(ready.count == assets.count ? ready : nil)
        }
    }
}

extension CollageSelectController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        collectionView === layouts ? Self.layoutCounts.count : assets.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        if collectionView === layouts {
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: CollageLayoutCell.reuseID, for: indexPath) as! CollageLayoutCell
            let count = Self.layoutCounts[indexPath.item]
            let available = selected.count >= count
            cell.configure(
                count: count,
                selected: available && count == selectedLayoutCount,
                available: available)
            return cell
        }
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: CollagePhotoCell.reuseID, for: indexPath) as! CollagePhotoCell
        let asset = assets[indexPath.item]
        cell.configure(identifier: asset.localIdentifier, selected: isSelected(asset))
        return cell
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        if collectionView === layouts {
            return CGSize(width: 57.2.fit, height: 60.fit)
        }
        let side = floor((collectionView.bounds.width - 8.fit * 2) / 3)
        return CGSize(width: max(side, 0), height: max(side, 0))
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if collectionView === layouts {
            let count = Self.layoutCounts[indexPath.item]
            guard selected.count >= count else { return }
            selectedLayoutCount = count
            refreshSelectionChrome(scrollLayout: true)
            return
        }
        guard assets.indices.contains(indexPath.item) else { return }
        let asset = assets[indexPath.item]
        if let index = selected.firstIndex(where: { $0.localIdentifier == asset.localIdentifier }) {
            selected.remove(at: index)
        } else {
            guard selected.count < Self.maximumCount else {
                showToast("Select up to 9 photos.".aglocal)
                return
            }
            selected.append(asset)
        }
        syncLayoutCount()
        if let cell = photos.cellForItem(at: indexPath) as? CollagePhotoCell {
            cell.configure(identifier: asset.localIdentifier, selected: isSelected(asset))
        }
        refreshSelectionChrome(scrollLayout: true)
    }
}

/// 相册格子。选中加蓝边和勾，未选中只留空心勾。
private final class CollagePhotoCell: UICollectionViewCell {

    static let reuseID = "CollagePhotoCell"

    private let photoView = UIImageView()
    private let checkView = UIImageView()
    private var identifier: String?
    private var requestID: PHImageRequestID?

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.cornerRadius = 10.fit
        contentView.layer.borderColor = Theme.Color.accent.cgColor
        contentView.clipsToBounds = true

        photoView.contentMode = .scaleAspectFill
        photoView.clipsToBounds = true
        photoView.backgroundColor = Theme.Color.emptyFill
        checkView.contentMode = .scaleAspectFit
        contentView.addSubviews(photoView, checkView)
        photoView.snp.makeConstraints { $0.edges.equalToSuperview() }
        checkView.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(4.fit)
            make.trailing.equalToSuperview().offset(-4.fit)
            make.size.equalTo(20.fit)
        }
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
        contentView.layer.borderWidth = selected ? 2 : 0
        checkView.image = UIImage(named: selected ? "checkbox_inner_on" : "checkbox_inner_off")
        let inset: CGFloat = selected ? 2.fit : 4.fit
        checkView.snp.updateConstraints { make in
            make.top.equalToSuperview().offset(inset)
            make.trailing.equalToSuperview().offset(-inset)
        }
        guard self.identifier != identifier || photoView.image == nil else { return }
        self.identifier = identifier
        photoView.image = nil
        requestID = AssetImageLoader.shared.requestThumbnail(
            for: identifier,
            targetSize: CGSize(width: 120.fit, height: 120.fit)
        ) { [weak self] image in
            guard let self, self.identifier == identifier else { return }
            self.photoView.image = image
        }
    }
}

/// 底部 2~9 的版式按钮。张数不够时变淡，不能点。
private final class CollageLayoutCell: UICollectionViewCell {

    static let reuseID = "CollageLayoutCell"

    private let iconView = UIImageView()
    private let countLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.cornerRadius = 20.fit
        iconView.contentMode = .scaleAspectFit
        countLabel.textAlignment = .center
        let column = UIStackView(arrangedSubviews: [iconView, countLabel])
        column.axis = .vertical
        column.alignment = .center
        column.spacing = 4.fit
        contentView.addSubview(column)
        column.snp.makeConstraints { $0.center.equalToSuperview() }
        iconView.snp.makeConstraints { $0.size.equalTo(28.fit) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(count: Int, selected: Bool, available: Bool) {
        let name = selected ? "ic_collage_\(count)_active" : "ic_collage_\(count)"
        iconView.image = UIImage(named: name)
        if iconView.image == nil {
            print("[CollageSelect] \(name) 资源缺失")
        }
        countLabel.text = "\(count)"
        countLabel.font = selected ? Theme.Font.bold(12) : Theme.Font.medium(12)
        countLabel.textColor = selected ? Theme.Color.accent : Theme.Color.textSecondary
        contentView.backgroundColor = selected ? Theme.Color.accent.withAlphaComponent(0.1) : .clear
        contentView.alpha = available ? 1 : 0.38
        isUserInteractionEnabled = available
    }
}
