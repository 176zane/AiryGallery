//
//  CreativeNoticeController.swift
//  AiryGallery
//
//  涂鸦和拼图共用的提示框，样式对齐删除确认弹窗（Figma 913:10760 / 913:10798）。
//  保存成功是单颗蓝色「完成」；离开提醒是「取消 / 确定」。
//

import UIKit
import SnapKit
import SwifterKnife

final class CreativeNoticeController: UIViewController {

    enum Kind {
        /// 作品已写入相册。
        case saved
        /// 还有未保存的修改，确认后才离开。
        case leave
    }

    /// 保存成功点「完成」，或离开提醒点「确定」。弹窗已经开始关闭。
    var onConfirm: (() -> Void)?
    var onCancel: (() -> Void)?

    private let kind: Kind
    private let dimView = UIView()
    private let card = UIView()

    init(kind: Kind) {
        self.kind = kind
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
        resetEntranceState()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        animateEntrance()
    }

    /// 涂鸦页只把这块视图盖到窗口上，不会走控制器的出现回调，所以入场动画要能单独播放。
    func playEntrance() {
        resetEntranceState()
        view.layoutIfNeeded()
        animateEntrance()
    }

    private func resetEntranceState() {
        dimView.alpha = 0
        card.alpha = 0
        card.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
    }

    private func animateEntrance() {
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

    private func setupUI() {
        view.backgroundColor = .clear
        dimView.backgroundColor = Theme.Color.textPrimary.withAlphaComponent(0.28)

        card.backgroundColor = .white
        card.layer.cornerRadius = 24.fit
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.white.cgColor
        card.layer.shadowColor = UIColor(hex: 0x5B8ED5).cgColor
        card.layer.shadowOpacity = 0.15
        card.layer.shadowRadius = 20.fit
        card.layer.shadowOffset = CGSize(width: 0, height: 8.fit)

        let iconView = UIImageView()
        iconView.contentMode = .scaleAspectFit
        switch kind {
        case .saved:
            iconView.image = UIImage(named: "ic_image_saved")
            if iconView.image == nil {
                print("[CreativeNotice] ic_image_saved 资源缺失")
            }
        case .leave:
            iconView.image = UIImage(named: "ic_image_delete")
            if iconView.image == nil {
                print("[CreativeNotice] ic_image_delete 资源缺失")
            }
        }

        let titleLabel = UILabel()
        titleLabel.font = Theme.Font.bold(20)
        titleLabel.textColor = Theme.Color.textPrimary
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0

        let messageLabel = UILabel()
        messageLabel.font = Theme.Font.medium(14)
        messageLabel.textColor = Theme.Color.textSecondary
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0

        let actions: UIView
        switch kind {
        case .saved:
            titleLabel.text = "Image Saved".aglocal
            messageLabel.text = "Your creation has been\nsuccessfully saved!".aglocal
            actions = makeDoneButton()
        case .leave:
            titleLabel.text = "Leave without saving?".aglocal
            messageLabel.text = "Your changes will be lost\nif you leave now.".aglocal
            actions = makeLeaveButtons()
        }

        let textStack = UIStackView(arrangedSubviews: [titleLabel, messageLabel])
        textStack.axis = .vertical
        textStack.spacing = 8.fit
        textStack.alignment = .fill

        view.addSubviews(dimView, card)
        card.addSubviews(iconView, textStack, actions)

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
        actions.snp.makeConstraints { make in
            make.top.equalTo(textStack.snp.bottom).offset(20.fit)
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.height.equalTo(48.fit)
            make.bottom.equalToSuperview().offset(-24.fit)
        }
    }

    /// 保存成功只有一颗通栏蓝色按钮，切图本身是 274×48 的胶囊。
    private func makeDoneButton() -> UIButton {
        let button = UIButton(type: .custom)
        button.setTitle("Done".aglocal, for: .normal)
        button.setTitleColor(.white, for: .normal)
        button.titleLabel?.font = Theme.Font.bold(16)
        button.layer.cornerRadius = 24.fit
        button.clipsToBounds = true
        if let image = UIImage(named: "btn_saved_done")?.resizableImage(
            withCapInsets: UIEdgeInsets(top: 16, left: 40, bottom: 16, right: 40),
            resizingMode: .stretch) {
            button.setBackgroundImage(image, for: .normal)
        } else {
            button.backgroundColor = Theme.Color.accent
            print("[CreativeNotice] btn_saved_done 资源缺失，完成按钮改用纯色")
        }
        button.addTarget(self, action: #selector(tapConfirm), for: .touchUpInside)
        return button
    }

    /// 离开提醒和删除确认框同一套：左取消，右粉色确定。
    private func makeLeaveButtons() -> UIStackView {
        let cancel = UIButton(type: .custom)
        cancel.setTitle("Cancel".aglocal, for: .normal)
        cancel.setTitleColor(Theme.Color.textSecondary, for: .normal)
        cancel.titleLabel?.font = Theme.Font.bold(16)
        cancel.backgroundColor = UIColor(hex: 0xF0F5FF)
        cancel.layer.cornerRadius = 24.fit
        cancel.clipsToBounds = true
        cancel.addTarget(self, action: #selector(tapCancel), for: .touchUpInside)

        let confirm = UIButton(type: .custom)
        confirm.setTitle("Confirm".aglocal, for: .normal)
        confirm.setTitleColor(.white, for: .normal)
        confirm.titleLabel?.font = Theme.Font.bold(16)
        confirm.layer.cornerRadius = 24.fit
        confirm.clipsToBounds = true
        if let image = UIImage(named: "btn_image_Confirm")?.resizableImage(
            withCapInsets: UIEdgeInsets(top: 16, left: 24, bottom: 16, right: 24),
            resizingMode: .stretch) {
            confirm.setBackgroundImage(image, for: .normal)
        } else {
            confirm.backgroundColor = UIColor(hex: 0xFF7599)
            print("[CreativeNotice] btn_image_Confirm 资源缺失，确定按钮改用纯色")
        }
        confirm.addTarget(self, action: #selector(tapConfirm), for: .touchUpInside)

        let row = UIStackView(arrangedSubviews: [cancel, confirm])
        row.axis = .horizontal
        row.spacing = 12.fit
        row.distribution = .fillEqually
        row.alignment = .fill
        return row
    }

    private var isClosing = false

    @objc private func tapCancel() {
        dismissAnimated { self.onCancel?() }
    }

    @objc private func tapConfirm() {
        dismissAnimated { self.onConfirm?() }
    }

    /// 模态弹出的要 dismiss，否则空的弹出层还盖着页面，点击全部失效。
    /// 涂鸦页只是把视图挂在窗口上，没有父控制器，只能摘掉视图，不能 dismiss。
    private func dismissAnimated(completion: @escaping () -> Void) {
        guard !isClosing else { return }
        isClosing = true
        UIView.animate(withDuration: 0.2, animations: {
            self.dimView.alpha = 0
            self.card.alpha = 0
            self.card.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
        }) { _ in
            if self.parent == nil, self.presentingViewController != nil {
                self.dismiss(animated: false, completion: completion)
            } else {
                self.view.removeFromSuperview()
                completion()
            }
        }
    }
}
