//
//  CollageCanvasView.swift
//  AiryGallery
//
//  拼图画布。每格可以双指缩放、单指拖动，松手后保证图片仍盖住格子。
//  手势和导出方式对齐 tidyalbums 的 CollageCanvasView。
//

import UIKit
import SwifterKnife

final class CollageCanvasView: UIView {

    var images: [UIImage] = [] {
        didSet { rebuildCells() }
    }

    /// 用户缩放或拖动了某一格。布局本身重排不会触发。
    var onUserAdjust: (() -> Void)?

    private var cells: [CollageCellView] = []
    private let spacing: CGFloat = 4.fit

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateCellFrames()
    }

    private func rebuildCells() {
        cells.forEach { $0.removeFromSuperview() }
        cells.removeAll()
        for image in images {
            let cell = CollageCellView()
            cell.image = image
            cell.onUserAdjust = { [weak self] in
                self?.onUserAdjust?()
            }
            addSubview(cell)
            cells.append(cell)
        }
        updateCellFrames()
    }

    private func updateCellFrames() {
        guard !cells.isEmpty, bounds.width > 1, bounds.height > 1 else { return }
        let frames = CollageLayout.layout(for: cells.count).realFrames(in: bounds.size, spacing: spacing)
        for (index, frame) in frames.enumerated() where index < cells.count {
            cells[index].frame = frame
        }
    }

    /// 把当前画布（含用户缩放和拖动后的位置）导出成一张图。
    func exportImage() -> UIImage? {
        guard bounds.width > 1, bounds.height > 1 else { return nil }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = UIScreen.main.scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(bounds: bounds, format: format)
        return renderer.image { context in
            layer.render(in: context.cgContext)
        }
    }
}

/// 一格拼图：图片按比例铺满，可缩放、可拖动，不能缩到露出底色。
private final class CollageCellView: UIView, UIGestureRecognizerDelegate {

    var image: UIImage? {
        didSet {
            imageView.image = image
            resetImageLayout()
        }
    }

    private let imageView = UIImageView()
    var onUserAdjust: (() -> Void)?

    private let pinchGesture = UIPinchGestureRecognizer()
    private let panGesture = UIPanGestureRecognizer()
    private var imageScale: CGFloat = 1
    private var imageOffset: CGPoint = .zero
    private var pinchStartScale: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        backgroundColor = UIColor(hex: 0xD9D9D9)
        imageView.contentMode = .scaleAspectFill
        addSubview(imageView)

        pinchGesture.addTarget(self, action: #selector(handlePinch(_:)))
        pinchGesture.delegate = self
        addGestureRecognizer(pinchGesture)

        panGesture.addTarget(self, action: #selector(handlePan(_:)))
        panGesture.delegate = self
        addGestureRecognizer(panGesture)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 图片往往在格子还没有尺寸时就设好了，等 frame 出来再铺一次。
        if imageView.frame.isEmpty {
            resetImageLayout()
        }
    }

    private func resetImageLayout() {
        guard image != nil, bounds.width > 0, bounds.height > 0 else { return }
        imageScale = 1
        imageOffset = .zero
        applyTransform()
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        guard image != nil else { return }
        switch gesture.state {
        case .began:
            pinchStartScale = imageScale
        case .changed:
            let next = pinchStartScale * gesture.scale
            imageScale = min(4, max(minimumScale, next))
            applyTransform()
            onUserAdjust?()
        default:
            clampOffset(animated: true)
        }
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard image != nil else { return }
        // 缩放过程中不吃拖动，避免两个手势把图片拽飞。
        if pinchGesture.state == .began || pinchGesture.state == .changed { return }
        let translation = gesture.translation(in: self)
        gesture.setTranslation(.zero, in: self)
        imageOffset.x += translation.x
        imageOffset.y += translation.y
        applyTransform()
        onUserAdjust?()
        if gesture.state == .ended || gesture.state == .cancelled {
            clampOffset(animated: true)
        }
    }

    private func applyTransform() {
        guard let image, bounds.width > 0, bounds.height > 0 else { return }
        let base = fittedSize(for: image)
        let width = base.width * imageScale
        let height = base.height * imageScale
        imageView.frame = CGRect(
            x: (bounds.width - width) / 2 + imageOffset.x,
            y: (bounds.height - height) / 2 + imageOffset.y,
            width: width,
            height: height)
    }

    /// 刚好盖住格子的缩放。再小就会露出格子底色。
    private var minimumScale: CGFloat {
        guard let image, bounds.width > 0, bounds.height > 0 else { return 1 }
        let base = fittedSize(for: image)
        let widthRatio = bounds.width / max(base.width, 0.001)
        let heightRatio = bounds.height / max(base.height, 0.001)
        return max(0, min(widthRatio, heightRatio))
    }

    /// 按 aspect fill 算出缩放前的图片尺寸，至少一边贴齐格子。
    private func fittedSize(for image: UIImage) -> CGSize {
        let aspect = image.size.width / max(image.size.height, 0.001)
        let cellAspect = bounds.width / max(bounds.height, 0.001)
        if aspect > cellAspect {
            let height = bounds.height
            return CGSize(width: height * aspect, height: height)
        }
        let width = bounds.width
        return CGSize(width: width, height: width / max(aspect, 0.001))
    }

    private func clampOffset(animated: Bool) {
        let frame = imageView.frame
        var dx: CGFloat = 0
        var dy: CGFloat = 0
        if frame.width >= bounds.width {
            if frame.minX > 0 { dx = -frame.minX }
            if frame.maxX < bounds.width { dx = bounds.width - frame.maxX }
        } else {
            dx = (bounds.width - frame.width) / 2 - frame.origin.x
        }
        if frame.height >= bounds.height {
            if frame.minY > 0 { dy = -frame.minY }
            if frame.maxY < bounds.height { dy = bounds.height - frame.maxY }
        } else {
            dy = (bounds.height - frame.height) / 2 - frame.origin.y
        }
        imageOffset.x += dx
        imageOffset.y += dy
        let updates = { self.applyTransform() }
        if animated {
            UIView.animate(withDuration: 0.2, animations: updates)
        } else {
            updates()
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        false
    }
}
