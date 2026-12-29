//
//  App+Add.swift
//  Toonpics
//
//  Created by 李阳 on 2022/4/28.
//

import UIKit
import SnapKit
import SwifterKnife
import SwiftyTiger
import SwiftyIssued

extension App {
    struct Environment: OptionSet {
        let rawValue: Int
        init(rawValue: Int) {
            self.rawValue = rawValue
        }
        static var debug: Environment { .init(rawValue: 1 << 0) }
        static var release: Environment { .init(rawValue: 1 << 1) }
        static var development: Environment { .init(rawValue: 1 << 2) }
        static var distributed: Environment { .init(rawValue: 1 << 3) }
    }
    
    static var environment: Environment = {
        var envir: Environment = []
        #if DEBUG
        envir.formUnion(.debug)
        #else
        envir.formUnion(.release)
        #endif
        
        #if DEVELOPMENT
        envir.formUnion(.development)
        #else
        envir.formUnion(.distributed)
        #endif
        
        return envir
    }()
    /// false表示正式环境，true表示测试服环境
    static var isDevelopment: Bool {
        #if DEVELOPMENT
        return true
        #else
        return false
        #endif
    }
    /// 日志开关，需要开启日志请直接返回true，
    static var logEnable: Bool {
        return true
    }
    /// 是否是我们平常开发写代码的调试模式
    static var isCoding: Bool {
        #if DEVELOPMENT
        #if DEBUG
        return true
        #else
        return false
        #endif
        #else
        return false
        #endif
    }
    
    static let devAppID = "6752376887"
    static let disAppID = "6821302889"
    
    static var appID: String {
        #if DEVELOPMENT
        return devAppID
        #else
        return disAppID
        #endif
    }
     
    static var isFirstLaunch: Bool {
        get { Tiger.isFirstLaunch }
        set { Tiger.isFirstLaunch = newValue }
    }
    
    static var issuedLaunchTs: CFTimeInterval {
        Issued.launchTimeInterval
    }
    
}

// MARK: - 全屏遮罩 / 弹窗统一挂到 Key Window

/// 删除确认、清理进度、AI 隐私/Loading、Recap 等全屏层级 UI 统一挂到 key window，避免被父视图裁剪或压在导航栈下层。
enum OverlayKeyWindowPresenter {

    /// 优先 key window；极少数场景（如 window 尚未就绪）回退到 `Screen.currentWindow`
    static var preferredHostWindow: UIWindow? {
        Screen.keyWindow ?? Screen.currentWindow
    }

    /// 将 `overlay` 铺满宿主；优先 key window，失败时用 `fallbackHost`（通常为发起展示的 VC.view）
    @discardableResult
    static func addFullscreenOverlay(_ overlay: UIView, fallbackHost: UIView) -> UIView {
        let host: UIView
        if let window = preferredHostWindow {
            host = window
        } else {
            host = fallbackHost
        }
        host.addSubview(overlay)
        overlay.snp.makeConstraints { $0.edges.equalToSuperview() }
        host.layoutIfNeeded()
        return host
    }
}


extension CFTimeInterval {
    public var coseTime: CFTimeInterval {
        CACurrentMediaTime() - self
    }
    var costStr: String {
        "\(Int(CACurrentMediaTime() - self))"
    }
} 
