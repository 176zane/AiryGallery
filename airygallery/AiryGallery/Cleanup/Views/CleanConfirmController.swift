//
//  CleanConfirmController.swift
//  AiryGallery
//
//  删除前确认弹窗（对齐 Figma 913:11298）：
//  半透明遮罩 + 居中白卡片（垃圾桶图标 / 标题 / 说明 / Cancel · Confirm）。
//

import UIKit
import SnapKit
import SwifterKnife

final class CleanConfirmController: UIViewController {

    /// 点 Remove 后回调（弹窗已开始关闭动画时可同步触发业务）
    var onConfirm: (() -> Void)?
    var onCancel: (() -> Void)?

    private let count: Int
    /// 单位名词（已本地化，如 photos / videos）
    private let unitName: String
    /// 是否为视频类删除（用于说明文案选用 photos / videos）
    private let isVideo: Bool
    /// 清理分类入口（有值且不是天空详情时上报 clean_confirm）
    private let cleanupEntrance: CleanTrack.CleanEntrance?
    /// 天空照片详情只在点确认时上报 sky_clean_confirm。表里没有这个弹窗的展示事件。
    private let reportsSkyDetailCleanup: Bool

    private let dimView = UIView()
    private let card = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let cancelButton = UIButton(type: .custom)
    private let removeButton = UIButton(type: .custom)

    /// - Parameters:
    ///   - count: 待删除数量
    ///   - unitName: 已本地化单位（photos / videos 等）
    ///   - isVideo: 是否为视频资源
    ///   - cleanupEntrance: 清理流程入口。天空详情改走 reportsSkyDetailCleanup。
    init(count: Int,
         unitName: String,
         isVideo: Bool = false,
         cleanupEntrance: CleanTrack.CleanEntrance? = nil,
         reportsSkyDetailCleanup: Bool = false) {
        self.count = count
        self.unitName = unitName
        self.isVideo = isVideo
        self.cleanupEntrance = cleanupEntrance
        self.reportsSkyDetailCleanup = reportsSkyDetailCleanup
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        dimView.alpha = 0
        card.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        card.alpha = 0
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // 埋点：清理确认弹窗展示（仅清理二级流程）
        if !reportsSkyDetailCleanup, let cleanupEntrance {
            CleanTrack.trackAIScanConfirmShow(entrance: cleanupEntrance)
        }
        UIView.animate(withDuration: 0.28,
                       delay: 0,
                       usingSpringWithDamping: 0.88,
                       initialSpringVelocity: 0.5,
                       options: [.curveEaseOut]) {
            self.dimView.alpha = 1
            self.card.alpha = 1
            self.card.transform = .identity
        }
    }

    // MARK: - UI（Figma 913:11298）

    private func setupUI() {
        view.backgroundColor = .clear

        // 遮罩是主文字色 28% 透明，不是纯黑。
        dimView.backgroundColor = Theme.Color.textPrimary.withAlphaComponent(0.28)

        // 白卡片：宽 322、圆角 24、内边距 24，投影和清理卡片同一套。
        card.backgroundColor = .white
        card.layer.cornerRadius = 24.fit
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.white.cgColor
        card.layer.shadowColor = UIColor(hex: 0x5B8ED5).cgColor
        card.layer.shadowOpacity = 0.15
        card.layer.shadowRadius = 20.fit
        card.layer.shadowOffset = CGSize(width: 0, height: 8.fit)

        // 56pt 粉色圆底垃圾桶。切图本身已包含底圆。
        iconView.image = UIImage(named: "ic_image_delete")
        iconView.contentMode = .scaleAspectFit
        if iconView.image == nil {
            print("[CleanConfirm] ic_image_delete 资源缺失")
        }

        // 设计稿标题不带数量，多张删除也是这一句。
        titleLabel.text = "Delete these item?".aglocal
        titleLabel.font = Theme.Font.bold(20)
        titleLabel.textColor = Theme.Color.textPrimary
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0

        messageLabel.text = "These will be moved to\nRecently Deleted.".aglocal
        messageLabel.font = Theme.Font.medium(14)
        messageLabel.textColor = Theme.Color.textSecondary
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0

        cancelButton.setTitle("Cancel".aglocal, for: .normal)
        cancelButton.setTitleColor(Theme.Color.textSecondary, for: .normal)
        cancelButton.titleLabel?.font = Theme.Font.bold(16)
        cancelButton.backgroundColor = UIColor(hex: 0xF0F5FF)
        cancelButton.layer.cornerRadius = 24.fit
        cancelButton.clipsToBounds = true
        cancelButton.addTarget(self, action: #selector(tapCancel), for: .touchUpInside)

        removeButton.setTitle("Confirm".aglocal, for: .normal)
        removeButton.setTitleColor(.white, for: .normal)
        removeButton.titleLabel?.font = Theme.Font.bold(16)
        removeButton.layer.cornerRadius = 24.fit
        removeButton.clipsToBounds = true
        if let image = UIImage(named: "btn_image_Confirm")?.resizableImage(
            withCapInsets: UIEdgeInsets(top: 16, left: 24, bottom: 16, right: 24),
            resizingMode: .stretch) {
            removeButton.setBackgroundImage(image, for: .normal)
        } else {
            removeButton.backgroundColor = UIColor(hex: 0xFF7599)
            print("[CleanConfirm] btn_image_Confirm 资源缺失，确认按钮改用纯色")
        }
        removeButton.addTarget(self, action: #selector(tapRemove), for: .touchUpInside)

        let buttonRow = UIStackView(arrangedSubviews: [cancelButton, removeButton])
        buttonRow.axis = .horizontal
        buttonRow.spacing = 12.fit
        buttonRow.distribution = .fillEqually
        buttonRow.alignment = .fill

        let textStack = UIStackView(arrangedSubviews: [titleLabel, messageLabel])
        textStack.axis = .vertical
        textStack.spacing = 8.fit
        textStack.alignment = .fill

        view.addSubviews(dimView, card)
        card.addSubviews(iconView, textStack, buttonRow)

        dimView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        card.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.width.equalTo(322.fit)
        }
        iconView.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(24.fit)
            make.centerX.equalToSuperview()
            make.size.equalTo(56.fit)
        }
        textStack.snp.makeConstraints { make in
            make.top.equalTo(iconView.snp.bottom).offset(20.fit)
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
        }
        buttonRow.snp.makeConstraints { make in
            make.top.equalTo(textStack.snp.bottom).offset(20.fit)
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.height.equalTo(48.fit)
            make.bottom.equalToSuperview().offset(-24.fit)
        }
    }

    // MARK: - 动作

    @objc private func tapCancel() {
        dismissAnimated {
            self.onCancel?()
        }
    }

    @objc private func tapRemove() {
        // 埋点：确认清理点击
        if reportsSkyDetailCleanup {
            Statistics.trackSkyCleanConfirm()
        } else if let cleanupEntrance {
            CleanTrack.trackAIScanConfirmClick(entrance: cleanupEntrance)
        }
        dismissAnimated {
            self.onConfirm?()
        }
    }

    private func dismissAnimated(completion: @escaping () -> Void) {
        UIView.animate(withDuration: 0.2, animations: {
            self.dimView.alpha = 0
            self.card.alpha = 0
            self.card.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
        }) { _ in
            self.dismiss(animated: false, completion: completion)
        }
    }
}
