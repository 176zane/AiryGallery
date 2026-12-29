//
//  SkyYearPickerController.swift
//  AiryGallery
//
//  当前年的换年入口。天空首页、天空列表、年鉴都从这里打开滚轮。
//  确认后只有不是当前年才写入扫描引擎。页面自己跟着扫描通知刷新。
//

import UIKit
import SnapKit
import SwifterKnife

/// 年份选择底部弹层（对齐 Figma 840:8870）。从早到晚排列，点选后点 Confirm 才生效。
/// 用系统滚轮：选中行永远在滚轮中线，选中框跟这条中线对齐，不再自己算偏移。
final class SkyYearPickerController: UIViewController, UIPickerViewDataSource, UIPickerViewDelegate {

    var onSelect: ((Int) -> Void)?

    /// 从当前页打开年份滚轮。已经有弹层、页面不在窗口上、或可选年份还没回来时，不再叠一个。
    static func present(from presenter: UIViewController) {
        guard presenter.presentedViewController == nil else { return }
        SkyScanEngine.shared.loadYears { [weak presenter] years in
            guard let presenter else { return }
            guard presenter.presentedViewController == nil else { return }
            guard presenter.viewIfLoaded?.window != nil else { return }
            let current = SkyScanEngine.shared.year
            let picker = SkyYearPickerController(years: years, selected: current)
            let tracksSkyYear = presenter is SkyHomeController || presenter is SkyListController
            picker.onSelect = { year in
                // 同一年不重新开扫，避免把正在进行的这一年打断。
                guard year != SkyScanEngine.shared.year else { return }
                // 年鉴换年不在行为统计表里。天空首页和天空列表的换年才记。
                if tracksSkyYear {
                    Statistics.trackSkyYearSwitch()
                }
                SkyScanEngine.shared.start(year: year)
            }
            picker.modalPresentationStyle = .overFullScreen
            picker.modalTransitionStyle = .crossDissolve
            presenter.present(picker, animated: false)
        }
    }

    private let years: [Int]
    private var selected: Int
    private let dimmer = UIControl()
    private let sheet = UIView()
    private let selectionBand = UIView()
    private let picker = UIPickerView()
    private var didAnimateIn = false

    private var rowHeight: CGFloat { 48.fit }

