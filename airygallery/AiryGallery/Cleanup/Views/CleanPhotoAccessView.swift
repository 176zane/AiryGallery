//
//  CleanPhotoAccessView.swift
//  AiryGallery
//
//  相册被拒绝时，清理页分类区换成这张授权空态（Figma 清理页-未授权）。
//

import UIKit
import SnapKit
import SwifterKnife

final class CleanPhotoAccessView: UIView {

    /// 点击「授予权限」。拒绝后只能去系统设置里打开。
    var onGrant: (() -> Void)?

    private let artwork = UIImageView(image: UIImage(named: "img_clean_photo_access"))
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let grantButton = CleanGrantButton()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupUI() {
        artwork.contentMode = .scaleAspectFit

        titleLabel.text = "Photo access required".aglocal
        titleLabel.font = Theme.Font.bold(20)
        titleLabel.textColor = Theme.Color.textPrimary
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0

        detailLabel.text = "All analysis stays on your device.".aglocal
            + "\n"
            + "Private & Secure.".aglocal
        detailLabel.font = Theme.Font.medium(14)
        detailLabel.textColor = Theme.Color.textSecondary
        detailLabel.textAlignment = .center
        detailLabel.numberOfLines = 0

        grantButton.addTarget(self, action: #selector(tapGrant), for: .touchUpInside)

        addSubviews(artwork, titleLabel, detailLabel, grantButton)

        artwork.snp.makeConstraints { make in
            make.top.centerX.equalToSuperview()
            make.width.equalTo(240.fit)
            make.height.equalTo(180.fit)
        }
        titleLabel.snp.makeConstraints { make in
            make.top.equalTo(artwork.snp.bottom).offset(4.fit)
            make.leading.trailing.equalToSuperview().inset(24.fit)
        }
        detailLabel.snp.makeConstraints { make in
            make.top.equalTo(titleLabel.snp.bottom).offset(8.fit)
            make.centerX.equalToSuperview()
            make.width.lessThanOrEqualTo(298.fit)
        }
        grantButton.snp.makeConstraints { make in
            make.top.equalTo(detailLabel.snp.bottom).offset(20.fit)
            make.centerX.equalToSuperview()
            make.width.equalTo(220.fit)
            make.height.equalTo(48.fit)
            make.bottom.equalToSuperview()
        }
    }

    @objc private func tapGrant() {
        onGrant?()
    }
}

/// 「授予权限」胶囊。背景用设计切图 btn_clean_access（220×48）。
private final class CleanGrantButton: UIButton {

    override init(frame: CGRect) {
        super.init(frame: frame)
        // 切图自带圆角和内阴影，铺满按钮即可
        let background = UIImage(named: "btn_clean_access")
        setBackgroundImage(background, for: .normal)
        setBackgroundImage(background, for: .highlighted)

        setTitle("Grant Access".aglocal, for: .normal)
        setTitleColor(.white, for: .normal)
        titleLabel?.font = Theme.Font.bold(17)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
