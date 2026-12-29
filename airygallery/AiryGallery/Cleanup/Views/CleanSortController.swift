//
//  CleanSortController.swift
//  AiryGallery
//
//  排序设置弹窗（对齐 Figma 236:276）：
//  半透明遮罩 + 底部白卡片（拖拽条 / 圆角选项行 / Apply）。
//  点选项仅高亮，点 Apply 后回调并关闭；点遮罩取消。
//

import UIKit
import SnapKit
import SwifterKnife

final class CleanSortController: UIViewController {

    private let initialOption: CleanSort
    private let onSelect: (CleanSort) -> Void
    /// 当前选中项（点 Apply 前仅 UI 预览）
    private var pendingOption: CleanSort

    private let dimView = UIView()
    private let panel = UIView()
    private let handle = UIView()
    private let optionsStack = UIStackView()
    private let applyButton = UIButton(type: .custom)
    private var optionRows: [CleanSortRow] = []
    private var panelBottomConstraint: Constraint?

    init(current: CleanSort, onSelect: @escaping (CleanSort) -> Void) {
        self.initialOption = current
        self.pendingOption = current
        self.onSelect = onSelect
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // 从底部滑入
        panelBottomConstraint?.update(offset: 0)
        UIView.animate(withDuration: 0.32,
                       delay: 0,
                       usingSpringWithDamping: 0.92,
                       initialSpringVelocity: 0.4,
                       options: [.curveEaseOut]) {
            self.dimView.alpha = 1
            self.view.layoutIfNeeded()
        }
    }

    // MARK: - UI（Figma 236:375）

    private func setupUI() {
        view.backgroundColor = .clear

        // 遮罩：rgba(0,0,0,0.48)
        dimView.backgroundColor = UIColor.black.withAlphaComponent(0.48)
        dimView.alpha = 0
        dimView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dismissWithoutApply)))

        // 底部白卡片
        panel.backgroundColor = .white
        panel.roundCorners([.layerMinXMinYCorner, .layerMaxXMinYCorner], radius: 20.fit)
        panel.layer.shadowColor = UIColor.black.cgColor
        panel.layer.shadowOpacity = 0.1
        panel.layer.shadowRadius = 9.fit
        panel.layer.shadowOffset = CGSize(width: 0, height: -6.fit)
        panel.clipsToBounds = false

        // 拖拽条 #E2E0EA
        handle.backgroundColor = UIColor(hex: 0xE2E0EA)
        handle.layer.cornerRadius = 2.fit

        optionsStack.axis = .vertical
        optionsStack.spacing = 10.fit
        optionsStack.distribution = .fill

        for option in CleanSort.allCases {
            let row = CleanSortRow(option: option)
            row.isSelectedOption = (option == pendingOption)
            row.onTap = { [weak self] in self?.selectPending(option) }
            optionRows.append(row)
            optionsStack.addArrangedSubview(row)
        }

        // Apply 紫胶囊
        applyButton.setTitle("Apply".aglocal, for: .normal)
        applyButton.setTitleColor(.white, for: .normal)
        applyButton.titleLabel?.font = Theme.Font.semibold(20)
        applyButton.backgroundColor = Theme.Color.accent
        applyButton.layer.cornerRadius = 33.fit
        applyButton.clipsToBounds = true
        applyButton.addTarget(self, action: #selector(tapApply), for: .touchUpInside)

        // Apply 外阴影（按钮 clips 后阴影用容器）
        let applyShadow = UIView()
        applyShadow.backgroundColor = .clear
        applyShadow.layer.shadowColor = UIColor(hex: 0x24159F).cgColor
        applyShadow.layer.shadowOpacity = 0.35
        applyShadow.layer.shadowRadius = 9.fit
        applyShadow.layer.shadowOffset = CGSize(width: 0, height: 5.fit)

        view.addSubviews(dimView, panel)
        panel.addSubviews(handle, optionsStack, applyShadow)
        applyShadow.addSubview(applyButton)

        dimView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        // 设计稿 panel 高约 459；初始藏在屏幕外
        panel.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            panelBottomConstraint = make.bottom.equalToSuperview().offset(480.fit).constraint
        }
        handle.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(12.fit)
            make.centerX.equalToSuperview()
            make.width.equalTo(44.fit)
            make.height.equalTo(4.fit)
        }
        // 选项区：top 38，左右 16
        optionsStack.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(38.fit)
            make.leading.equalToSuperview().offset(16.fit)
            make.trailing.equalToSuperview().offset(-16.fit)
        }
        applyShadow.snp.makeConstraints { make in
            make.top.equalTo(optionsStack.snp.bottom).offset(31.fit)
            make.leading.equalToSuperview().offset(27.fit)
            make.trailing.equalToSuperview().offset(-27.fit)
            make.height.equalTo(66.fit)
            make.bottom.equalTo(panel.safeAreaLayoutGuide).offset(-12.fit)
        }
        applyButton.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }

    // MARK: - Actions

    private func selectPending(_ option: CleanSort) {
        pendingOption = option
        for row in optionRows {
            row.isSelectedOption = (row.option == option)
        }
    }

    @objc private func tapApply() {
        onSelect(pendingOption)
        dismissAnimated()
    }

    @objc private func dismissWithoutApply() {
        dismissAnimated()
    }

    private func dismissAnimated() {
        panelBottomConstraint?.update(offset: 480.fit)
        UIView.animate(withDuration: 0.25, animations: {
            self.dimView.alpha = 0
            self.view.layoutIfNeeded()
        }) { _ in
            self.dismiss(animated: false)
        }
    }
}

// MARK: - 单个排序选项行（Figma 64pt 圆角卡片 + 右侧 radio）

private final class CleanSortRow: UIControl {

    let option: CleanSort
    var onTap: (() -> Void)?

    private let titleLabel = UILabel()
    private let radioView = UIImageView()

    var isSelectedOption: Bool = false {
        didSet { refreshStyle() }
    }

    init(option: CleanSort) {
        self.option = option
        super.init(frame: .zero)
        setupUI()
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupUI() {
        layer.cornerRadius = 15.fit
        clipsToBounds = true

        titleLabel.text = option.title
        titleLabel.font = Theme.Font.semibold(20)

        radioView.contentMode = .scaleAspectFit

        addSubviews(titleLabel, radioView)
        snp.makeConstraints { make in
            make.height.equalTo(64.fit)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(16.fit)
            make.centerY.equalToSuperview()
            make.trailing.lessThanOrEqualTo(radioView.snp.leading).offset(-12.fit)
        }
        radioView.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-18.fit)
            make.centerY.equalToSuperview()
            make.size.equalTo(18.fit)
        }
        refreshStyle()
    }

    private func refreshStyle() {
        if isSelectedOption {
            // 选中：#DEDDE2 底 + 深色字 + 紫色实心 radio
            backgroundColor = UIColor(hex: 0xDEDDE2)
            titleLabel.textColor = UIColor(hex: 0x222222)
            radioView.image = UIImage(named: "ic_scan_sort_selected")
        } else {
            // 未选：#F5F4F6 底 + 灰色字 + 空心 radio
            backgroundColor = UIColor(hex: 0xF5F4F6)
            titleLabel.textColor = UIColor(hex: 0x909090)
            radioView.image = UIImage(named: "ic_scan_sort_unselected")
        }
    }

    @objc private func handleTap() {
        onTap?()
    }
}
