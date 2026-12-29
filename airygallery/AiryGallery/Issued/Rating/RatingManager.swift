//
//  RatingManager.swift
//  Toonpics
//
//  Created by 李阳 on 2022/10/20.
//

import Foundation
import UIKit

import SwiftyTiger
import SwifterKnife
internal import StoreKit

enum RatingOutdate: Int {
    case minute = 0
    case hour = 1
    case day = 2
    case week = 3
    case month = 4
    case year = 5
    
    var desc: String {
        switch self {
        case .minute:
            return "1分钟"
        case .hour:
            return "1小时"
        case .day:
            return "1天"
        case .week:
            return "1周"
        case .month:
            return "1月"
        case .year:
            return "1年"
        }
    }
}

enum RatingManager {
    static var outDate: RatingOutdate? = nil
    static func updateOutDate() {
        if let _outDate = outDate {
            if _outDate == .year {
                outDate = nil
            }else  {
                outDate = RatingOutdate(rawValue: _outDate.rawValue + 1)
            }
        }else {
            outDate = .minute
        }
        NotificationCenter.default.post(name: RatingManager.RatingOutDateDidChangeNotification, object: self, userInfo: nil)
    }
    public static var RatingOutDateDidChangeNotification: Notification.Name {
        .init("RatingOutDateDidChangeNotification")
    }
    
    
    static func canOpen(_ scene: RatingScene) -> Bool {
        return ratingCfg(for: scene) != nil
    }
    
    static func ratingCfg(for scene: RatingScene) -> RatingCfg? {
        let cfg = ratingCfgWithDefault(for: scene)
        guard cfg.canPresent else {
            Console.trace("场景\(scene)无效", tag: .rating)
            return nil
        }
        return cfg
    }
    
    static func ratingCfgWithDefault(for scene: RatingScene) -> RatingCfg {
        let cfg = IssuedManager.ratingCfg { $0.scene == scene }
        if let cfg = cfg {
            return cfg
        }
        return RatingCfg(scene: scene)
    }
    
    @discardableResult
    static func show(from scene: RatingScene,
                     done: ((Int) -> Void)? = nil,
                     cancel: (() -> Void)? = nil) -> Bool {
        guard let cfg = ratingCfg(for: scene) else { return false }
        
        // 上次没有五星评分，则距离上次弹出的时间间隔最少为 rate_fail_interval
        guard canShowFromLastShow(cfg) else {
            Console.trace("距离上次评分弹出时间未满 rate_fail_interval",tag: .rating)
            return false
        }
        
        // 上次五星评分成功，需间隔一年后再弹出
        guard canShowFromLastRatingSuc() else {
            Console.trace("距离上次五星评分间隔未满1年",tag: .rating)
            return false
        }
        switch cfg.scene {
        case .cleanupSubClose:
            saveRatingShowTime()
            RatingAlert.show(cfg) { stars in
                guard let stars = stars else {
                    cancel?()
                    return
                }
                done?(stars)
                
                if stars >= RatingAlert.maxStars {
                    reviewSystemly()
                    saveRatingSucTime()
                }
            }
            return true
        }
    }

    /// 设置页「Rate for Us」。直接打开 App Store 的写评价页，不再弹应用内评分框。
    /// 系统评分弹窗由苹果决定是否出现，点按钮的人必须能进商店页。
    static func openAppStoreReview() {
        let urlString = "https://apps.apple.com/app/id\(App.appID)?action=write-review"
        guard let url = URL(string: urlString) else {
            print("[Rating] 评价链接无效: \(urlString)")
            return
        }
        UIApplication.shared.open(url, options: [:]) { opened in
            if !opened {
                print("[Rating] App Store 评价页没有打开: \(urlString)")
            }
        }
    }

    private static func reviewSystemly() {
        // 埋点：评分后反馈 Toast 展示
        Statistics.trackRatingToastShow()
        HUD.Tips.show("Click 5 stars again to unlock the function immediately".aglocal)
        SKStoreReviewController.requestReview()
    }
}

extension RatingManager {
    static var keychain: KeyChain {
        Tiger.keychain
    }
    
    /// 上次弹窗展示时间
    static var ratingShowTimeKey: String {
        "\(App.appID)_\(App.desktopName ?? "")_rating_show_time"
    }
    
    static var ratingShowTime: Int? {
        if let time = try? keychain.password(for: ratingShowTimeKey) {
            return Int(time)
        }
        return nil
    }
    
    @discardableResult
    static func saveRatingShowTime() -> Bool {
        let timeInterval = Date().timeIntervalSince1970
        let interval_int = Int(timeInterval)
        guard clearRatingShowTime() else { return false }
        return .create {
            try keychain.setPassword("\(interval_int)", for: ratingShowTimeKey)
        }
    }
    
    @discardableResult
    static func clearRatingShowTime() -> Bool {
        return .create {
            try keychain.deletePassword(for: ratingShowTimeKey)
        }
    }
    
    /// 上次五星评分成功的时间
    static var ratingSucTimeKey: String {
        "\(App.appID)_\(App.desktopName ?? "")_rating_suc_time"
    }
    
    static var ratingSucTime: Int? {
        if let time = try? keychain.password(for: ratingSucTimeKey) {
            return Int(time)
        }
        return nil
    }
    
    @discardableResult
    static func saveRatingSucTime() -> Bool {
        let timeInterval = Date().timeIntervalSince1970
        let interval_int = Int(timeInterval)
        guard clearRatingSucTime() else { return false }
        return .create {
            try keychain.setPassword("\(interval_int)", for: ratingSucTimeKey)
        }
    }
    
    @discardableResult
    static func clearRatingSucTime() -> Bool {
        return .create {
            try keychain.deletePassword(for: ratingSucTimeKey)
        }
    }
    
    private static func canShowFromLastShow(_ cfgs: RatingCfg) -> Bool {
        guard let interval = ratingShowTime else { return true }
        let currentTimeInterval = Date().timeIntervalSince1970
        return currentTimeInterval - TimeInterval(interval) >= TimeInterval(cfgs.rate_fail_interval) * 60
    }
    
    private static func canShowFromLastRatingSuc() -> Bool {
        guard let interval = ratingSucTime else { return true }
        let date = Date(timeIntervalSince1970: TimeInterval(interval))
        if let outDate = outDate {
            // 测试环境在 Debug 页面设置了 outDate
            switch outDate {
            case .minute:
                let components = Calendar.current.dateComponents([.minute], from: date, to: Date())
                return (components.minute ?? 0) >= 1
            case .hour:
                let components = Calendar.current.dateComponents([.hour], from: date, to: Date())
                return (components.hour ?? 0) >= 1
            case .day:
                let components = Calendar.current.dateComponents([.day], from: date, to: Date())
                return (components.day ?? 0) >= 1
            case .week:
                let components = Calendar.current.dateComponents([.weekOfYear], from: date, to: Date())
                return (components.weekOfYear ?? 0) >= 1
            case .month:
                let components = Calendar.current.dateComponents([.month], from: date, to: Date())
                return (components.month ?? 0) >= 1
            case .year:
                let components = Calendar.current.dateComponents([.year], from: date, to: Date())
                return (components.year ?? 0) >= 1
            }
            
        }else {
            // 正式环境，outDate 是空的
            guard let year = Calendar.current.dateComponents([.year], from: date, to: Date()).year else { return false }
            // 上次五星评分成功后，一年后才能评论
            return year >= 1
        }
    }
}

extension Console.Tag {
    static let rating: Console.Tag = .init(rawValue: "[Rating]")
}
