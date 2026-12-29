//
//  CleanSectionHeader.swift
//  AiryGallery
//
//  清理二级页分组头（对齐 Figma 754:6026）：
//  标题 Bold 12 主色，左右相对照片列再内缩 2。
//  未全选时 All 为半粗灰色；全选时 All 变为 Bold 强调色。勾选只作用于非 Best 项。
//

import UIKit
import SnapKit
import SwifterKnife

final class CleanSectionHeader: UICollectionReusableView {

    static let reuseID = "CleanSectionHeader"

    private let titleLabel = UILabel()
    private let allLabel = UILabel()
    private let checkIcon = UIImageView()
    private let tapControl = UIControl()

    /// 点击全选/取消回调，参数为 section
    var onToggleSelectAll: ((Int) -> Void)?
    private var section = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupUI() {
        titleLabel.font = Theme.Font.bold(12)
        titleLabel.textColor = Theme.Color.textPrimary

        allLabel.text = "All".aglocal
        allLabel.font = Theme.Font.semibold(12)
        allLabel.textColor = Theme.Color.textAll

        checkIcon.contentMode = .scaleAspectFit

        tapControl.addTarget(self, action: #selector(tapSelect), for: .touchUpInside)

        addSubviews(titleLabel, allLabel, checkIcon, tapControl)
        // 分组头已经跟着 section 内容区内缩到照片列，这里只再留设计稿的 2pt。
        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(2.fit)
            make.top.equalToSuperview().offset(13.fit)
            make.height.equalTo(20.fit)
            make.trailing.lessThanOrEqualTo(checkIcon.snp.leading).offset(-8.fit)
        }
        allLabel.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-2.fit)
            make.centerY.equalTo(titleLabel)
        }
        checkIcon.snp.makeConstraints { make in
            make.trailing.equalTo(allLabel.snp.leading).offset(-4.fit)
            make.centerY.equalTo(titleLabel)
            make.size.equalTo(20.fit)
        }
        tapControl.snp.makeConstraints { make in
            make.leading.equalTo(checkIcon.snp.leading).offset(-8.fit)
            make.trailing.equalTo(allLabel.snp.trailing).offset(8.fit)
            make.top.bottom.equalToSuperview()
        }
    }

    func configure(title: String, allSelected: Bool, section: Int) {
        self.section = section
        titleLabel.text = title
        checkIcon.image = UIImage(named: allSelected ? "checkbox_on" : "checkbox_off")
        allLabel.font = allSelected ? Theme.Font.bold(12) : Theme.Font.semibold(12)
        allLabel.textColor = allSelected ? Theme.Color.accent : Theme.Color.textAll
    }

    @objc private func tapSelect() {
        onToggleSelectAll?(section)
    }
}
