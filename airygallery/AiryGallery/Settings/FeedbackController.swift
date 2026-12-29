//
//  FeedbackController.swift
//  AiryGallery
//
//  设置页的反馈页（Figma 1180:4262 空态，1180:4276 可提交）。
//  最多 200 个字符，超出弹框提示，不把超出的部分写进去。
//  提交走统计接口 c000_settings_report，统计对象是用户输入的内容。
//  提交后先转 2 秒菊花，再提示成功。
//

import UIKit
import SnapKit
import SwifterKnife

final class FeedbackController: UIViewController, UITextViewDelegate {

    /// 设计稿上的字数上限。按 Swift 字符数算，一个汉字、一个 emoji 都算 1。
    private static let maxCharacters = 200
    /// 提交后菊花停留的时间。统计上传是发出去就返回，不等网络回包。
    private static let loadingDuration: TimeInterval = 2

    private let backgroundName: String
    private let textView = UITextView()
    private let submit = UIButton(type: .custom)
    /// 离开页面或再次提交时加一，用来丢掉已经过期的菊花结束回调。
    private var submitToken = 0
    private var submitting = false
    private var limitAlertVisible = false

    /// btn_l 是 326×58 的蓝色胶囊。左右各留 40pt，按钮变宽时只拉中间。
    private lazy var submitBackground: UIImage? = {
        guard let image = UIImage(named: "btn_l") else {
            print("[Feedback] btn_l 资源缺失，可提交按钮改用纯色")
            return nil
        }
        return image.resizableImage(
            withCapInsets: UIEdgeInsets(top: 28, left: 40, bottom: 28, right: 40),
            resizingMode: .stretch
        )
    }()

    init(backgroundName: String) {
        self.backgroundName = backgroundName
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupBackground()
        setupChrome()
        setupForm()
        let tap = UITapGestureRecognizer(target: self, action: #selector(endEditing))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // 反馈页展示：f000_settings_report。每次进入记一次。
        Statistics.trackFeedbackShow()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // 人已经离开了，不再补成功提示，菊花也要收掉。
        guard submitting else { return }
        submitToken += 1
        submitting = false
        HUD.Loading.dismiss()
    }

    private func setupBackground() {
        view.backgroundColor = Theme.Color.background
        let background = UIImageView(image: UIImage(named: backgroundName))
        if background.image == nil {
            print("[Feedback] \(backgroundName) 资源缺失，页面只剩底色")
        }
        background.contentMode = .scaleAspectFill
        background.clipsToBounds = true
        view.addSubview(background)
        background.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }

    private func setupChrome() {
        let back = UIButton.secondaryBack(target: self, action: #selector(goBack))
        let title = UILabel()
        title.text = "Contact Us".aglocal
        title.font = Theme.Font.bold(20)
        title.textColor = Theme.Color.textPrimary
        title.textAlignment = .center

        view.addSubviews(back, title)
        back.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.top.equalTo(view.safeAreaLayoutGuide)
            make.size.equalTo(44.fit)
        }
        title.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.centerY.equalTo(back)
            make.leading.greaterThanOrEqualTo(back.snp.trailing).offset(8.fit)
            make.trailing.lessThanOrEqualToSuperview().offset(-(24 + 44).fit)
        }
    }

