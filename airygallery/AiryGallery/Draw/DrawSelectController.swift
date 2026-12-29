//
//  DrawSelectController.swift
//  AiryGallery
//
//  涂鸦选图页（对齐 Figma 907:9946 / 907:9691）。
//  只能选一张。选中后底部出现「去涂鸦」，再进入绘制页。
//

import UIKit
import Photos
import SnapKit
import SwifterKnife

final class DrawSelectController: UIViewController {

    private var assets: [PHAsset] = []
    private var selectedID: String?
    private var isLoadingImage = false

    private var photos: UICollectionView!
    private let goButton = UIButton(type: .custom)
    /// 按钮的滑动容器。本身不接收点击，避免挡住网格。
    private let goBar = UIView()
    /// 按钮下方的底部渐变，和底栏用的是同一张 mask_nav。
    private let goMask = UIImageView(image: UIImage(named: "mask_nav"))
    private var goBottomConstraint: Constraint?
    private var isGoBarVisible = false
    private let emptyLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .large)

    /// 收起时相对 safeArea 底边的正偏移，保证按钮整段滑出屏幕。
    private var goHiddenBottomOffset: CGFloat {
        58.fit + 8.fit + 24.fit
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupBackground()
        setupChrome()
        setupGoButton()
        setupGrid()
        setupEmpty()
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
        title.text = "Select 1 Photo".aglocal
        title.font = Theme.Font.bold(20)
        title.textColor = Theme.Color.textPrimary
        title.textAlignment = .center
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.7

        let balance = UIView()
        view.addSubviews(back, title, balance)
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
        title.snp.makeConstraints { make in
            make.leading.equalTo(back.snp.trailing).offset(8.fit)
            make.trailing.equalTo(balance.snp.leading).offset(-8.fit)
            make.centerY.equalTo(back)
        }
    }

    private func setupGoButton() {
        goButton.setTitle("Go to Draw".aglocal, for: .normal)
        goButton.setTitleColor(.white, for: .normal)
        goButton.titleLabel?.font = Theme.Font.bold(16)
        if let image = UIImage(named: "btn_l")?.resizableImage(
            withCapInsets: UIEdgeInsets(top: 18, left: 40, bottom: 18, right: 40),
            resizingMode: .stretch) {
            goButton.setBackgroundImage(image, for: .normal)
        } else {
            goButton.backgroundColor = Theme.Color.accent
            goButton.layer.cornerRadius = 29.fit
            print("[DrawSelect] btn_l 资源缺失，去涂鸦按钮改用纯色")
        }
        goButton.addTarget(self, action: #selector(goDraw), for: .touchUpInside)

        // mask_nav 是 390×114 的底部渐变，铺在按钮下面，点击要落到照片上。
        goMask.contentMode = .scaleToFill
        goMask.isUserInteractionEnabled = false
        goMask.alpha = 0
        if goMask.image == nil {
            print("[DrawSelect] mask_nav 资源缺失，底部遮罩不会显示")
        }

        goBar.backgroundColor = .clear
        goBar.isUserInteractionEnabled = false
        view.addSubviews(goMask, goBar)
        goBar.addSubview(goButton)
        goButton.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        goBar.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(32.fit)
            make.trailing.equalToSuperview().offset(-32.fit)
            make.height.equalTo(58.fit)
            // 初始收在屏幕外，选中照片后再弹上来。
            goBottomConstraint = make.bottom.equalTo(view.safeAreaLayoutGuide)
                .offset(goHiddenBottomOffset).constraint
        }
        goMask.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.height.equalTo(114.fit)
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
        collection.contentInset.bottom = 16.fit
        collection.dataSource = self
        collection.delegate = self
        collection.register(DrawPhotoCell.self, forCellWithReuseIdentifier: DrawPhotoCell.reuseID)
        photos = collection
        view.addSubview(collection)
        collection.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.top.equalTo(view.safeAreaLayoutGuide).offset((44 + 20).fit)
            make.bottom.equalTo(view.safeAreaLayoutGuide)
        }
        view.bringSubviewToFront(goMask)
        view.bringSubviewToFront(goBar)
    }

    private func setupEmpty() {
        emptyLabel.text = "No photos detected yet.".aglocal
        emptyLabel.font = Theme.Font.semibold(16)
        emptyLabel.textColor = UIColor(hex: 0x83A0DB)
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true
        view.addSubview(emptyLabel)
        emptyLabel.snp.makeConstraints { make in
            make.center.equalTo(photos)
            make.leading.trailing.equalTo(photos)
        }

        spinner.hidesWhenStopped = true
        spinner.color = Theme.Color.accent
        view.addSubview(spinner)
        spinner.snp.makeConstraints { $0.center.equalToSuperview() }
        view.bringSubviewToFront(spinner)
    }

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
                self.assets = list
                self.emptyLabel.isHidden = !list.isEmpty
                self.photos.reloadData()
            }
        }
    }

    /// 有选中时按钮从底部弹出，取消选中时滑出屏幕。动画和清理二级页的删除栏一致。
    private func updateGoButton(animated: Bool = true) {
        let visible = selectedID != nil
        // 内边距立刻改，不跟按钮一起动画，避免格子跟着挤一下。
        UIView.performWithoutAnimation {
            self.photos.contentInset.bottom = visible ? 100.fit : 16.fit
            self.photos.scrollIndicatorInsets.bottom = self.photos.contentInset.bottom
            self.photos.layoutIfNeeded()
        }
        setGoBarVisible(visible, animated: animated)
    }

    private func setGoBarVisible(_ visible: Bool, animated: Bool) {
        if visible == isGoBarVisible {
            goBar.isUserInteractionEnabled = visible
            return
        }
        isGoBarVisible = visible
        goBottomConstraint?.update(offset: visible ? -8.fit : goHiddenBottomOffset)
        goBar.isUserInteractionEnabled = visible

        let animations = {
            self.view.layoutIfNeeded()
            self.goMask.alpha = visible ? 1 : 0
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

    private func reloadPhoto(id: String?) {
        guard let id, let item = assets.firstIndex(where: { $0.localIdentifier == id }) else { return }
        let path = IndexPath(item: item, section: 0)
        guard let cell = photos.cellForItem(at: path) as? DrawPhotoCell else { return }
        cell.configure(identifier: id, selected: id == selectedID)
    }

    @objc private func goBack() {
        navigationController?.popViewController(animated: true)
    }

    @objc private func goDraw() {
        guard !isLoadingImage, let selectedID,
              let asset = assets.first(where: { $0.localIdentifier == selectedID }) else { return }
        isLoadingImage = true
        goButton.isEnabled = false
        spinner.startAnimating()
        loadFullImage(asset) { [weak self] image in
            guard let self else { return }
            self.spinner.stopAnimating()
            self.isLoadingImage = false
            self.goButton.isEnabled = true
            guard let image else {
                self.showToast("Couldn't load the photo. Please try again.".aglocal)
                print("[DrawSelect] 原图加载失败: \(selectedID)")
                return
            }
            let editor = DrawEditorController(image: image)
            self.navigationController?.pushViewController(editor, animated: true)
        }
    }

    /// 只要一次非降级结果。失败或取消时回调 nil。
    private func loadFullImage(_ asset: PHAsset, completion: @escaping (UIImage?) -> Void) {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        var finished = false
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: PHImageManagerMaximumSize,
            contentMode: .aspectFit,
            options: options
        ) { image, info in
            DispatchQueue.main.async {
                if finished { return }
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if degraded { return }
                finished = true
                completion(image)
            }
        }
    }
}

extension DrawSelectController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        assets.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: DrawPhotoCell.reuseID, for: indexPath) as! DrawPhotoCell
        let asset = assets[indexPath.item]
        cell.configure(identifier: asset.localIdentifier, selected: asset.localIdentifier == selectedID)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let side = floor((collectionView.bounds.width - 8.fit * 2) / 3)
        return CGSize(width: max(side, 0), height: max(side, 0))
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard assets.indices.contains(indexPath.item) else { return }
        let id = assets[indexPath.item].localIdentifier
        let previous = selectedID
        selectedID = previous == id ? nil : id
        reloadPhoto(id: previous)
        reloadPhoto(id: selectedID)
        updateGoButton()
    }
}

/// 涂鸦选图格子。选中加蓝边和勾。
private final class DrawPhotoCell: UICollectionViewCell {

    static let reuseID = "DrawPhotoCell"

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
