//
//  DetainManager.swift
//  VideoCutter
//
//  Created by 李阳 on 2021/9/6.
//  Copyright © 2021 gomo. All rights reserved.
//

import Foundation 
import SwifterKnife

enum DetainManager {
    @discardableResult
    static func show(with cfg: SubscribeCfg,
                     on view: SubscribeBaseView,
                     dismiss: ((Bool) -> Void)? = nil) -> Bool {
        let scene = cfg.scene.rawValue
        
        guard cfg.detainment_open else {
            Console.trace("场景\(scene) 挽留开关关闭", tag: .subscribe)
            return false
        }
        guard !cfg.detainment_sku_list.isEmpty else {
            Console.trace("场景\(scene) 未配置挽留价格ID", tag: .subscribe)
            return false
        }
        
        let style = cfg.detainment_style
        let detainView: DetainView
        switch style {
        case 1001:
            detainView = Detain1001View(cfg: cfg)
        default:
            Console.trace("不支持挽留窗样式 \(style)", tag: .subscribe)
            return false
        } 
        detainView.show(on: view) {
            dismiss?($0)
        }
        return true
    } 
}