    private func setupForm() {
        let question = UILabel()
        question.text = "Please enter your question:".aglocal
        question.font = Theme.Font.bold(16)
        question.textColor = Theme.Color.textPrimary
        question.numberOfLines = 0

        textView.font = Theme.Font.medium(16)
        textView.textColor = Theme.Color.textPrimary
        textView.tintColor = Theme.Color.accent
        textView.backgroundColor = UIColor.white.withAlphaComponent(0.9)
        textView.layer.cornerRadius = 20.fit
        textView.clipsToBounds = true
        textView.textContainerInset = UIEdgeInsets(top: 16.fit, left: 16.fit, bottom: 16.fit, right: 16.fit)
        textView.textContainer.lineFragmentPadding = 0
        textView.delegate = self
        // 问题可能不止一行，回车留在输入框里，不拿来提交。
        textView.returnKeyType = .default

        submit.setTitle("Submit".aglocal, for: .normal)
        submit.titleLabel?.font = Theme.Font.bold(16)
        submit.titleLabel?.adjustsFontSizeToFitWidth = true
        submit.titleLabel?.minimumScaleFactor = 0.7
        submit.setTitleColor(.white, for: .normal)
        submit.setTitleColor(UIColor(hex: 0x828FA1), for: .disabled)
        submit.contentEdgeInsets = UIEdgeInsets(top: 0, left: 16.fit, bottom: 0, right: 16.fit)
        submit.layer.cornerRadius = 29.fit
        submit.clipsToBounds = true
        submit.addTarget(self, action: #selector(tapSubmit), for: .touchUpInside)

        view.addSubviews(question, textView, submit)
        question.snp.makeConstraints { make in
            // 稿上标题栏下面空 44pt 才到问题文案。
            make.top.equalTo(view.safeAreaLayoutGuide).offset((44 + 44).fit)
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
        }
        textView.snp.makeConstraints { make in
            make.top.equalTo(question.snp.bottom).offset(12.fit)
            make.leading.trailing.equalTo(question)
            make.height.equalTo(248.fit).priority(.high)
            make.height.greaterThanOrEqualTo(120.fit)
        }
        submit.snp.makeConstraints { make in
            make.top.equalTo(textView.snp.bottom).offset(24.fit)
            make.centerX.equalToSuperview()
            make.width.equalTo(326.fit)
            make.height.equalTo(58.fit)
            // 键盘起来时按钮停在键盘上面，输入框跟着变矮。
            make.bottom.lessThanOrEqualTo(view.keyboardLayoutGuide.snp.top).offset(-16.fit)
        }
        refreshSubmit()
    }

    private func refreshSubmit() {
        let text = (textView.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let enabled = !text.isEmpty && !submitting
        submit.isEnabled = enabled
        if enabled, let image = submitBackground {
            submit.setBackgroundImage(image, for: .normal)
            submit.backgroundColor = .clear
        } else if enabled {
            submit.setBackgroundImage(nil, for: .normal)
            submit.backgroundColor = Theme.Color.accent
        } else {
            // 稿 1180:4274：没内容时是浅底灰字，不能点。
            submit.setBackgroundImage(nil, for: .normal)
            submit.backgroundColor = UIColor(hex: 0xF0F5FF)
        }
    }

    private func showLimitAlert() {
        guard !limitAlertVisible, presentedViewController == nil else { return }
        limitAlertVisible = true
        let alert = UIAlertController(
            title: "You can enter up to 200 characters.".aglocal,
            message: nil,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Confirm".aglocal, style: .default) { [weak self] _ in
            self?.limitAlertVisible = false
        })
        present(alert, animated: true)
    }

    @objc private func goBack() {
        navigationController?.popViewController(animated: true)
    }

    @objc private func endEditing() {
        view.endEditing(true)
    }

    @objc private func tapSubmit() {
        view.endEditing(true)
        let content = (textView.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty, !submitting else { return }
        guard content.count <= Self.maxCharacters else {
            showLimitAlert()
            return
        }

        submitting = true
        refreshSubmit()
        submitToken += 1
        let token = submitToken
        // 统计对象就是用户写下的内容。上传是异步的，这里不等结果。
        Statistics.trackFeedbackSubmit(content)
        print("[Feedback] 已上传反馈，\(content.count) 个字符")
        HUD.Loading.showSmallWithoutTip()

        DispatchQueue.main.asyncAfter(deadline: .now() + Self.loadingDuration) { [weak self] in
            HUD.Loading.dismiss()
            guard let self, self.submitToken == token else { return }
            self.submitting = false
            self.refreshSubmit()
            HUD.Tips.show("Submitted successfully".aglocal)
        }
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        // 中文联想还没上屏时先放行，确认上屏后再按字数截断。
        if textView.markedTextRange != nil { return true }
        let current = textView.text ?? ""
        guard let swiftRange = Range(range, in: current) else { return true }
        let next = current.replacingCharacters(in: swiftRange, with: text)
        guard next.count <= Self.maxCharacters else {
            showLimitAlert()
            return false
        }
        return true
    }

    func textViewDidChange(_ textView: UITextView) {
        if textView.markedTextRange == nil {
            let text = textView.text ?? ""
            if text.count > Self.maxCharacters {
                textView.text = String(text.prefix(Self.maxCharacters))
                showLimitAlert()
            }
        }
        refreshSubmit()
    }
}
