//
//  SkyCategoryCard.swift
//  AiryGallery
//
//  天空分类卡片。规则和清理页一样，但版式按设计稿分三种：
//  宽卡横排 3 张，四宫格，并排 2 张。
//  分析中没结果播 scanLoading；扫完仍没有则显示空文案；有结果只改这一张。
//

import UIKit
import Photos
import SnapKit
import SwifterKnife
import Lottie

final class SkyCategoryCard: UIView {

    let kind: SkyKind
    var onTap: ((SkyKind) -> Void)?

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let countLabel = UILabel()
    private let chevron = UIImageView(image: UIImage(named: "ic_enter"))
    private let media = UIView()
    private let emptyLabel = UILabel()
    private var slots: [SkyPreviewSlot] = []
    private var scanLottie: LottieAnimationView?

    init(kind: SkyKind) {
        self.kind = kind
        super.init(frame: .zero)
        setupUI()
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 不给路径时，系统每帧都要按卡片内容（含预览图）离屏算一遍阴影，滑动会掉帧。
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius).cgPath
    }

    private func setupUI() {
        backgroundColor = UIColor.white.withAlphaComponent(0.9)
        layer.cornerRadius = 24.fit
        layer.borderWidth = 1
        layer.borderColor = UIColor.white.cgColor
        layer.shadowColor = UIColor(hex: 0x5B8ED5).cgColor
        layer.shadowOpacity = 0.15
        layer.shadowRadius = 10.fit
        layer.shadowOffset = CGSize(width: 0, height: 8.fit)

        iconView.image = UIImage(named: kind.iconName)
        iconView.contentMode = .scaleAspectFit
        titleLabel.text = kind.title
        titleLabel.textColor = Theme.Color.textPrimary
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7
        countLabel.textColor = Theme.Color.textSecondary
        chevron.contentMode = .scaleAspectFit

        emptyLabel.text = "No photos detected yet.".aglocal
        emptyLabel.textColor = Theme.Color.emptyText
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true

        media.layer.cornerRadius = 10.fit
        media.clipsToBounds = true
        media.backgroundColor = Theme.Color.emptyFill

        addSubviews(iconView, titleLabel, countLabel, chevron, media)
        media.addSubview(emptyLabel)
        buildSlots()

        let wide = kind.style == .wide
        titleLabel.font = Theme.Font.bold(wide ? 16 : 12)
        countLabel.font = Theme.Font.medium(wide ? 12 : 10)
        emptyLabel.font = Theme.Font.medium(wide ? 14 : 12)

        iconView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(11.fit)
            make.top.equalToSuperview().offset(11.fit)
            make.size.equalTo((wide ? 30 : 26).fit)
        }
        if wide {
            titleLabel.snp.makeConstraints { make in
                make.leading.equalTo(iconView.snp.trailing).offset(8.fit)
                make.centerY.equalTo(iconView)
            }
            countLabel.snp.makeConstraints { make in
                make.centerY.equalTo(iconView)
                make.leading.greaterThanOrEqualTo(titleLabel.snp.trailing).offset(8.fit)
            }
            chevron.snp.makeConstraints { make in
                make.leading.equalTo(countLabel.snp.trailing).offset(8.fit)
                make.trailing.equalToSuperview().offset(-14.fit)
                make.centerY.equalTo(iconView)
                make.width.equalTo(8.fit)
                make.height.equalTo(16.fit)
            }
        } else {
            titleLabel.snp.makeConstraints { make in
                make.leading.equalTo(iconView.snp.trailing).offset(6.fit)
                make.top.equalToSuperview().offset(11.fit)
                make.trailing.lessThanOrEqualTo(chevron.snp.leading).offset(-4.fit)
            }
            countLabel.snp.makeConstraints { make in
                make.leading.equalTo(titleLabel)
                make.top.equalTo(titleLabel.snp.bottom).offset(4.fit)
                make.trailing.lessThanOrEqualTo(chevron.snp.leading).offset(-4.fit)
            }
            chevron.snp.makeConstraints { make in
                make.trailing.equalToSuperview().offset(-12.fit)
                make.top.equalToSuperview().offset(11.fit)
                make.width.equalTo(8.fit)
                make.height.equalTo(16.fit)
            }
        }

        let mediaHeight: CGFloat
        let cardHeight: CGFloat
        switch kind.style {
        case .wide:
            mediaHeight = 76
            cardHeight = 140
        case .quad:
            mediaHeight = 112
            cardHeight = 180
        case .pair:
            mediaHeight = 86
            cardHeight = 154
        }
        media.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(11.fit)
            make.trailing.equalToSuperview().offset(-11.fit)
            make.top.equalToSuperview().offset((wide ? 51 : 55).fit)
            make.height.equalTo(mediaHeight.fit)
        }
        emptyLabel.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.leading.greaterThanOrEqualToSuperview().offset(8.fit)
            make.trailing.lessThanOrEqualToSuperview().offset(-8.fit)
        }
        snp.makeConstraints { make in
            make.height.equalTo(cardHeight.fit)
        }
    }

    private func buildSlots() {
        let count = kind.previewLimit
        slots = (0..<count).map { _ in SkyPreviewSlot() }
        slots.forEach {
            $0.isHidden = true
            media.addSubview($0)
        }

        // 按满格时的尺寸钉死每个位置。隐藏空位时约束还在，剩下的图不会被拉大。
        switch kind.style {
        case .wide:
            pinGrid(columns: 3, rows: 1, spacing: 6.fit)
        case .quad:
            pinGrid(columns: 2, rows: 2, spacing: 4.fit)
        case .pair:
            pinGrid(columns: 2, rows: 1, spacing: 4.fit)
        }
    }

    /// 把预览格按列数、行数均分，位置相对整块预览区固定。
    private func pinGrid(columns: Int, rows: Int, spacing: CGFloat) {
        let columnCount = CGFloat(columns)
        let rowCount = CGFloat(rows)
        let widthInset = spacing * (columnCount - 1) / columnCount
        let heightInset = spacing * (rowCount - 1) / rowCount
        for (index, slot) in slots.enumerated() {
            let column = index % columns
            let row = index / columns
            slot.snp.makeConstraints { make in
                make.width.equalToSuperview().multipliedBy(1 / columnCount).offset(-widthInset)
                make.height.equalToSuperview().multipliedBy(1 / rowCount).offset(-heightInset)
                if column == 0 {
                    make.leading.equalToSuperview()
                } else {
                    make.leading.equalTo(slots[index - 1].snp.trailing).offset(spacing)
                }
                if row == 0 {
                    make.top.equalToSuperview()
                } else {
                    make.top.equalTo(slots[index - columns].snp.bottom).offset(spacing)
                }
            }
        }
    }

    func update(identifiers: [String], count: Int, scanning: Bool, settled: Bool) {
        countLabel.text = "%d Pics".aglocalFormat(with: count)
        let showItems = !identifiers.isEmpty
        let showLoading = scanning && !showItems
        let showMessage = settled && !showItems

        emptyLabel.isHidden = !showMessage
        media.backgroundColor = showItems ? .clear : Theme.Color.emptyFill
        updateScanLottie(visible: showLoading)

        // 最多铺满格子数。少图时只显示有图的格子，空位不占视觉，尺寸仍按满格计算。
        let visibleCount = min(identifiers.count, slots.count)
        for (index, slot) in slots.enumerated() {
            guard showItems, index < visibleCount else {
                slot.isHidden = true
                slot.clear()
                continue
            }
            slot.isHidden = false
            slot.configure(identifier: identifiers[index])
        }
    }

    private func updateScanLottie(visible: Bool) {
        if visible {
            if scanLottie == nil {
                guard let path = Lotties.scanLoading.path else {
                    print("[SkyCategoryCard] scanLoading 资源缺失，类别=\(kind.rawValue)")
                    return
                }
                let lottie = LottieAnimationView(filePath: path)
                lottie.loopMode = .loop
                lottie.contentMode = .scaleAspectFit
                lottie.backgroundBehavior = .pauseAndRestore
                media.addSubview(lottie)
                lottie.snp.makeConstraints { make in
                    make.center.equalToSuperview()
                    make.size.equalTo(48.fit)
                }
                scanLottie = lottie
            }
            guard let scanLottie else { return }
            scanLottie.isHidden = false
            media.bringSubviewToFront(scanLottie)
            if !scanLottie.isAnimationPlaying {
                scanLottie.play()
            }
        } else {
            scanLottie?.stop()
            scanLottie?.isHidden = true
        }
    }

    @objc private func handleTap() {
        onTap?(kind)
    }
}

