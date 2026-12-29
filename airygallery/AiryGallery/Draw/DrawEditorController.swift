//
//  DrawEditorController.swift
//  AiryGallery
//
//  涂鸦页（对齐 Figma 907:9746）。
//  笔刷、颜色和橡皮擦用系统 PencilKit。撤销、重做、重置和保存是页面自己的控件。
//

import UIKit
import Photos
import PencilKit
import SnapKit
import SwifterKnife

final class DrawEditorController: UIViewController, PKCanvasViewDelegate, PKToolPickerObserver, NavigationPopGuard {

    private let sourceImage: UIImage
    /// 从年鉴进来用 bg_yearbook，天空和涂鸦选图仍用 bg_clean。
    private let backgroundName: String
    /// 从哪进来的。涂鸦选图是 1，照片详情是 3。保存和离开弹窗沿用同一个入口。
    private let editEntrance: Statistics.EditEntrance
    private let canvas = PKCanvasView()
    private let toolPicker = PKToolPicker()
    private let photoView = UIImageView()
    private let card = UIView()
    private let photoFrame = UIView()
    private let stage = UIView()
    private let undoButton = UIButton(type: .custom)
    private let redoButton = UIButton(type: .custom)
    /// 画布上有笔迹时亮起。清空后变回灰色。
    private let resetButton = UIButton(type: .custom)
    private var historyBottom: Constraint?
    private var isSaving = false
    private var didShowTools = false
    /// 最近一次成功保存时的笔迹。画布上还有笔迹、且和这次不一致，才算未保存。
    private var savedDrawing = PKDrawing()
    private var isLeavePromptVisible = false
    /// 盖在笔盒上面的提示框。只保留控制器，避免把它加进父子层级后再把视图挂到窗口上。
    private var noticeController: CreativeNoticeController?
    private var noticePinTimer: Timer?
    private var isPinningNotice = false
    /// 编辑页展示只记进入这一次。保存成功后再回到页面不再记。
    private var didTrackEditShow = false

