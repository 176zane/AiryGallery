//
//  CleanGridCell.swift
//  AiryGallery
//
//  清理二级页照片/视频单元格（对齐 Figma 754:6052）：
//  圆角 10、右上勾选、左上渐变 Best、左下体积胶囊；视频右下时长胶囊。
//

import UIKit
import SnapKit
import SwifterKnife

final class CleanGridCell: UICollectionViewCell {

    static let reuseID = "CleanGridCell"

    private let thumb = CleanThumbView()
    private let checkIcon = UIImageView()
    private let checkboxButton = UIButton(type: .custom)
    private let bestBadge = UIView()
    private let bestGradient = CAGradientLayer()
    private let bestStar = UIImageView()
    private let bestLabel = UILabel()
    private let sizeBadge = UIView()
    private let sizeLabel = UILabel()
    /// 大视频右下角时长胶囊
    private let durationBadge = UIView()
    private let durationLabel = UILabel()

    /// 点击复选框切换选中态回调
    var onToggle: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupUI() {
        contentView.clipsToBounds = true
        contentView.layer.cornerRadius = 10.fit
        contentView.backgroundColor = Theme.Color.separator

        thumb.clipsToBounds = true
        thumb.contentMode = .scaleAspectFill

        checkIcon.contentMode = .scaleAspectFit
        checkIcon.isUserInteractionEnabled = false

        checkboxButton.addTarget(self, action: #selector(tapCheckbox), for: .touchUpInside)

        // Best：蓝到紫的胶囊，白星 + 白字
        bestBadge.isHidden = true
        bestBadge.layer.cornerRadius = 9.fit
        bestBadge.clipsToBounds = true
        bestGradient.colors = [
            UIColor(hex: 0x7C9FFF).cgColor,
            UIColor(hex: 0xE28BFF).cgColor
        ]
        bestGradient.startPoint = CGPoint(x: 0, y: 0.5)
        bestGradient.endPoint = CGPoint(x: 1, y: 0.5)
        bestBadge.layer.insertSublayer(bestGradient, at: 0)

        bestStar.image = UIImage(named: "ic_best_star")?.withRenderingMode(.alwaysOriginal)
        bestStar.contentMode = .scaleAspectFit

        bestLabel.text = "Best".aglocal
        bestLabel.font = Theme.Font.heavy(10)
        bestLabel.textColor = .white

        bestBadge.addSubviews(bestStar, bestLabel)

        sizeBadge.backgroundColor = UIColor.white.withAlphaComponent(0.86)
        sizeBadge.layer.cornerRadius = 5.fit
        sizeBadge.clipsToBounds = true
        sizeLabel.font = Theme.Font.semibold(10)
        sizeLabel.textColor = Theme.Color.textPrimary
        sizeBadge.addSubview(sizeLabel)

        durationBadge.backgroundColor = UIColor.white.withAlphaComponent(0.86)
        durationBadge.layer.cornerRadius = 5.fit
        durationBadge.clipsToBounds = true
        durationBadge.isHidden = true
        durationLabel.font = Theme.Font.semibold(10)
        durationLabel.textColor = Theme.Color.textPrimary
        durationBadge.addSubview(durationLabel)

        contentView.addSubviews(thumb, checkIcon, checkboxButton, bestBadge, sizeBadge, durationBadge)

        thumb.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        checkIcon.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(4.fit)
            make.trailing.equalToSuperview().offset(-4.fit)
            make.size.equalTo(20.fit)
        }
        checkboxButton.snp.makeConstraints { make in
            make.top.trailing.equalToSuperview()
            make.size.equalTo(36.fit)
        }
        bestBadge.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(4.fit)
            make.top.equalToSuperview().offset(4.fit)
            make.height.equalTo(18.fit)
            // 给右上勾选留空，避免长文案挡住复选框
            make.trailing.lessThanOrEqualTo(checkIcon.snp.leading).offset(-4.fit)
        }
        bestStar.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(4.fit)
            make.centerY.equalToSuperview()
            make.size.equalTo(10.fit)
        }
        bestLabel.snp.makeConstraints { make in
            make.leading.equalTo(bestStar.snp.trailing).offset(2.fit)
            make.trailing.equalToSuperview().offset(-6.fit)
            make.centerY.equalToSuperview()
        }
        sizeBadge.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(4.fit)
            make.bottom.equalToSuperview().offset(-4.fit)
            make.trailing.lessThanOrEqualTo(durationBadge.snp.leading).offset(-4.fit)
        }
        sizeLabel.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(UIEdgeInsets(top: 2.fit, left: 5.fit, bottom: 2.fit, right: 5.fit))
        }
        durationBadge.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-4.fit)
            make.bottom.equalToSuperview().offset(-4.fit)
        }
        durationLabel.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(UIEdgeInsets(top: 2.fit, left: 5.fit, bottom: 2.fit, right: 5.fit))
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        bestGradient.frame = bestBadge.bounds
        bestGradient.cornerRadius = bestBadge.bounds.height / 2
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        thumb.prepareForReuse()
        setSelectedState(false)
        bestBadge.isHidden = true
        durationBadge.isHidden = true
        // 不在此处清空体积文案，避免复用间隙闪空
    }

    // MARK: - 配置

    func configure(with item: CleanAssetItem, selected: Bool, targetSize: CGSize) {
        thumb.configure(identifier: item.identifier, targetSize: targetSize)
        bestBadge.isHidden = !item.isBest
        let sizeText = Formatters.byteSize(item.byteSize)
        if sizeLabel.text != sizeText {
            sizeLabel.text = sizeText
        }
        if item.isVideo {
            durationBadge.isHidden = false
            let durationText = Formatters.duration(item.duration)
            if durationLabel.text != durationText {
                durationLabel.text = durationText
            }
        } else {
            durationBadge.isHidden = true
        }
        setSelectedState(selected)
    }

    func setSelectedState(_ selected: Bool) {
        UIView.performWithoutAnimation {
            self.checkIcon.image = UIImage(named: selected ? "checkbox_inner_on" : "checkbox_inner_off")
            self.checkIcon.isHidden = false
            self.contentView.layoutIfNeeded()
        }
    }

    @objc private func tapCheckbox() {
        onToggle?()
    }
}
