//
//  CleanEntryCard.swift
//  AiryGallery
//
//  首页分类入口。五张卡片用同一套规则，但每张只看自己的进度：
//  1. 还没开始分析：一整块浅底，不显示「暂未检测到照片」
//  2. 分析一开始，还没有自己的结果：在同一块浅底上播 scanLoading
//  3. 这一类一旦有结果：只改这一张，浅底隐藏，改成等宽小图框再载入图片
//  4. 这一类分析结束且没有结果：浅底上再显示「暂未检测到照片」
//  别的卡片出结果或结束，不会改这一张的状态。
//  wide：重复照片，最多 4 张。compact：其余分类，最多 3 张。
//

import UIKit
import Photos
import SnapKit
import SwifterKnife
import Lottie

final class CleanEntryCard: UIView {

    enum Style {
        /// 重复照片通栏
        case wide
        /// 半宽卡片
        case compact
    }

    let category: CleanKind
    var onTap: ((CleanKind) -> Void)?

    private let style: Style
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let sizeLabel = UILabel()
    private let chevron = UIImageView(image: UIImage(named: "ic_enter"))
    private let thumbRow = UIView()
    private let thumbStack = UIStackView()
    private let emptyLabel = UILabel()
    private var slots: [CleanPreviewSlot] = []
    private var scanLottie: LottieAnimationView?