    init(years: [Int], selected: Int) {
        let current = Calendar.current.component(.year, from: Date())
        let list = (years.isEmpty ? [current] : years).sorted()
        self.years = list
        self.selected = list.contains(selected) ? selected : (list.last ?? current)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        modalPresentationCapturesStatusBarAppearance = false

        dimmer.backgroundColor = UIColor(hex: 0x253C62).withAlphaComponent(0.33)
        dimmer.addTarget(self, action: #selector(cancel), for: .touchUpInside)

        sheet.backgroundColor = .white
        sheet.layer.cornerRadius = 30.fit
        sheet.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        sheet.clipsToBounds = true

        let handle = UIView()
        handle.backgroundColor = UIColor(hex: 0xCDD9E9)
        handle.layer.cornerRadius = 2.fit

        let title = UILabel()
        title.text = "Year".aglocal
        title.font = Theme.Font.bold(20)
        title.textColor = Theme.Color.textPrimary

        let confirm = UIButton(type: .custom)
        confirm.setTitle("Confirm".aglocal, for: .normal)
        confirm.setTitleColor(.white, for: .normal)
        confirm.titleLabel?.font = Theme.Font.bold(12)
        // 切图四周是阴影。按钮裁成胶囊，把伸到外面的阴影切掉。
        confirm.layer.cornerRadius = 18.fit
        confirm.clipsToBounds = true
        if let image = UIImage(named: "btn_active") {
            // 只拉伸中间。阴影在上 6、左右 12、下 18，会被上面的圆角裁掉。
            let background = UIImageView(image: image.resizableImage(
                withCapInsets: UIEdgeInsets(top: 24, left: 30, bottom: 36, right: 30),
                resizingMode: .stretch))
            background.isUserInteractionEnabled = false
            confirm.insertSubview(background, at: 0)
            background.snp.makeConstraints { make in
                make.leading.equalToSuperview().offset(-12.fit)
                make.trailing.equalToSuperview().offset(12.fit)
                make.top.equalToSuperview().offset(-6.fit)
                make.bottom.equalToSuperview().offset(18.fit)
            }
        } else {
            confirm.backgroundColor = Theme.Color.accent
            confirm.layer.cornerRadius = 18.fit
            confirm.clipsToBounds = true
            print("[SkyYearPicker] btn_active 资源缺失，确认按钮改用纯色")
        }
        confirm.addTarget(self, action: #selector(confirmSelection), for: .touchUpInside)

        picker.backgroundColor = .clear
        picker.dataSource = self
        picker.delegate = self
        if let index = years.firstIndex(of: selected) {
            picker.selectRow(index, inComponent: 0, animated: false)
        }

        // 选中底色固定在年份区域正中。系统灰条清掉，避免和它叠两层。
        selectionBand.backgroundColor = UIColor(hex: 0xECF3FF)
        selectionBand.layer.cornerRadius = 18.fit
        selectionBand.isUserInteractionEnabled = false

        let hint = UILabel()
        hint.text = "Choose the year to revisit your sky.".aglocal
        hint.font = Theme.Font.medium(12)
        hint.textColor = Theme.Color.textSecondary
        hint.textAlignment = .center
        hint.numberOfLines = 0

        view.addSubviews(dimmer, sheet)
        sheet.addSubviews(handle, title, confirm, selectionBand, picker, hint)

        dimmer.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        sheet.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.height.equalTo(330.fit)
        }
        handle.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(12.fit)
            make.centerX.equalToSuperview()
            make.width.equalTo(36.fit)
            make.height.equalTo(4.fit)
        }
        title.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.top.equalTo(handle.snp.bottom).offset(14.fit)
            make.height.equalTo(44.fit)
        }
        confirm.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-24.fit)
            make.centerY.equalTo(title)
            make.width.equalTo(96.fit)
            make.height.equalTo(36.fit)
        }
        picker.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.top.equalTo(title.snp.bottom).offset(14.fit)
            make.height.equalTo(156.fit)
        }
        selectionBand.snp.makeConstraints { make in
            make.leading.trailing.centerY.equalTo(picker)
            make.height.equalTo(rowHeight)
        }
        hint.snp.makeConstraints { make in
            make.leading.trailing.equalTo(picker)
            make.top.equalTo(picker.snp.bottom).offset(14.fit)
        }

        sheet.transform = CGAffineTransform(translationX: 0, y: 330.fit)
        dimmer.alpha = 0
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didAnimateIn else { return }
        didAnimateIn = true
        UIView.animate(withDuration: 0.28, delay: 0, options: .curveEaseOut) {
            self.dimmer.alpha = 1
            self.sheet.transform = .identity
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        clearPickerChrome()
    }

    func numberOfComponents(in pickerView: UIPickerView) -> Int { 1 }

    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
        years.count
    }

    func pickerView(_ pickerView: UIPickerView, rowHeightForComponent component: Int) -> CGFloat {
        rowHeight
    }

    func pickerView(_ pickerView: UIPickerView, viewForRow row: Int, forComponent component: Int, reusing view: UIView?) -> UIView {
        let label = (view as? UILabel) ?? UILabel()
        label.textAlignment = .center
        label.backgroundColor = .clear
        label.text = "\(years[row])"
        applyStyle(label, emphasized: row == pickerView.selectedRow(inComponent: 0))
        return label
    }

    func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
        guard years.indices.contains(row) else { return }
        selected = years[row]
        for index in years.indices {
            guard let label = pickerView.view(forRow: index, forComponent: 0) as? UILabel else { continue }
            applyStyle(label, emphasized: index == row)
        }
    }

    private func applyStyle(_ label: UILabel, emphasized: Bool) {
        if emphasized {
            label.font = Theme.Font.bold(26)
            label.textColor = Theme.Color.accent
        } else {
            label.font = Theme.Font.medium(22)
            label.textColor = Theme.Color.textSecondary
        }
    }

    /// 系统滚轮自带的灰底和分割线去掉，只留我们自己的选中框。
    private func clearPickerChrome() {
        func walk(_ view: UIView) {
            if view is UILabel { return }
            if view !== picker {
                view.backgroundColor = .clear
            }
            view.subviews.forEach(walk)
        }
        walk(picker)
    }

    @objc private func cancel() {
        close(apply: false)
    }

    @objc private func confirmSelection() {
        close(apply: true)
    }

    private func close(apply: Bool) {
        let year = selected
        let callback = onSelect
        UIView.animate(withDuration: 0.22, delay: 0, options: .curveEaseIn) {
            self.dimmer.alpha = 0
            self.sheet.transform = CGAffineTransform(translationX: 0, y: 330.fit)
        } completion: { _ in
            self.dismiss(animated: false) {
                if apply { callback?(year) }
            }
        }
    }
}
