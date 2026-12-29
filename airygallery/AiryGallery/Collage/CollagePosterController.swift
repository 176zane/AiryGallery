//
//  CollagePosterController.swift
//  AiryGallery
//
//  拼图编辑页（对齐 Figma 907:9854）。
//  画布按选中的张数排版，每张图可以缩放和拖动，保存后写入系统相册。
//

import UIKit
import Photos
import SnapKit
import SwifterKnife

final class CollagePosterController: UIViewController, NavigationPopGuard {

    private let images: [UIImage]
    private let canvas = CollageCanvasView()
    private var isSaving = false
    /// 进入页面时海报还没写入相册。保存成功后清掉，再拖动或缩放会重新标上。
    private var hasUnsavedWork = true
    private var isLeavePromptVisible = false
    /// 编辑页展示只记进入这一次。
    private var didTrackEditShow = false

    init(images: [UIImage]) {
        self.images = images
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupBackground()
        setupChrome()
        setupCanvas()
        setupSave()
        canvas.images = images
        canvas.onUserAdjust = { [weak self] in
            self?.hasUnsavedWork = true
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didTrackEditShow else { return }
        didTrackEditShow = true
        Statistics.trackSkyEditShow(.collage)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    private func setupBackground() {
        view.backgroundColor = Theme.Color.background
        let background = UIImageView(image: UIImage(named: "bg_clean"))
        background.contentMode = .scaleAspectFill
        background.clipsToBounds = true
        view.addSubview(background)
        background.snp.makeConstraints { $0.edges.equalToSuperview() }
    }

    private func setupChrome() {
        let back = UIButton.secondaryBack(target: self, action: #selector(goBack))

        let title = UILabel()
        title.text = "Collage Poster Title".aglocal
        title.font = Theme.Font.bold(20)
        title.textColor = Theme.Color.textPrimary
        title.textAlignment = .center

        let balance = UIView()
        view.addSubviews(back, title, balance)
        back.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.top.equalTo(view.safeAreaLayoutGuide)
            make.size.equalTo(44.fit)
        }
        balance.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-24.fit)
            make.centerY.equalTo(back)
            make.size.equalTo(44.fit)
        }
        title.snp.makeConstraints { make in
            make.leading.equalTo(back.snp.trailing).offset(8.fit)
            make.trailing.equalTo(balance.snp.leading).offset(-8.fit)
            make.centerY.equalTo(back)
        }
    }

    private func setupCanvas() {
        view.addSubview(canvas)
    }

    private func setupSave() {
        let save = UIButton(type: .custom)
        save.setTitle("Save Poster".aglocal, for: .normal)
        save.setTitleColor(.white, for: .normal)
        save.titleLabel?.font = Theme.Font.bold(16)
        if let image = UIImage(named: "btn_l")?.resizableImage(
            withCapInsets: UIEdgeInsets(top: 18, left: 40, bottom: 18, right: 40),
            resizingMode: .stretch) {
            save.setBackgroundImage(image, for: .normal)
        } else {
            save.backgroundColor = Theme.Color.accent
            save.layer.cornerRadius = 29.fit
            print("[CollagePoster] btn_l 资源缺失，保存按钮改用纯色")
        }
        save.addTarget(self, action: #selector(savePoster), for: .touchUpInside)
        view.addSubview(save)
        save.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(32.fit)
            make.trailing.equalToSuperview().offset(-32.fit)
            make.bottom.equalTo(view.safeAreaLayoutGuide).offset(-10.fit)
            make.height.equalTo(58.fit)
        }
        canvas.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.height.equalTo(canvas.snp.width)
            make.centerY.equalToSuperview().priority(.high)
            make.top.greaterThanOrEqualTo(view.safeAreaLayoutGuide).offset((44 + 16).fit)
            make.bottom.lessThanOrEqualTo(save.snp.top).offset(-16.fit)
        }
    }

    /// 海报还没保存，或保存后又改过，返回前先确认。侧滑和返回按钮走同一条判断。
    func navigationShouldCancelPop() -> Bool {
        if isSaving || isLeavePromptVisible { return true }
        guard hasUnsavedWork else { return false }
        isLeavePromptVisible = true
        DispatchQueue.main.async { [weak self] in
            self?.presentLeaveNotice()
        }
        return true
    }

    @objc private func goBack() {
        if navigationShouldCancelPop() { return }
        navigationController?.popViewController(animated: true)
    }

    @objc private func savePoster() {
        guard !isSaving else { return }
        // 拼图编辑页的 Save 和涂鸦一样，走场景 sky。
        SubManager.gate(.sky) { [weak self] in
            self?.commitPoster()
        }
    }

    private func commitPoster() {
        guard !isSaving else { return }
        guard let image = canvas.exportImage() else {
            showToast("Couldn't save the poster. Please try again.".aglocal)
            print("[CollagePoster] 画布导出失败")
            return
        }
        isSaving = true
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }) { [weak self] success, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isSaving = false
                if success {
                    self.hasUnsavedWork = false
                    self.presentSavedNotice()
                } else {
                    let message = error?.localizedDescription ?? "Couldn't save the poster. Please try again.".aglocal
                    self.showToast("Couldn't save the poster. Please try again.".aglocal)
                    print("[CollagePoster] 保存失败: \(message)")
                }
            }
        }
    }

    private func presentSavedNotice() {
        guard presentedViewController == nil else { return }
        let notice = CreativeNoticeController(kind: .saved)
        Statistics.trackSkyEditSave(.collage)
        present(notice, animated: false)
    }

    private func presentLeaveNotice() {
        guard presentedViewController == nil else {
            isLeavePromptVisible = false
            return
        }
        let notice = CreativeNoticeController(kind: .leave)
        Statistics.trackSkyEditLeaveShow(.collage)
        notice.onCancel = { [weak self] in
            self?.isLeavePromptVisible = false
        }
        notice.onConfirm = { [weak self] in
            guard let self else { return }
            self.isLeavePromptVisible = false
            Statistics.trackSkyEditLeaveConfirm(.collage)
            self.hasUnsavedWork = false
            self.navigationController?.popViewController(animated: true)
        }
        present(notice, animated: false)
    }
}