    init(category: CleanKind, style: Style) {
        self.category = category
        self.style = style
        super.init(frame: .zero)
        setupUI()
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)
        isUserInteractionEnabled = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupUI() {
        backgroundColor = UIColor.white.withAlphaComponent(0.9)
        layer.cornerRadius = 24.fit
        layer.borderWidth = 1
        layer.borderColor = UIColor.white.cgColor
        layer.shadowColor = UIColor(hex: 0x5B8ED5).cgColor
        layer.shadowOpacity = 0.15
        layer.shadowRadius = 10.fit
        layer.shadowOffset = CGSize(width: 0, height: 8.fit)

        iconView.image = UIImage(named: category.iconName)
        iconView.contentMode = .scaleAspectFit

        titleLabel.text = category.title
        titleLabel.textColor = Theme.Color.textPrimary
        titleLabel.font = Theme.Font.bold(style == .wide ? 16 : 12)
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7

        sizeLabel.font = Theme.Font.medium(style == .wide ? 12 : 10)
        sizeLabel.textColor = Theme.Color.textSecondary
        sizeLabel.text = Formatters.displayByteSize(0)

        chevron.contentMode = .scaleAspectFit

        thumbStack.axis = .horizontal
        thumbStack.spacing = (style == .wide ? 6 : 4).fit
        // 小图框按满排时的单格宽度固定，不足满排时靠左，不会被拉成整条
        thumbStack.distribution = .fill
        thumbStack.alignment = .fill
        thumbStack.isHidden = true

        let slotCount = style == .wide ? 4 : 3
        for _ in 0..<slotCount {
            let slot = CleanPreviewSlot()
            slots.append(slot)
            thumbStack.addArrangedSubview(slot)
        }

        emptyLabel.text = "No photos detected yet.".aglocal
        emptyLabel.font = Theme.Font.medium(style == .wide ? 14 : 12)
        emptyLabel.textColor = Theme.Color.emptyText
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true

        thumbRow.layer.cornerRadius = 10.fit
        thumbRow.clipsToBounds = true
        thumbRow.backgroundColor = Theme.Color.emptyFill

        addSubviews(iconView, titleLabel, sizeLabel, chevron, thumbRow)
        thumbRow.addSubviews(thumbStack, emptyLabel)

        let iconSide: CGFloat = style == .wide ? 30 : 24
        iconView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(12.fit)
            make.top.equalToSuperview().offset(12.fit)
            make.size.equalTo(iconSide.fit)
        }
        if style == .wide {
            titleLabel.snp.makeConstraints { make in
                make.leading.equalTo(iconView.snp.trailing).offset(8.fit)
                make.centerY.equalTo(iconView)
            }
            sizeLabel.snp.makeConstraints { make in
                make.centerY.equalTo(iconView)
                make.leading.greaterThanOrEqualTo(titleLabel.snp.trailing).offset(8.fit)
            }
        } else {
            titleLabel.snp.makeConstraints { make in
                make.leading.equalTo(iconView.snp.trailing).offset(6.fit)
                make.top.equalToSuperview().offset(12.fit)
                make.trailing.lessThanOrEqualTo(chevron.snp.leading).offset(-4.fit)
            }
            sizeLabel.snp.makeConstraints { make in
                make.leading.equalTo(titleLabel)
                make.top.equalTo(titleLabel.snp.bottom).offset(4.fit)
                make.trailing.lessThanOrEqualTo(chevron.snp.leading).offset(-4.fit)
            }
        }
        chevron.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-14.fit)
            make.centerY.equalTo(style == .wide ? iconView : titleLabel)
            make.width.equalTo(8.fit)
            make.height.equalTo(16.fit)
            if style == .wide {
                make.leading.equalTo(sizeLabel.snp.trailing).offset(8.fit)
            }
        }
        thumbRow.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(12.fit)
            make.trailing.equalToSuperview().offset(-12.fit)
            make.top.equalToSuperview().offset((style == .wide ? 52 : 56).fit)
            make.height.equalTo((style == .wide ? 74 : 68).fit)
        }
        thumbStack.snp.makeConstraints { make in
            make.leading.top.bottom.equalToSuperview()
            make.trailing.lessThanOrEqualToSuperview()
        }
        let spacing = (style == .wide ? 6 : 4).fit
        let widthOffset = -spacing * CGFloat(slotCount - 1) / CGFloat(slotCount)
        for slot in slots {
            slot.snp.makeConstraints { make in
                make.width.equalTo(thumbRow.snp.width)
                    .multipliedBy(1.0 / CGFloat(slotCount))
                    .offset(widthOffset)
            }
        }
        emptyLabel.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.leading.greaterThanOrEqualToSuperview().offset(8.fit)
            make.trailing.lessThanOrEqualToSuperview().offset(-8.fit)
        }
        snp.makeConstraints { make in
            make.height.equalTo((style == .wide ? 138 : 136).fit)
        }
    }

    /// - Parameters:
    ///   - isAnalyzing: 整轮分析已开始，且这一类的最终结果还没写完
    ///   - isSettled: 这一类本轮最终结果已经写出。没开始过时为 false，初始不展示空文案
    func update(with snapshot: CleanSnapshot, isAnalyzing: Bool, isSettled: Bool) {
        let bytes = category.byteSize(in: snapshot)
        sizeLabel.text = Formatters.displayByteSize(bytes)

        let ids = category.previewIdentifiers(in: snapshot, limit: slots.count)
        // 文案只在「这一类已经分析完，而且没有结果」时出现
        let showItems = !ids.isEmpty
        let showLoading = isAnalyzing && !showItems
        let showMessage = isSettled && !showItems && !showLoading

        emptyLabel.isHidden = !showMessage
        thumbStack.isHidden = !showItems
        // 大底只在「整块空态 / 分析中」保留；有图后只剩每张小框自己的圆角底
        thumbRow.backgroundColor = showItems ? .clear : Theme.Color.emptyFill
        updateScanLottie(visible: showLoading)

        guard showItems else { return }
        for (index, slot) in slots.enumerated() {
            if index < ids.count {
                slot.isHidden = false
                slot.configure(identifier: ids[index], showsPlay: category.isVideo)
            } else {
                slot.isHidden = true
                slot.showPlaceholder(showsPlay: false)
            }
        }
    }

    /// 分析中且还没有预览图时，在大底中央循环播放 scanLoading。资源缺失就只留浅底。
    private func updateScanLottie(visible: Bool) {
        if visible {
            if scanLottie == nil {
                guard let path = Lotties.scanLoading.path else {
                    print("[CleanEntryCard] scanLoading Lottie path missing, category=\(category.rawValue)")
                    return
                }
                let lottie = LottieAnimationView(filePath: path)
                lottie.loopMode = .loop
                lottie.contentMode = .scaleAspectFit
                lottie.backgroundBehavior = .pauseAndRestore
                thumbRow.addSubview(lottie)
                lottie.snp.makeConstraints { make in
                    make.center.equalToSuperview()
                    make.size.equalTo(48.fit)
                }
                scanLottie = lottie
            }
            guard let scanLottie else { return }
            scanLottie.isHidden = false
            thumbRow.bringSubviewToFront(scanLottie)
            if scanLottie.isAnimationPlaying == false {
                scanLottie.play()
            }
        } else {
            scanLottie?.stop()
            scanLottie?.isHidden = true
        }
    }

    @objc private func handleTap() {
        onTap?(category)
    }
}

// MARK: - 单张预览

private final class CleanPreviewSlot: UIView {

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

        addSubviews(imageView, playView)
        imageView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        playView.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(20.fit)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func showPlaceholder(showsPlay: Bool) {
        identifier = nil
        if let requestID {
            AssetImageLoader.shared.cancel(requestID)
            self.requestID = nil
        }
        imageView.image = nil
        backgroundColor = Theme.Color.emptyFill
        playView.isHidden = !showsPlay
    }

    /// 同一张图重复刷新时不重新请求，避免首页轮询把缩略图闪掉。
    func configure(identifier: String, showsPlay: Bool) {
        playView.isHidden = !showsPlay
        if self.identifier == identifier, imageView.image != nil { return }
        if let requestID {
            AssetImageLoader.shared.cancel(requestID)
        }
        self.identifier = identifier
        imageView.image = nil
        backgroundColor = Theme.Color.emptyFill
        let side = max(bounds.width, 44) * UIScreen.main.scale
        requestID = AssetImageLoader.shared.requestThumbnail(
            for: identifier,
            targetSize: CGSize(width: side, height: side)
        ) { [weak self] image in
            guard let self, self.identifier == identifier else { return }
            self.imageView.image = image
        }
    }
}