    init(image: UIImage, backgroundName: String = "bg_clean", editEntrance: Statistics.EditEntrance = .draw) {
        self.sourceImage = image
        self.backgroundName = backgroundName
        self.editEntrance = editEntrance
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupBackground()
        setupChrome()
        setupHistory()
        setupCanvas()
        photoView.image = sourceImage
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if noticeController == nil {
            restoreToolPicker()
        }
        refreshHistoryButtons()
        if !didTrackEditShow {
            didTrackEditShow = true
            Statistics.trackSkyEditShow(editEntrance)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // 提示框盖上来时系统也会进这里。那时编辑页还在，笔盒要留在遮罩下面。
        // 只有真正退出这一页，才把笔盒收掉，避免它粘到下一页。
        guard isMovingFromParent || isBeingDismissed else { return }
        toolPicker.setVisible(false, forFirstResponder: canvas)
        canvas.resignFirstResponder()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutCard()
    }

    private func setupBackground() {
        view.backgroundColor = Theme.Color.background
        let background = UIImageView(image: UIImage(named: backgroundName))
        if background.image == nil {
            print("[Draw] \(backgroundName) 资源缺失，页面只剩底色")
        }
        background.contentMode = .scaleAspectFill
        background.clipsToBounds = true
        view.addSubview(background)
        background.snp.makeConstraints { $0.edges.equalToSuperview() }
    }

    private func setupChrome() {
        let back = UIButton.secondaryBack(target: self, action: #selector(goBack))

        let title = UILabel()
        title.text = "Draw on My Sky Title".aglocal
        title.font = Theme.Font.bold(20)
        title.textColor = Theme.Color.textPrimary
        title.textAlignment = .center
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.7

        let save = UIButton(type: .custom)
        save.setTitle("Save".aglocal, for: .normal)
        save.setTitleColor(.white, for: .normal)
        save.titleLabel?.font = Theme.Font.bold(12)
        // 不要在按钮内部把字缩掉，宽度不够时应该把按钮撑开。
        save.titleLabel?.lineBreakMode = .byClipping
        save.titleLabel?.adjustsFontSizeToFitWidth = false
        // 左右留白固定，文字变长按钮就变宽。短文案仍保持设计稿的 60。
        save.contentEdgeInsets = UIEdgeInsets(top: 0, left: 16.fit, bottom: 0, right: 16.fit)
        save.setContentHuggingPriority(.required, for: .horizontal)
        save.setContentCompressionResistancePriority(.required, for: .horizontal)
        if let image = UIImage(named: "btn_draw_save") {
            // 原图 60×40，两端是半径 20 的半圆。只拉中间，圆角不会被拉扁。
            let cap = image.resizableImage(
                withCapInsets: UIEdgeInsets(top: 0, left: 20, bottom: 0, right: 20),
                resizingMode: .stretch
            )
            save.setBackgroundImage(cap, for: .normal)
        } else {
            save.backgroundColor = Theme.Color.accent
            save.layer.cornerRadius = 20.fit
            print("[DrawEditor] btn_draw_save 资源缺失，保存按钮改用纯色")
        }
        save.addTarget(self, action: #selector(saveDrawing), for: .touchUpInside)

        view.addSubviews(back, title, save)
        back.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.top.equalTo(view.safeAreaLayoutGuide)
            make.size.equalTo(44.fit)
        }
        save.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-24.fit)
            make.centerY.equalTo(back)
            make.width.greaterThanOrEqualTo(60.fit)
            make.height.equalTo(40.fit)
        }
        title.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.centerY.equalTo(back)
            make.leading.greaterThanOrEqualTo(back.snp.trailing).offset(8.fit)
            make.trailing.lessThanOrEqualTo(save.snp.leading).offset(-8.fit)
        }
    }

    private func setupHistory() {
        configureHistoryButton(undoButton, action: #selector(undoDrawing))
        configureHistoryButton(redoButton, action: #selector(redoDrawing))
        undoButton.accessibilityLabel = "Undo".aglocal
        redoButton.accessibilityLabel = "Redo".aglocal

        let reset = resetButton
        reset.setTitle("Reset".aglocal, for: .normal)
        reset.setTitleColor(Theme.Color.accent, for: .normal)
        reset.setTitleColor(Theme.Color.textSecondary, for: .disabled)
        reset.titleLabel?.font = Theme.Font.semibold(12)
        reset.backgroundColor = UIColor.white.withAlphaComponent(0.75)
        reset.layer.cornerRadius = 18.fit
        reset.accessibilityLabel = "Reset".aglocal
        reset.addTarget(self, action: #selector(resetDrawing), for: .touchUpInside)

        let row = UIView()
        view.addSubview(row)
        row.addSubviews(undoButton, redoButton, reset)
        row.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.height.equalTo(44.fit)
            historyBottom = make.bottom.equalTo(view.safeAreaLayoutGuide).offset(-108.fit).constraint
        }
        undoButton.snp.makeConstraints { make in
            make.leading.centerY.equalToSuperview()
            make.size.equalTo(40.fit)
        }
        redoButton.snp.makeConstraints { make in
            make.leading.equalTo(undoButton.snp.trailing).offset(10.fit)
            make.centerY.equalToSuperview()
            make.size.equalTo(40.fit)
        }
        reset.snp.makeConstraints { make in
            make.trailing.centerY.equalToSuperview()
            make.width.equalTo(66.fit)
            make.height.equalTo(36.fit)
        }
        refreshHistoryButtons()
    }

    private func configureHistoryButton(_ button: UIButton, action: Selector) {
        button.adjustsImageWhenDisabled = false
        button.imageView?.contentMode = .scaleAspectFit
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    private func setupCanvas() {
        card.backgroundColor = UIColor.white.withAlphaComponent(0.9)
        card.layer.cornerRadius = 30.fit
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.white.cgColor
        card.layer.shadowColor = UIColor(hex: 0x5B8ED5).cgColor
        card.layer.shadowOpacity = 0.15
        card.layer.shadowRadius = 20.fit
        card.layer.shadowOffset = CGSize(width: 0, height: 8.fit)

        photoFrame.layer.cornerRadius = 20.fit
        photoFrame.clipsToBounds = true
        photoFrame.backgroundColor = Theme.Color.emptyFill
        photoView.contentMode = .scaleAspectFill
        photoView.clipsToBounds = true

        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = .anyInput
        canvas.delegate = self

        stage.backgroundColor = .clear
        view.addSubview(stage)
        stage.addSubview(card)
        card.addSubview(photoFrame)
        photoFrame.addSubview(photoView)
        photoFrame.addSubview(canvas)

        stage.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.equalTo(view.safeAreaLayoutGuide).offset((44 + 16).fit)
            guard let history = undoButton.superview else { return }
            make.bottom.equalTo(history.snp.top).offset(-12.fit)
        }
    }

    /// 照片按比例放进中间区域，画布和照片一样大，笔迹才能对准画面。
    private func layoutCard() {
        let available = stage.bounds.insetBy(dx: 24.fit, dy: 0)
        let imageSize = sourceImage.size
        guard available.width > 1, available.height > 1,
              imageSize.width > 0, imageSize.height > 0 else { return }

        let padding = 12.fit
        let maxPhotoW = available.width - padding * 2
        let maxPhotoH = available.height - padding * 2
        guard maxPhotoW > 1, maxPhotoH > 1 else { return }

        var photoW = maxPhotoW
        var photoH = photoW * imageSize.height / imageSize.width
        if photoH > maxPhotoH {
            photoH = maxPhotoH
            photoW = photoH * imageSize.width / imageSize.height
        }
        let cardW = photoW + padding * 2
        let cardH = photoH + padding * 2
        card.frame = CGRect(
            x: (stage.bounds.width - cardW) / 2,
            y: (stage.bounds.height - cardH) / 2,
            width: cardW,
            height: cardH)
        photoFrame.frame = CGRect(x: padding, y: padding, width: photoW, height: photoH)
        photoView.frame = photoFrame.bounds
        canvas.frame = photoFrame.bounds
    }

    private func showToolPicker() {
        let firstTime = !didShowTools
        if firstTime {
            didShowTools = true
            toolPicker.addObserver(canvas)
            toolPicker.addObserver(self)
        }
        toolPicker.setVisible(true, forFirstResponder: canvas)
        canvas.becomeFirstResponder()
        if noticeController != nil {
            pinNoticeAboveToolPicker()
        }
        // 笔盒的 undoManager 要等画布成为第一响应者之后才稳定。
        if firstTime {
            observeUndoManager()
        }
    }

    private func observeUndoManager() {
        if let undoManager = canvas.undoManager {
            let names: [Notification.Name] = [
                .NSUndoManagerCheckpoint,
                .NSUndoManagerDidUndoChange,
                .NSUndoManagerDidRedoChange
            ]
            for name in names {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(refreshHistoryButtons),
                    name: name, object: undoManager)
            }
        }
    }

    func toolPickerFramesObscuredDidChange(_ toolPicker: PKToolPicker) {
        let obscured = toolPicker.frameObscured(in: view)
        let lift = obscured.isEmpty ? 108.fit : obscured.height + 12.fit
        historyBottom?.update(offset: -lift)
        view.layoutIfNeeded()
        if noticeController != nil {
            pinNoticeAboveToolPicker()
        }
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        refreshHistoryButtons()
    }

    @objc private func refreshHistoryButtons() {
        let undoManager = canvas.undoManager
        let canUndo = undoManager?.canUndo == true
        let canRedo = undoManager?.canRedo == true
        undoButton.isEnabled = canUndo
        redoButton.isEnabled = canRedo
        undoButton.setImage(UIImage(named: canUndo ? "btn_draw_undo_active" : "btn_draw_undo"), for: .normal)
        redoButton.setImage(UIImage(named: canRedo ? "btn_draw_redo-1" : "btn_draw_redo"), for: .normal)
        // 只看画布上还有没有笔迹。撤销到空白时也变回灰色。
        resetButton.isEnabled = !canvas.drawing.strokes.isEmpty
    }

    @objc private func undoDrawing() {
        canvas.undoManager?.undo()
        refreshHistoryButtons()
    }

    @objc private func redoDrawing() {
        canvas.undoManager?.redo()
        refreshHistoryButtons()
    }

    /// 清空笔迹，并丢掉撤销记录。重置之后撤销和重做都回到灰色。
    @objc private func resetDrawing() {
        guard !canvas.drawing.strokes.isEmpty else { return }
        canvas.drawing = PKDrawing()
        canvas.undoManager?.removeAllActions()
        refreshHistoryButtons()
    }

    /// 画布上有笔迹，并且和上次保存的内容不一样。空白画布直接返回。
    private var hasUnsavedStrokes: Bool {
        guard !canvas.drawing.strokes.isEmpty else { return false }
        return canvas.drawing != savedDrawing
    }

    /// 没保存过的笔迹不能直接返回。侧滑和返回按钮走同一条判断。
    /// 一笔都没画时，画布对象也可能和空白 PKDrawing 不相等，不能据此弹保存提醒。
    func navigationShouldCancelPop() -> Bool {
        if isSaving || isLeavePromptVisible { return true }
        guard hasUnsavedStrokes else { return false }
        // 侧滑回调里不能当场 present，延到下一轮再出弹窗。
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

    @objc private func saveDrawing() {
        guard !isSaving else { return }
        // 编辑页 Save 对应场景 sky。没买就停在编辑页，画的内容还在。
        SubManager.gate(.sky) { [weak self] in
            self?.commitDrawing()
        }
    }

    private func commitDrawing() {
        guard !isSaving else { return }
        guard let image = compositeImage() else {
            showToast("Couldn't save the drawing. Please try again.".aglocal)
            print("[DrawEditor] 合成涂鸦失败")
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
                    self.savedDrawing = self.canvas.drawing
                    self.presentSavedNotice()
                } else {
                    let message = error?.localizedDescription ?? "Couldn't save the drawing. Please try again.".aglocal
                    self.showToast("Couldn't save the drawing. Please try again.".aglocal)
                    print("[DrawEditor] 保存失败: \(message)")
                }
            }
        }
    }

    private func presentSavedNotice() {
        guard presentedViewController == nil else { return }
        Statistics.trackSkyEditSave(editEntrance)
        presentNotice(CreativeNoticeController(kind: .saved))
    }

    private func presentLeaveNotice() {
        guard presentedViewController == nil else {
            isLeavePromptVisible = false
            return
        }
        let notice = CreativeNoticeController(kind: .leave)
        Statistics.trackSkyEditLeaveShow(editEntrance)
        notice.onCancel = { [weak self] in
            self?.isLeavePromptVisible = false
        }
        notice.onConfirm = { [weak self] in
            guard let self else { return }
            self.isLeavePromptVisible = false
            Statistics.trackSkyEditLeaveConfirm(self.editEntrance)
            // 用户已经确认丢掉修改，避免 pop 过程中侧滑再拦一次。
            self.savedDrawing = self.canvas.drawing
            self.navigationController?.popViewController(animated: true)
        }
        presentNotice(notice)
    }

    /// 提示框直接盖在系统笔盒上面。模态弹出会计入页面消失，笔盒会被系统收掉，取消后也打不开。
    private func presentNotice(_ notice: CreativeNoticeController) {
        guard noticeController == nil else { return }
        guard let hostWindow = view.window else {
            print("[DrawEditor] 找不到窗口，提示框无法显示")
            isLeavePromptVisible = false
            return
        }
        noticeController = notice
        let userConfirm = notice.onConfirm
        let userCancel = notice.onCancel
        notice.onConfirm = { [weak self] in
            self?.closeNotice(restorePicker: userConfirm == nil)
            userConfirm?()
        }
        notice.onCancel = { [weak self] in
            self?.closeNotice(restorePicker: true)
            userCancel?()
        }

        addNoticeView(notice, to: hostWindow)
        showToolPicker()
        pinNoticeAboveToolPicker()
        startPinningNotice()
    }

    /// 视图挂在 window 上，不调用 addChild。子控制器的视图一旦离开父视图，系统关闭时会直接崩。
    private func addNoticeView(_ notice: CreativeNoticeController, to window: UIWindow) {
        notice.view.frame = window.bounds
        notice.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(notice.view)
        notice.playEntrance()
    }

    /// 系统笔盒挂在 window 上，而且会反复把自己放到最前。提示框存在期间一直把它压在遮罩下面。
    private func startPinningNotice() {
        noticePinTimer?.invalidate()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.pinNoticeAboveToolPicker()
        }
        RunLoop.main.add(timer, forMode: .common)
        noticePinTimer = timer
    }

    private func closeNotice(restorePicker: Bool) {
        noticePinTimer?.invalidate()
        noticePinTimer = nil
        noticeController = nil
        guard restorePicker else { return }
        restoreToolPicker()
    }

    private func restoreToolPicker() {
        showToolPicker()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.noticeController == nil, self.view.window != nil else { return }
            self.showToolPicker()
        }
    }

    /// 把提示框整层挪到笔盒上面。笔盒在另一个 window 时，提示框也跟过去，否则遮罩盖不住它。
    private func pinNoticeAboveToolPicker() {
        guard !isPinningNotice else { return }
        guard let noticeView = noticeController?.view, noticeView.superview != nil else { return }
        isPinningNotice = true
        defer { isPinningNotice = false }

        let windows = view.window?.windowScene?.windows ?? []
        for window in windows {
            guard let palette = paletteView(in: window),
                  let paletteRoot = windowLevelView(containing: palette, in: window) else { continue }
            if noticeView.window !== window {
                noticeView.frame = window.bounds
                window.addSubview(noticeView)
            }
            guard let noticeRoot = windowLevelView(containing: noticeView, in: window),
                  noticeRoot !== paletteRoot else { continue }
            // 已经在笔盒上面就不要反复插入，避免触发布局循环。
            if window.subviews.last !== noticeRoot {
                window.insertSubview(noticeRoot, aboveSubview: paletteRoot)
            }
            return
        }
        if let window = noticeView.window, window.subviews.last !== noticeView {
            window.bringSubviewToFront(noticeView)
        }
    }

    /// 笔盒的私有视图类名里带 PKPalette 或 PKToolPicker。取离 window 最近的那一层。
    private func paletteView(in window: UIWindow) -> UIView? {
        var best: UIView?
        var bestDepth = Int.max
        func walk(_ view: UIView, depth: Int) {
            let name = NSStringFromClass(type(of: view))
            if name.contains("PKPalette") || name.contains("PKToolPicker") {
                if depth < bestDepth {
                    best = view
                    bestDepth = depth
                }
            }
            for child in view.subviews {
                walk(child, depth: depth + 1)
            }
        }
        walk(window, depth: 0)
        return best
    }

    private func windowLevelView(containing view: UIView, in window: UIWindow) -> UIView? {
        var current = view
        while let parent = current.superview, parent !== window {
            current = parent
        }
        return current.superview === window ? current : nil
    }

    /// 按屏幕上看到的比例，把原图和笔迹合成一张图。
    private func compositeImage() -> UIImage? {
        let bounds = photoFrame.bounds
        guard bounds.width > 1, bounds.height > 1 else { return nil }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = UIScreen.main.scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: bounds.size, format: format)
        let ink = canvas.drawing.image(from: canvas.bounds, scale: format.scale)
        return renderer.image { _ in
            sourceImage.draw(in: CGRect(origin: .zero, size: bounds.size))
            ink.draw(in: CGRect(origin: .zero, size: bounds.size))
        }
    }
}
