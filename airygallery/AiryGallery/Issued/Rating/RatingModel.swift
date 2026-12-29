//
//  RatingModel.swift
//  Toonpics
//
//  Created by 李阳 on 2022/10/20.
//

import Foundation
import SwifterKnife
 
enum RatingScene: Int, CaseIterable {
    case cleanupSubClose = 8
}

final class RatingCfg {
    /// 场景值(固定)
    private(set) var scene: RatingScene = .cleanupSubClose
    /// 样式(固定)
    private(set) var style: Int = 91
    /// 评分引导开关
    private(set) var open = false
    /// 未满足五星好评后，下次弹出的间隔时间(分钟)
    private(set) var rate_fail_interval: Int = 0
    /// 评分引导弹窗标题文案
    private(set) var title: String = "Light up 5 stars to unlock\nfunction for free"
    /// 评分引导弹窗子标题文案
    private(set) var subTitle: String = "Unlock function for free"
    /// 评分引导弹窗按钮文案
    private(set) var button: String = "Rate now"
    
    init(scene: RatingScene) {
        self.scene = scene
        reset()
    }
    init?(json: JSON) {
//        guard let sceneV = json["scene"].int,
//              let scene = RatingScene(rawValue: sceneV) else { return nil }
        self.scene = .cleanupSubClose
        self.style = 91
        
        open ??= json["open"].bool
        rate_fail_interval ??= json["rate_fail_interval"].int
        title ??= json["title"].string
        subTitle ??= json["sub_title"].string
        button ??= json["button"].string
    }
    func reset(to scene: RatingScene? = nil) {
        if let s = scene { self.scene = s }
        let scene = self.scene
        switch scene {
        case .cleanupSubClose:
            break
        }
    }
}

extension RatingCfg {
    var canPresent: Bool {
        guard self.open else {
            let string = "场景\(scene), 评分没启用"
            Console.log(string, tag: .rating)
            return false
        }
        return true
    }
}

final class RatingModel {
    private(set) var aid: Int
    private(set) var filterID: Int
    private(set) var cfgs: [RatingCfg]
    
    init() {
        aid = 999999
        filterID = 999999
        let scenes = RatingScene.allCases
        cfgs = scenes.map { RatingCfg(scene: $0) }
    }
    init(dicionary: [String: Any]) {
        let json = JSON(dicionary)
        aid = json["aid"].intValue
        filterID = json["filterId"].intValue
        if let array = dicionary["cfgs"] as? [[String : Any]] {
            cfgs = array.compactMap { cfg in
                let newCfg = cfg.mapKeysAndValues {
                    ($0.key.lowercased(), $0.value)
                }
                return RatingCfg(json: JSON(newCfg))
            }
        } else {
            cfgs = []
        }
    }
}
