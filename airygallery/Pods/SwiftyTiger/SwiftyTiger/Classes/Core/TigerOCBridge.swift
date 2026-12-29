//
//  OCTiger.swift
//
//  Created by ybw on 2024/9/4.
//

import Foundation

//oc接口类
@objcMembers public class TigerOCBridge: NSObject {
    
    public static func setup(with config: TigerOCBridgeConfig) {
        let c = Tiger.Config(appID: config.appID, desKey: config.desKey, serverURL: config.serverURL)
        Tiger.setup(with: c)
    }
    
    public static func startListenIfNeeded() -> Bool {
        return Tiger.startListenIfNeeded()
    }
    
    public static var logWay = TigerOCBridgeLogWay.print{
        didSet {
            switch logWay {
                case .print:
                    Tiger.logWay = .print
                case .nslog:
                    Tiger.logWay = .nslog
                case .oslog:
                    Tiger.logWay = .oslog
            }
        }
    }
    
    public static func log(_ content: String) {
        Tiger.log(content)
    }
    
    public static func trace(_ content: String) {
        Tiger.trace(content)
    }
    
    public static func requestAuthorization(completion: @escaping (_ status: TigerOCBridgeAuthorizationStatus,_ isFirst: Bool) -> Void) {
        ATT.requestAuthorization { status, isFirst in
            completion(.init(rawValue: status.rawValue) ?? .authorized,isFirst)
                
        }
    }
    
    public static func begin1(uo: Int = 0,re: String?, se: String?, te: String?) {
        Tiger.begin1(uo).sex(TigerModel1.Sex(rawValue: se ?? "")).useInterval(te).upload()
       
    }
    
    public static func begin2(af: String?, aa: String?, ga: String?, re: String?) {
        Tiger.begin2(af ?? "").afAgency(aa ?? "").gaLink(ga ?? "").referrer(re ?? "").upload()
    }
    
    public static func begin3(se: String?, ap: String?, ad: String?, ac: String?,sr: String?, sa: Int, pt: String?) {
        Tiger.begin3(se).unitID(ap).secondaryUnitID(ad).locationID(ac).result(sr ?? "1").source(sa).realizedID(pt).upload()
    }
    
    public static func begin4(op: String?, oj: String?, ac: String?, et: String?, sr: String?, tb: String?, mk: String?, ob: String?) {
        Tiger.begin4(op).object(oj).location(ac).entrance(et).opResult(sr ?? "1").table(tb).remark(mk).assocObject(ob).upload()
    }
    
    public static func begin5(op: String?, oj: String?, ac: String?, et: String?, sr: String?, tb: String?, mk: String?, ob: String?, od: String?, mk1: String?, mk2: String?) {
        Tiger.begin5(op).object(oj).location(ac).entrance(et).opResult(sr ?? "1").table(tb).remark(mk).assocObject(ob).orderType(od ?? "2").remark1(mk1).remark2(mk2).upload()
    }
    
    public static func begin6(op: String?, oj: String?, ac: String?, et: String?, sr: String?, tb: String?, mk: String?, ob: String?) {
        Tiger.begin6(op).object(oj).location(ac).entrance(et).opResult(sr ?? "1").table(tb).remark(mk).assocObject(ob).upload()
    }
    public static func begin10(to: String?) {
        Tiger.begin10(to ?? "").upload()
    }
    
    public static var isNetworkReachable: Bool {
        return Tiger.isNetworkReachable
    }
    
    public static var isFirstLaunch: Bool {
        get { Tiger.isFirstLaunch }
        set {
            Tiger.isFirstLaunch = newValue
        }
    }
//    Tiger.uuid // 用户唯一标识，同ui参数
//    Tiger.clearUUID // 清空用户唯一标识
//    Tiger.idfa // 苹果广告ID，同ai参数
//    Tiger.clearUUID // 清空苹果广告ID
//
//    Tiger.subAid /// 订阅aid
//    Tiger.adAid/// 广告aid
//
//    Tiger.isChinese // 是否是国区
//    Tiger.languageCode
//    Tiger.appVersion
//    Tiger.appBuild
    
    
//    Tiger.json(from: "")
//    Tiger.json(from: Data()) //转json
//
//    Tiger.jsonData(of: dict/array)// 转json Data
//    Tiger.jsonString(of dict/array) // 转json字符串
//
//    Tiger.keyValues(of: model) // 利用 Mirror 获取模型所有的键值对
//
//    Tiger.clear() // 清除uuid，idfa，首次启动标识
//    Tiger.clearAll() // 清除keychain所有存储，首次启动标识
    
//    /// 增
//    Tiger.keychain.setPassword(uuid, for: account)
//    /// 删
//    Tiger.keychain.deletePassword(for: account)
//    /// 改
//    Tiger.keychain.setPassword(uuid, for: account)
//    /// 查
//    Tiger.keychain.password(for: account)
    
//    @discardableResult
//    public static func removeAll() -> Bool
//    @discardableResult
//    public static func remove(key: String) -> Bool
//    @discardableResult
//    public static func remove(keys: [String]) -> Bool
//    /// 存储/获取遵守Codable的数据
//    public static subscript<T: Codable>(key: String) -> T? { get set }
//    // 存储json数据 [Any]/[String: Any]
//    public static subscript<T>(json key: String) -> T? { get set }
}

@objc public enum TigerOCBridgeAuthorizationStatus: UInt {
    case restricted = 1
    case denied = 2
    case authorized = 3
}
@objc public enum TigerOCBridgeLogWay: Int {
    case print
    case nslog
    case oslog
}

@objcMembers public class TigerOCBridgeConfig: NSObject {
    public let appID: String
    public let desKey: String
    public let serverURL: String
    
    public init(appID: String, desKey: String, serverURL: String) {
        self.appID = appID
        self.desKey = desKey
        self.serverURL = serverURL
        super.init()
    }
    public static var development: TigerOCBridgeConfig {
        .init(appID: "6752376887",
              desKey: "TK59Z18Y",
              serverURL: "http://s.ilifeguide.com/e/funnyseer-ios/62267ab9257b4b0c81ebb4930974c5b9/")
    }
}

