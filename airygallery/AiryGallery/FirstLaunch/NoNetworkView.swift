//
//  NoNetworkView.swift
//  AiryGallery
//
//  启动时没有网络（Figma 1151:5123）。
//  内容从屏幕顶往下 228pt：112pt 断网图标、标题、两行说明、58pt 设置按钮。
//

import UIKit
import SnapKit
import SwifterKnife

class NoNetworkView: BaseView {

    /// 点 Go to settings。打开哪一页由外部决定，这里只把点击交出去。
    var onOpenSettings: (() -> Void)?

    override func setup() {
        backgroundColor = .white

        let background = UIImageView(image: UIImage(named: "bg_clean"))
        background.contentMode = .scaleAspectFill
        background.clipsToBounds = true
        background.isUserInteractionEnabled = false
        if background.image == nil {
            print("[NoNetwork] bg_clean 资源缺失，无网络页只剩白底")
        }
        addSubview(background)
        background.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }

        // 设计稿内容宽 326，左右各留 32。
        let content = UIView()
        addSubview(content)
        content.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(32.fit)
            make.trailing.equalToSuperview().offset(-32.fit)
            make.top.equalToSuperview().offset(228.fit)
        }

        let icon = UIImageView(image: UIImage(named: "ic_wifi_off"))
        icon.contentMode = .scaleAspectFit
        if icon.image == nil {
            print("[NoNetwork] ic_wifi_off 资源缺失，断网图标不显示")
        }
        content.addSubview(icon)
        icon.snp.makeConstraints { make in
            make.top.centerX.equalToSuperview()
            make.size.equalTo(112.fit)
        }

        let title = UILabel()
        title.numberOfLines = 2
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.7
        title.attributedText = Self.centered(
            "Connection Failed".aglocal,
            font: Theme.Font.bold(24),
            color: Theme.Color.textPrimary,
            lineHeight: 32
        )
        content.addSubview(title)
        title.snp.makeConstraints { make in
            make.top.equalTo(icon.snp.bottom).offset(24.fit)
            make.leading.trailing.equalToSuperview()
        }

        let message = UILabel()
        message.numberOfLines = 0
        message.attributedText = Self.centered(
            "Unable to load content.\nPlease check your connection.".aglocal,
            font: Theme.Font.regular(16),
            // 稿上的说明色是 #7D8FAA，比全局次要文字 #828FA1 略深一点。
            color: UIColor(hex: 0x7D8FAA),
            lineHeight: 22
        )
        content.addSubview(message)
        message.snp.makeConstraints { make in
            make.top.equalTo(title.snp.bottom).offset(10.fit)
            make.leading.trailing.equalToSuperview()
        }

        let retry = UIButton(type: .custom)
        retry.setTitle("Go to settings".aglocal, for: .normal)
        retry.setTitleColor(.white, for: .normal)
        retry.titleLabel?.font = Theme.Font.bold(16)
        retry.titleLabel?.adjustsFontSizeToFitWidth = true
        retry.titleLabel?.minimumScaleFactor = 0.7
        retry.contentEdgeInsets = UIEdgeInsets(top: 0, left: 16.fit, bottom: 0, right: 16.fit)
        if let image = UIImage(named: "btn_l") {
            // btn_l 是 326×58 的蓝色胶囊，两端圆角保持住，中间拉伸。
            let cap = image.resizableImage(
                withCapInsets: UIEdgeInsets(top: 28, left: 40, bottom: 28, right: 40),
                resizingMode: .stretch)
            retry.setBackgroundImage(cap, for: .normal)
        } else {
            print("[NoNetwork] btn_l 资源缺失，设置按钮改用纯色")
            retry.backgroundColor = Theme.Color.accent
            retry.layer.cornerRadius = 29.fit
            retry.clipsToBounds = true
        }
        retry.addTarget(self, action: #selector(tapOpenSettings), for: .touchUpInside)
        content.addSubview(retry)
        retry.snp.makeConstraints { make in
            make.top.equalTo(message.snp.bottom).offset(24.fit)
            make.leading.trailing.bottom.equalToSuperview()
            make.height.equalTo(58.fit)
        }
    }

    @objc private func tapOpenSettings() {
        onOpenSettings?()
    }

    /// 设计稿的行高比字体默认行高紧，用段落样式钉住，并保持居中。
    private static func centered(_ text: String, font: UIFont, color: UIColor, lineHeight: CGFloat) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.minimumLineHeight = lineHeight.fit
        style.maximumLineHeight = lineHeight.fit
        return NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style
        ])
    }
}
