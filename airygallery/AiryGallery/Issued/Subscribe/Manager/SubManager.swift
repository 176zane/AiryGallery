//
//  SubManager.swift
//  VideoCutter
//
//  Created by 李阳 on 2021/8/24.
//  Copyright © 2021 gomo. All rights reserved.
//

import UIKit 
import SwifterKnife

/*
订阅页和开屏广告不共用一个window
当订阅页展示的时候,退后台回前台展示开屏广告的时候,
能看到下面订阅页的关闭按钮,因为谷歌的广告控制器是透明的
*/
fileprivate let subscribeWindow: UIWindow = {
    let window = UIWindow(frame: UIScreen.main.bounds)
    window.windowLevel = UIWindow.Level.init(UIWindow.Level.alert.rawValue + 1)
    window.isHidden = true
    window.rootViewController = UIViewController()
    window.rootViewController?.view = UIView(frame: UIScreen.main.bounds)
    return window
}()
  
class SubManager: NSObject {
    static var window: UIWindow {
        subscribeWindow
    }
    
    static func canOpen(_ scene: SubscribeScene) -> Bool {
        return subscribeCfg(for: scene) != nil
    }

    /// 这个操作要先过订阅页。
    /// 已经订阅，或者这个场景的订阅页打不开（开关关了、没有价格），直接继续。
    /// 订阅页打开后，只有购买成功才继续；关掉页面就停在原地。
    static func gate(_ scene: SubscribeScene, proceed: @escaping () -> Void) {
        if IAP.isPurchased || !canOpen(scene) {
            proceed()
            return
        }
        let opened = show(from: scene) { purchased in
            guard purchased else { return }
            proceed()
        }
        // 样式不支持时 show 会回调失败并返回 false。不能把删除或保存卡死。
        if !opened && !IAP.isPurchased {
            proceed()
        }
    }
    
    static func subscribeCfg(for scene: SubscribeScene) -> SubscribeCfg? { 
        guard !IAP.isPurchased else {
            Console.trace("未能打开场景\(scene)，已经是VIP", tag: .subscribe)
            return nil
        }
        
        guard let cfg = subscribeCfgWithDefault(for: scene) else {
            Console.trace("未获取到场景\(scene)配置模型", tag: .subscribe)
            return nil
        }
        guard cfg.open else {
            Console.trace("场景\(scene)配置模型的open字段为0", tag: .subscribe)
            return nil
        }
        guard !cfg.sku_list.isEmpty else {
            Console.trace("场景\(scene)未配置价格ID", tag: .subscribe)
            return nil
        }
        return cfg
    } 
    
    static private func subscribeCfgWithDefault(for scene: SubscribeScene) -> SubscribeCfg? {
        if let cfg = IssuedManager.subscribeCfg(where: { $0.scene == scene }) {
            return cfg
        }
        return SubscribeCfg(scene: scene)
    }
    
    
    @discardableResult
    static func show(from scene: SubscribeScene,
                     dismiss: ((Bool) -> Void)? = nil) -> Bool {
        let window = self.window
        return show(from: scene, on: window) {
            window.isHidden = false
        } dismiss: {
            window.isHidden = true
            dismiss?($0)
        }
    }
    
    @discardableResult fileprivate
    static func show(from scene: SubscribeScene,
                     on superView: UIView,
                     willShow: @escaping () -> Void,
                     dismiss: ((Bool) -> Void)? = nil) -> Bool {
        if IAP.isPurchased {
            dismiss?(true)
            return false
        }
        guard let cfg = subscribeCfg(for: scene) else { return false }
        let style = cfg.style

        let view: SubscribeBaseView
        switch style {
        case 1:
            view = Subscribe1View(cfg: cfg)
        case 2:
            view = Subscribe2View(cfg: cfg)
        default:
            Console.trace("场景\(scene)配置模型的 style\(style) 不支持", tag: .subscribe)
            dismiss?(false)
            return false
        }
         
        willShow()
        view.show(on: superView) {
            dismiss?($0)
        }
        return true
    }
}

extension SubManager {
    @objc static var aid: Int {
        IssuedManager.shared.subModel.aid
    }
}

extension SubManager {
    /// 测试入口：忽略 VIP 状态，按场景打开订阅页；可强制样式与挽留
    @discardableResult
    static func showDebug(scene: SubscribeScene,
                          forceStyle: Int? = nil,
                          forceDetainOpen: Bool? = nil) -> Bool {
        // 假想未订阅，避免 IAP.isPurchased 拦截
        IAP.assumePurchased = false
        
        let cfg: SubscribeCfg
        if let remote = IssuedManager.subscribeCfg(where: { $0.scene == scene }) {
            cfg = remote
        } else {
            cfg = SubscribeCfg(scene: scene)
        }
        cfg.configureForDebug(style: forceStyle, detainOpen: forceDetainOpen)
        
        let view: SubscribeBaseView
        switch cfg.style {
        case 1:
            view = Subscribe1View(cfg: cfg)
        case 2:
            view = Subscribe2View(cfg: cfg)
        default:
            Console.trace("Debug 不支持 style \(cfg.style)", tag: .subscribe)
            return false
        }
        
        let window = self.window
        window.isHidden = false
        view.show(on: window) { _ in
            window.isHidden = true
        }
        return true
    }
}

 
extension Console.Tag {
    static let subscribe: Console.Tag = .init(rawValue: "[Subscribe]")
}
