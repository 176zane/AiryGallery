//
//  CleanStorageCard.swift
//  AiryGallery
//
//  首页存储卡（Figma 清理页 storage）：
//  背景切图 + 已用/总量 + 渐变进度 + 照片 / 视频 / 截图占用。
//

import UIKit
import SnapKit
import SwifterKnife

final class CleanStorageCard: UIView {

    private let backgroundImage = UIImageView(image: UIImage(named: "bg_card_clean_storage"))
    private let iconView = UIImageView(image: UIImage(named: "ic_clean_storage"))
    private let titleLabel = UILabel()
    private let usedLabel = UILabel()
    private let totalLabel = UILabel()
    private let percentLabel = UILabel()
    private let progressTrack = UIView()
    private let progressFill = CleanProgressFill()
    private var progressFillWidth: Constraint?

    private let photoStat = CleanMediaStat(iconName: "ic_clean_storage_photo", title: "Photos".aglocal)
    private let videoStat = CleanMediaStat(iconName: "ic_clean_storage_video", title: "Videos".aglocal)
    private let screenshotStat = CleanMediaStat(iconName: "ic_clean_storage_phone", title: "Screenshots".aglocal)

    /// 最近一次有效占用比例，layout 完成后用来铺进度条
    private var usageRatio: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupUI() {
        clipsToBounds = false

        // 切图比内容区更高，云和星星会向下溢出到卡片间距里
        backgroundImage.contentMode = .scaleToFill
        iconView.contentMode = .scaleAspectFit

        titleLabel.text = "Storage".aglocal
        titleLabel.font = Theme.Font.semibold(12)
        titleLabel.textColor = Theme.Color.textPrimary

        usedLabel.font = Theme.Font.bold(24)
        usedLabel.textColor = Theme.Color.accent
        usedLabel.text = "--"

        totalLabel.font = Theme.Font.medium(14)
        totalLabel.textColor = Theme.Color.textSecondary
        totalLabel.text = ""

        percentLabel.font = Theme.Font.bold(12)
        percentLabel.textColor = Theme.Color.accent
        percentLabel.textAlignment = .right
        percentLabel.text = "--"

        progressTrack.backgroundColor = Theme.Color.progressTrack
        progressTrack.layer.cornerRadius = 6.fit
        // 边框画在轨道上。彩色条是后面加上的兄弟视图，盖住有进度的那段边框。
        progressTrack.layer.borderWidth = 1
        progressTrack.layer.borderColor = Theme.Color.progressBorder.cgColor
        progressTrack.clipsToBounds = false

        let capacityRow = UIStackView(arrangedSubviews: [usedLabel, totalLabel])
        capacityRow.axis = .horizontal
        capacityRow.alignment = .lastBaseline
        capacityRow.spacing = 8.fit

        let mediaRow = UIStackView(arrangedSubviews: [photoStat, videoStat, screenshotStat])
        mediaRow.axis = .horizontal
        mediaRow.distribution = .fillEqually
        mediaRow.alignment = .center

        addSubviews(backgroundImage, iconView, titleLabel, capacityRow,
                    progressTrack, progressFill, percentLabel, mediaRow)

        // 背景图按设计稿 390×206，相对 342×186 的内容区居中偏上
        backgroundImage.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalToSuperview()
            make.width.equalTo(390.fit)
            make.height.equalTo(206.fit)
        }
        iconView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(20.fit)
            make.top.equalToSuperview().offset(38.fit)
            make.size.equalTo(20.fit)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalTo(iconView.snp.trailing).offset(6.fit)
            make.centerY.equalTo(iconView)
        }
        capacityRow.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(20.fit)
            make.top.equalToSuperview().offset(66.fit)
            make.trailing.lessThanOrEqualToSuperview().offset(-20.fit)
        }
        percentLabel.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-20.fit)
            make.centerY.equalTo(progressTrack)
        }
        progressTrack.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(20.fit)
            make.trailing.equalTo(percentLabel.snp.leading).offset(-8.fit)
            make.top.equalToSuperview().offset(108.fit)
            make.height.equalTo(12.fit)
        }
        // 和轨道外沿对齐，画在轨道上面，这样进度经过的上边和下边都看不到描边。
        progressFill.snp.makeConstraints { make in
            make.leading.top.bottom.equalTo(progressTrack)
            progressFillWidth = make.width.equalTo(0).constraint
        }
        mediaRow.snp.makeConstraints { make in
            // 与上面的图标、容量、进度条左缘对齐
            make.leading.equalToSuperview().offset(20.fit)
            make.trailing.equalToSuperview().offset(-20.fit)
            make.top.equalToSuperview().offset(136.fit)
            make.height.equalTo(34.fit)
        }

        snp.makeConstraints { make in
            make.height.equalTo(186.fit)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        applyProgressWidth(animated: false)
    }

    /// 用分析快照刷新容量。设备空间在分类一开始就有，不必等五个分类都跑完。
    func update(with snapshot: CleanSnapshot, analyzing: Bool) {
        let total = snapshot.totalDeviceBytes
        let used = snapshot.usedDeviceBytes
        if total > 0 {
            usedLabel.text = Formatters.displayByteSize(used)
            totalLabel.text = totalCapacityText(Formatters.displayByteSize(total))
            usageRatio = CGFloat(min(max(Double(used) / Double(total), 0), 1))
            percentLabel.text = "%d%%".aglocalFormat(with: Int((usageRatio * 100).rounded()))
        } else {
            usedLabel.text = "--"
            totalLabel.text = ""
            usageRatio = 0
            percentLabel.text = "--"
        }
        if snapshot.mediaBytesReady {
            photoStat.setBytes(snapshot.photoBytes)
            videoStat.setBytes(snapshot.videoBytes)
            screenshotStat.setBytes(snapshot.screenshotBytes)
        } else {
            photoStat.setBytes(nil)
            videoStat.setBytes(nil)
            screenshotStat.setBytes(nil)
        }
        applyProgressWidth(animated: true)
    }

    /// 相册被拒绝时不读相册：已用和三类张数显示为 0，总量仍用设备容量。
    func showLockedPlaceholder() {
        let total = CleanScanEngine.deviceStorage().total
        usedLabel.text = "0 GB".aglocal
        totalLabel.text = totalCapacityText(total > 0
            ? Formatters.displayByteSize(total)
            : "0 GB".aglocal)
        usageRatio = 0
        percentLabel.text = "%d%%".aglocalFormat(with: 0)
        photoStat.setBytes(0)
        videoStat.setBytes(0)
        screenshotStat.setBytes(0)
        applyProgressWidth(animated: false)
    }

    /// 已用和总量并排。从左到右是「12 GB / 128 GB」。
    /// 阿拉伯语整行从右往左排，斜杠要跟在总量后面，否则会读成斜杠在数字前面。
    private func totalCapacityText(_ totalText: String) -> String {
        let code = Bundle.main.preferredLocalizations.first ?? ""
        guard code.hasPrefix("ar") else {
            return "/ %@".aglocalFormat(with: totalText)
        }
        return "%@ / ".aglocalFormat(with: totalText)
    }

    private func applyProgressWidth(animated: Bool) {
        let width = progressTrack.bounds.width * usageRatio
        progressFillWidth?.update(offset: width)
        let changes = { self.layoutIfNeeded() }
        if animated {
            UIView.animate(withDuration: 0.35, animations: changes)
        } else {
            changes()
        }
    }
}

