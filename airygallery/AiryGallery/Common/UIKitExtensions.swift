//
//  UIKitExtensions.swift
//  litegallery
//
//  常用 UIKit 便捷扩展，减少样板代码。
//

import UIKit

// MARK: - UIColor

extension UIColor {
    /// 通过 0xRRGGBB 十六进制值创建颜色
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: alpha)
    }
}

// MARK: - UIView

extension UIView {
    /// 链式添加多个子视图
    func addSubviews(_ views: UIView...) {
        views.forEach { addSubview($0) }
    }

    /// 设置部分圆角
    func roundCorners(_ corners: CACornerMask, radius: CGFloat) {
        layer.cornerRadius = radius
        layer.maskedCorners = corners
        layer.masksToBounds = true
    }

    /// 添加统一风格的卡片阴影
    func applyCardShadow() {
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.06
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 4)
        layer.masksToBounds = false
    }
}

// MARK: - UIViewController

extension UIViewController {
    /// 顶部轻提示 Toast
    func showToast(_ message: String, duration: TimeInterval = 2.0) {
        let toast = ToastView(message: message)
        toast.show(in: view, duration: duration)
    }
}

// MARK: - UIImage

extension UIImage {
    /// 生成纯色图片（用于占位、背景）
    static func solid(_ color: UIColor, size: CGSize = CGSize(width: 1, height: 1)) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            color.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }
}

// MARK: - 通用轻提示视图

final class ToastView: UIView {
    private let label = UILabel()

    init(message: String) {
        super.init(frame: .zero)
        backgroundColor = UIColor.black.withAlphaComponent(0.82)
        layer.cornerRadius = 12
        layer.masksToBounds = true

        label.text = message
        label.textColor = .white
        label.font = Theme.Font.medium(14)
        label.numberOfLines = 0
        label.textAlignment = .center
        addSubview(label)
        label.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(in container: UIView, duration: TimeInterval) {
        container.addSubview(self)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            centerXAnchor.constraint(equalTo: container.centerXAnchor),
            topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor, constant: 24),
            leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 32),
            trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -32),
        ])
        alpha = 0
        transform = CGAffineTransform(translationX: 0, y: -10)
        UIView.animate(withDuration: 0.25) {
            self.alpha = 1
            self.transform = .identity
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            UIView.animate(withDuration: 0.25, animations: {
                self.alpha = 0
                self.transform = CGAffineTransform(translationX: 0, y: -10)
            }) { _ in
                self.removeFromSuperview()
            }
        }
    }
}
