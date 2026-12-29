//
//  CleanThumbView.swift
//  AiryGallery
//
//  可复用的 PHAsset 缩略图：按 identifier 异步加载，并在 cell 复用时取消旧请求。
//

import UIKit

final class CleanThumbView: UIImageView {

    /// 当前正在展示的资源 id，用来丢掉过期回调
    private var currentIdentifier: String?
    /// PhotoKit 请求句柄，复用时取消
    private var requestID: Int32?

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .scaleAspectFill
        clipsToBounds = true
        backgroundColor = Theme.Color.separator
    }

    /// UIImageView 没有无参指定初始化器，列表 cell 需要这个入口
    convenience init() {
        self.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 绑定资源并异步加载缩略图。同一张图重复绑定时不重载，避免扫描页轮询闪烁。
    func configure(identifier: String, targetSize: CGSize) {
        if currentIdentifier == identifier, image != nil { return }
        currentIdentifier = identifier
        image = nil
        contentMode = .scaleAspectFill
        backgroundColor = Theme.Color.separator
        AssetImageLoader.shared.cancel(requestID)
        requestID = AssetImageLoader.shared.requestThumbnail(for: identifier, targetSize: targetSize) { [weak self] img in
            guard let self, self.currentIdentifier == identifier else { return }
            self.image = img
        }
    }

    /// cell 离开屏幕时取消未完成的请求，避免错图
    func prepareForReuse() {
        AssetImageLoader.shared.cancel(requestID)
        currentIdentifier = nil
        image = nil
    }
}