// MARK: - 渐变进度

/// 进度填充。从左到右：蓝、紫、粉、橙、黄，铺在当前进度宽度上。
private final class CleanProgressFill: UIView {

    private let gradient = CAGradientLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        gradient.colors = [
            UIColor(hex: 0x9FCDFF).cgColor,
            UIColor(hex: 0x94AEFF).cgColor,
            UIColor(hex: 0x8D8EFE).cgColor,
            UIColor(hex: 0xC494FF).cgColor,
            UIColor(hex: 0xF899FD).cgColor,
            UIColor(hex: 0xFCB7B7).cgColor,
            UIColor(hex: 0xFFD771).cgColor
        ]
        gradient.locations = [0, 0.16, 0.33, 0.5, 0.66, 0.83, 1]
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        gradient.cornerRadius = 6
        layer.addSublayer(gradient)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradient.frame = bounds
        gradient.cornerRadius = bounds.height / 2
    }
}

// MARK: - 照片 / 视频 / 截图

private final class CleanMediaStat: UIView {

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let sizeLabel = UILabel()

    init(iconName: String, title: String) {
        super.init(frame: .zero)
        iconView.image = UIImage(named: iconName)
        iconView.contentMode = .scaleAspectFit

        titleLabel.text = title
        titleLabel.font = Theme.Font.medium(10)
        titleLabel.textColor = Theme.Color.textSecondary

        sizeLabel.font = Theme.Font.bold(12)
        sizeLabel.textColor = Theme.Color.textPrimary
        sizeLabel.text = "--"

        let textColumn = UIStackView(arrangedSubviews: [titleLabel, sizeLabel])
        textColumn.axis = .vertical
        textColumn.spacing = 1
        textColumn.alignment = .leading

        addSubviews(iconView, textColumn)
        iconView.snp.makeConstraints { make in
            make.leading.centerY.equalToSuperview()
            make.size.equalTo(22.fit)
        }
        textColumn.snp.makeConstraints { make in
            make.leading.equalTo(iconView.snp.trailing).offset(6.fit)
            make.trailing.lessThanOrEqualToSuperview()
            make.centerY.equalToSuperview()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 传入 nil 表示体积还没算完，先显示占位，不算成 0 KB。
    func setBytes(_ bytes: Int64?) {
        if let bytes {
            sizeLabel.text = Formatters.displayByteSize(bytes)
        } else {
            sizeLabel.text = "--"
        }
    }
}
