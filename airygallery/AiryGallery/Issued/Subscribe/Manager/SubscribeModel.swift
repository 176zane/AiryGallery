//
//  SubscribeModel.swift
//  Toonpics
//
//  Created by 李阳 on 2022/7/22.
//

import Foundation
import SwiftyIssued
import SwifterKnife

/// 订阅场景。rawValue 就是运营表里的 scene，不要改数字。
enum SubscribeScene: Int, CaseIterable {
    /// 1 first start page：首次打开
    case firstLaunch = 1
    /// 2 start page：非首次打开
    case secondLaunch = 2
    /// 3 clean：清理页点删除，天空相册点 Clean 或删除，年鉴详情点删除
    case clean = 3
    /// 4 sky：编辑页点 Save（涂鸦、拼图）
    case sky = 4
    /// 5 upper right：一级页面右上角会员按钮
    case upperRight = 5
    
    /// 订阅页统计入口
    var subEntrance: Int {
        self.rawValue
    }
    /// 挽留页统计入口
    var detainEntrance: Int {
        self.rawValue + 1000
    }
}

final class SubscribeCfg {
    fileprivate(set) var aid: Int = 0
    private(set) var open: Bool = true
    private(set) var scene: SubscribeScene = .firstLaunch
    private(set) var style: Int = 2
    private(set) var auto_sub: Bool = false
    private(set) var sku_list: [IAP.ProductID] = []
    private(set) var auto_sku_list: [IAP.ProductID] = []
    private(set) var Close_countdown: Int = 0
    private(set) var detainment_style: Int = 10
    private(set) var detainment_open: Bool = false
    private(set) var detainment_sku_list: [IAP.ProductID] = []
    
    init(scene: SubscribeScene) {
        self.scene = scene
        reset()
    }
    init?(json: JSON) {
        guard let sceneV = json["scene"].int,
              let scene = SubscribeScene(rawValue: sceneV) else { return nil }
        self.scene = scene
        aid ??= json["aid"].int
        open ??= json["open"].bool
        style ??= json["style"].int
        auto_sub ??= json["auto_sub"].bool
        
        func handleId(_ key: String) -> [IAP.ProductID]? {
            guard let ids = json[key].arrayObject as? [String],
                  !ids.isEmpty else { return nil }
            return ids.compactMap(IAP.ProductID.init(_:))
        }
        sku_list ??= handleId("sku_list")
        Close_countdown ??= json["Close_countdown"].int
        detainment_style ??= json["detainment_style"].int
        detainment_open ??= json["detainment_open"].bool
        detainment_sku_list ??= handleId("detainment_sku_list")
        auto_sku_list ??= handleId("auto_sku_list")
    }
    
    func reset(to scene: SubscribeScene? = nil) {
        if let s = scene { self.scene = s }
        
        aid = 999999
        open = true
        style = 2
        auto_sub = false
        Close_countdown = 0
        detainment_style = 1001
        detainment_open = false
        detainment_sku_list = [.weeklyDiscount]
        
        switch self.scene {
        case .firstLaunch:
            sku_list = [.weeklyTrial, .yearly]
        case .secondLaunch:
            sku_list = [.weeklyTrial, .yearly]
        case .clean:
            sku_list = [.weeklyTrial, .yearly]
        case .sky:
            sku_list = [.weeklyTrial, .yearly]
        case .upperRight:
            sku_list = [.weeklyTrial, .yearly]
        }
    }
    
    /// 测试页强制覆盖样式 / 挽留开关，便于本地预览各订阅 UI
    func configureForDebug(style: Int? = nil, detainOpen: Bool? = nil) {
        open = true
        if let style {
            self.style = style
        }
        if let detainOpen {
            detainment_open = detainOpen
            detainment_style = 1001
        }
        if sku_list.isEmpty {
            sku_list = [.weeklyTrial, .yearly]
        }
        if detainment_sku_list.isEmpty {
            detainment_sku_list = [.weeklyDiscount]
        }
    }
}


final class SubscribeModel {
    private(set) var aid: Int
    private(set) var filterID: Int
    private(set) var filter: Int
    // 进入APP首页的展示，根据订阅下发配置，目前默认为Overview， 当配置字段 homescan 为 1,时进入app展示AI scan为首页。当配置字段 homescan 为 0 0,或没有配置时，即显示默认首页即Overview。
    private(set) var cleantab: Int
    private(set) var facerepair: Bool // 是否打开 Expression Swap 功能
    private(set) var cfgs: [SubscribeCfg]
    
    init() {
        aid = Issued.isNormal ? 999999 : 300000
        filterID = 999999
        filter = 0
        cleantab = 0
        facerepair = true
        let scenes: [SubscribeScene] = SubscribeScene.allCases
        cfgs = scenes.map { SubscribeCfg(scene: $0) }
    }
    init(dicionary: [String: Any]) {
        let json = JSON(dicionary)
        aid = json["aid"].intValue
        filterID = json["filterID"].intValue
        filter = json["filter"].intValue
        cleantab = json["cleantab"].intValue
        facerepair = json["facerepair"].bool ?? true
        
        if let array = dicionary["cfgs"] as? [[String : Any]] {
            cfgs = array.compactMap { cfg in
                return SubscribeCfg(json: JSON(cfg))
            }
            cfgs.forEach {
                if $0.aid == 0 {
                    $0.aid = aid
                }
            }
        } else {
            cfgs = []
        }
    }
}
