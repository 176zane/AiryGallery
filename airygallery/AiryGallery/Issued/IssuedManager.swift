//
//  IssuedManager.swift
//  Toonpics
//
//  Created by 李阳 on 2022/4/28.
//

import UIKit
import SwiftyIssued
import SwiftyTiger


final class IssuedManager {
    static var isNaturalChannel: Bool {
        Issued.isNormal
    }
    
    static let shared = IssuedManager()
    private init() {  }
    
    
    func update(_ data: IssuedData?) {
        // 订阅
        if let subDict = data?[.sub], !subDict.isEmpty {
            subModel = SubscribeModel(dicionary: subDict)
        }
        // 广告数据
//        if let adDict = data?[.ad],
//           !adDict.isEmpty {
//            adModel = AdvertiseModel(dicionary: adDict)
//        }
//         评分数据
        if let rateDict = data?[.rating],
           !rateDict.isEmpty {
            ratingModel = RatingModel(dicionary: rateDict)
        }
    }
     
    private(set) lazy var subModel: SubscribeModel = .init()
//    private(set) lazy var adModel: AdvertiseModel = .init()
    private(set) lazy var ratingModel: RatingModel = .init()
}

// MARK: - Subscribe Extension
extension IssuedManager {
    static func subscribeCfg(where predicate: (SubscribeCfg) -> Bool) -> SubscribeCfg? {
        shared.subModel.cfgs.first(where: predicate)
    }
    static func subscribeCfg(with scene: SubscribeScene) -> SubscribeCfg? {
        shared.subModel.cfgs.first { $0.scene == scene }
    }
}

// MARK: - Advertise Extension
//extension IssuedManager { 
//    
//    static func advertiseCfg(where predicate: (AdvertiseCfg) -> Bool) -> AdvertiseCfg? {
//        shared.adModel.cfgs.first(where: predicate)
//    }
//}

// MARK: - Rating Extension
extension IssuedManager {
    static func ratingCfg(where prediccate: (RatingCfg) -> Bool) -> RatingCfg? {
        shared.ratingModel.cfgs.first(where: prediccate)
    }
}