private final class SkyPreviewSlot: UIView {

    private let imageView = UIImageView()
    private let playView = UIImageView(image: UIImage(named: "btn_scan_video"))
    private var identifier: String?
    private var requestID: PHImageRequestID?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        layer.cornerRadius = 10.fit
        backgroundColor = Theme.Color.emptyFill
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        playView.contentMode = .scaleAspectFit
        playView.isHidden = true
        playView.isUserInteractionEnabled = false
        if playView.image == nil {
            print("[SkyCategoryCard] btn_scan_video 资源缺失，视频播放按钮不显示")
        }
        addSubviews(imageView, playView)
        imageView.snp.makeConstraints { $0.edges.equalToSuperview() }
        playView.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(20.fit)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func clear() {
        identifier = nil
        if let requestID {
            AssetImageLoader.shared.cancel(requestID)
            self.requestID = nil
        }
        imageView.image = nil
        playView.isHidden = true
    }

    func configure(identifier: String) {
        // 同一张还在取图时不要取消重来。首页每 0.5 秒刷新一次，取消会把预览永远卡在半路上。
        // 也不再重查 PHAsset：每次刷新都查一遍，扫描期间主线程会一直被相册数据库占着。
        if self.identifier == identifier, imageView.image != nil || requestID != nil { return }
        if let requestID {
            AssetImageLoader.shared.cancel(requestID)
        }
        self.identifier = identifier
        imageView.image = nil
        guard let asset = AssetImageLoader.shared.asset(for: identifier) else {
            playView.isHidden = true
            requestID = nil
            return
        }
        playView.isHidden = asset.mediaType != .video
        // 传点数。loader 内部会乘屏幕倍数，这里再乘一次图会大 9 倍，滑动时解码和缩放都很重。
        let side = max(bounds.width, bounds.height, 54)
        requestID = AssetImageLoader.shared.requestThumbnail(
            for: asset,
            targetSize: CGSize(width: side, height: side)
        ) { [weak self] image in
            guard let self, self.identifier == identifier else { return }
            if let image {
                self.imageView.image = image
            } else {
                // 失败后清掉请求号，下一次 0.5 秒刷新才会再要这张预览。
                self.requestID = nil
            }
        }
    }
}
