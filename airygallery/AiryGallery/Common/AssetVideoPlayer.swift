//
//  AssetVideoPlayer.swift
//  AiryGallery
//
//  照片详情页单张卡片里的视频播放。天空、年鉴、清理三个详情页共用。
//
//  视频多的时候，翻到后面容易播不了。这里做三件事：
//  1. 取视频的请求可以取消。卡片换内容或被复用时立刻取消，新页面不用排在一堆旧请求后面。
//  2. 播放器只在真正开播时创建，滑走就释放。硬件解码器数量有限，不能让每张预加载的卡片都占一个。
//  3. 播放失败时丢掉播放器重建一次；还失败就停在封面上，等用户再点。
//

import UIKit
import Photos
import AVFoundation

final class AssetVideoPlayer {

    /// 是否正在播放。卡片据此显示或隐藏中间的播放按钮。
    var onPlayingChanged: ((Bool) -> Void)?

    private(set) var isPlaying = false

    /// 放 AVPlayerLayer 的黑底视图。有播放器时显示，释放后隐藏，露出下面的封面图。
    private let container: UIView
    /// 日志前缀，区分是哪个模块的详情页。
    private let logTag: String

    private var identifier: String?
    private var requestID: PHImageRequestID?
    private var avAsset: AVAsset?
    private var player: AVPlayer?
    private var playerLayer: AVPlayerLayer?
    private var endObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    /// 等播放层出第一帧。出来之前黑底一直隐藏，露出下面的封面。
    private var readyObservation: NSKeyValueObservation?
    /// 资源还没回来时就要求了播放（自动播放或用户点击），资源到了立刻开播。
    private var wantsPlay = false
    /// 这条视频已经因为失败重建过一次。
    private var didRetry = false

    init(container: UIView, logTag: String) {
        self.container = container
        self.logTag = logTag
        container.isHidden = true
    }

    deinit {
        if let requestID {
            AssetImageLoader.shared.cancel(requestID)
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        statusObservation?.invalidate()
        readyObservation?.invalidate()
    }

    // MARK: - 对外接口

    /// 换成另一条资源。不是视频时只清空，不发请求。
    /// 这里只取 AVAsset，不建播放器，预加载的卡片不会占用解码器。
    func load(_ asset: PHAsset?) {
        reset()
        guard let asset, asset.mediaType == .video else { return }
        let id = asset.localIdentifier
        identifier = id
        requestID = AssetImageLoader.shared.requestAVAsset(for: asset) { [weak self] avAsset in
            // 卡片已经换成别的资源，这次结果作废。
            guard let self, self.identifier == id else { return }
            self.requestID = nil
            guard let avAsset else {
                print("[\(self.logTag)] 视频资源没有取到 \(id)，停在封面")
                self.wantsPlay = false
                self.setPlaying(false)
                return
            }
            self.avAsset = avAsset
            if self.wantsPlay {
                self.startPlayback()
            }
        }
    }

    /// 开播。资源还没回来就先记下，回来后自动开始。
    func play() {
        guard identifier != nil else { return }
        wantsPlay = true
        guard avAsset != nil else { return }
        startPlayback()
    }

    /// 用户点了暂停：保留播放器和进度，再点从原位置继续。
    func pause() {
        wantsPlay = false
        player?.pause()
        setPlaying(false)
    }

    /// 滑走或页面消失：停播并释放播放器，把解码器还给系统。
    /// AVAsset 留着，滑回来时不用重新请求。
    func stop() {
        wantsPlay = false
        releasePlayer()
        setPlaying(false)
    }

    /// 卡片复用或换内容：取消请求，什么都不留。
    func reset() {
        if let requestID {
            AssetImageLoader.shared.cancel(requestID)
        }
        requestID = nil
        identifier = nil
        avAsset = nil
        didRetry = false
        stop()
    }

    /// 卡片布局变化时调用，让画面跟着黑底一起缩放。
    func layout() {
        playerLayer?.frame = container.bounds
    }

    // MARK: - 播放器

    private func startPlayback() {
        if player == nil {
            guard let avAsset else { return }
            buildPlayer(with: avAsset)
        }
        player?.play()
        setPlaying(true)
    }

    private func buildPlayer(with asset: AVAsset) {
        releasePlayer()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            // 音频会话失败不影响画面，静音继续播。
            print("[\(logTag)] 音频会话失败，继续播画面: \(error.localizedDescription)")
        }

        let item = AVPlayerItem(asset: asset)
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.actionAtItemEnd = .pause

        let layer = AVPlayerLayer(player: newPlayer)
        layer.videoGravity = .resizeAspectFill
        layer.frame = container.bounds
        container.layer.addSublayer(layer)
        // 先不露出黑底：第一帧解码出来之前播放层是空的，露出来就会盖住封面闪一下黑。
        container.isHidden = true

        player = newPlayer
        playerLayer = layer

        // 第一帧可以显示了再淡入，封面和视频画面无缝衔接。
        readyObservation = layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async {
                self?.revealPlayer(layer)
            }
        }

        // 播完回到开头，显示播放按钮，方便再点一次。
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.player?.seek(to: .zero)
            self.pause()
        }

        // 解码器被占满、媒体服务重置等情况下，item 会直接变成 failed，之后再 play 也没反应。
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            let message = item.error?.localizedDescription ?? "未知错误"
            DispatchQueue.main.async {
                self?.handleFailure(message)
            }
        }
    }

    /// 播放失败：丢掉坏掉的播放器。还想播且没重试过，就重建一次；否则停在封面。
    private func handleFailure(_ message: String) {
        print("[\(logTag)] 视频播放失败 \(identifier ?? "-"): \(message)")
        let shouldRetry = wantsPlay && !didRetry
        releasePlayer()
        if shouldRetry {
            didRetry = true
            startPlayback()
        } else {
            wantsPlay = false
            setPlaying(false)
        }
    }

    private func releasePlayer() {
        player?.pause()
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        statusObservation?.invalidate()
        statusObservation = nil
        readyObservation?.invalidate()
        readyObservation = nil
        container.layer.removeAllAnimations()
        container.alpha = 1
        playerLayer?.removeFromSuperlayer()
        playerLayer = nil
        player?.replaceCurrentItem(with: nil)
        player = nil
        container.isHidden = true
    }

    /// 第一帧就绪后淡入视频画面。播放器已经换掉或释放时不处理。
    private func revealPlayer(_ layer: AVPlayerLayer) {
        guard playerLayer === layer, container.isHidden else { return }
        readyObservation?.invalidate()
        readyObservation = nil
        container.alpha = 0
        container.isHidden = false
        UIView.animate(withDuration: 0.15) {
            self.container.alpha = 1
        }
    }

    private func setPlaying(_ playing: Bool) {
        guard playing != isPlaying else { return }
        isPlaying = playing
        onPlayingChanged?(playing)
    }
}
