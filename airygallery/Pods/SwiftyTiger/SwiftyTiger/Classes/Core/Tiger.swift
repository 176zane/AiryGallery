//
//  Tiger.swift
//  SwiftyTiger
//
//  Created by liyang on 2024/4/7.
//

import Foundation


fileprivate extension String {
    var paddingTo4: String {
        let left = 4 - (count % 4)
        if left == 0 { return self }
        return self + String(repeating: "0", count: left)
    }
}
public enum Tiger {
    
    public static func setup(with config: Config) {
        _config = config
        doOnNetworkReachable {
            taskManager.awake()
        } 
    }
    
    public struct Config {
        public let appID: String
        public let desKey: String
        public let serverURL: String
        
        public init(appID: String, desKey: String, serverURL: String) {
            guard !appID.isEmpty else {
                fatalError("appID is empty")
            }
            guard !desKey.isEmpty else {
                fatalError("desKey is empty")
            }
            guard !serverURL.isEmpty else {
                fatalError("serverURL is empty")
            }
            self.appID = appID
            self.desKey = desKey.paddingTo4
            self.serverURL = serverURL
        }
        public static var development: Config {
            .init(appID: "6752376887",
                  desKey: "TK59Z18Y",
                  serverURL: "http://s.ilifeguide.com/e/funnyseer-ios/62267ab9257b4b0c81ebb4930974c5b9/")
        }
    }
    private static var _config: Config!
    static var config: Config {
        guard let v = _config else {
            fatalError("please call setup() to init this module")
        }
        return v
    }
}

extension Tiger {
    public static var appID: String { config.appID }
    /// 订阅aid
    public static var subAid: String =  KVStore[subAidKey] ?? "999999" {
        didSet {
            KVStore[subAidKey] = subAid
        }
    }
    /// 广告aid
    public static var adAid: String = "999999"
}


extension Tiger {
    public static var cacheDirectory: String {
        NSHomeDirectory() + "/Documents/ATLibs/"
    }
    
    /// 1.基础数据（相当于gomo统计SDK-19协议）
    public static func begin1(_ uo: Int = 0) -> Chain<TigerModel1> {
        Chain(TigerModel1()).openCount(uo)
    }
    
    /// 2.推广数据（相当于gomo统计SDK-45协议）
    public static func begin2(_ af: String) -> Chain<TigerModel2> {
        Chain(TigerModel2()).afData(af)
    }
    
    /// 3.广告行为数据（相当于gomo统计SDK-105协议）
    public static func begin3(_ se: String?) -> Chain<TigerModel3> {
        Chain(TigerModel3()).event(se)
    }
    
    /// 4.用户行为协议（相当于gomo统计SDK-101协议）
    public static func begin4(_ op: String?) -> Chain<TigerModel4> {
        Chain(TigerModel4()).opcode(op)
    }
    
    /// 5.用户支付订阅协议（相当于gomo统计SDK-59协议）
    public static func begin5(_ op: String?) -> Chain<TigerModel5> {
        Chain(TigerModel5()).opcode(op)
    }
    
    /// 6.用户AB服务协议（相当于gomo统计SDK-104协议）
    public static func begin6(_ op: String?) -> Chain<TigerModel6> {
        Chain(TigerModel6()).opcode(op)
    }
    
    /// 10. gopush推送协议（相当于gomo统计SDK-29协议）
    public static func begin10(_ to: String) -> Chain<TigerModel10> {
        Chain(TigerModel10()).token(to)
    }
}

import Alamofire
extension Tiger {
    
    public static var networkReachableDidChangeNotification: Notification.Name {
        .init("SwiftyTiger.networkReachableDidChangeNotification")
    }
    
    private static var hasRequestNetwork: Bool {
        get { KVStore["Tiger_hasRequestNetwork"] ?? false }
        set { KVStore["Tiger_hasRequestNetwork"] = newValue }
    }
    private static var netStatus: NetworkReachabilityManager.NetworkReachabilityStatus = .unknown
    public static var isNetworkReachable: Bool {
        if case .reachable = netStatus { return true }
        return false
    }
    
    private static var works: [() -> Void] = []
    public private(set) static var isListening = false
    

    /// 监听网络是否可用
    /// - Returns: 是否执行过监听，已监听过直接返回false
    @discardableResult
    public static func startListenIfNeeded() -> Bool {
        if isListening { return false }
        isListening = true
        if !hasRequestNetwork {
            let str = Tiger.isChinese ? "https://www.baidu.com" : "https://www.google.com"
            hasRequestNetwork = true
            if let url = URL(string: str) {
                // 只是为了触发网络弹窗权限
                URLSession.shared.dataTask(with: url) { _, _ , _ in
                }.resume()
            }
        }
        
        NetworkReachabilityManager.default?.startListening { status in
            if status == .unknown { return }
            self.netStatus = status
            let canReach = status != .notReachable
            if canReach {
                let closures = works
                works.removeAll()
                closures.forEach { $0() }
            }
            NotificationCenter.default.post(name: networkReachableDidChangeNotification, object: ["isReachable": canReach])
        }
        return true
    }
    public static func doOnNetworkReachable(_ work: @escaping () -> Void) {
        if isNetworkReachable {
            work()
            return
        }
        works.append(work)
    }
}


extension Tiger {
    static var serviceURL: String { config.serverURL }
}
import OSLog
extension Tiger {
    
    public static var chineseDateTime: String {
        chineseDateTime(of: Date())
    }
    public static func chineseDateTime(of date: Date) -> String {
        dateFmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return dateFmt.string(from: date)
    }
    
    private static let dateFmt: DateFormatter = {
        let fmt = DateFormatter()
        fmt.timeZone = .init(identifier: "Asia/Shanghai")
        return fmt
    }()
    
    private static var logTime: String {
        dateFmt.dateFormat = "HH:mm:ss.SSS"
        return dateFmt.string(from: Date())
    }
    
    public enum LogWay {
        /// 12:01:11.607 [Tiger] this is a print log
        /// 在Xocde控制台能完全展示，Console不展示
        case print
        /// 2024-04-23 12:01:11.614397+0800 SwiftyTiger-Example[45735:1853775] [Tiger] this is a nslog log
        /// 过长时Xcode控制台和Console应用展示不完整
        case nslog
        /// 2024-04-23 12:01:11.615147+0800 SwiftyTiger-Example[45735:1853775] [Tiger] this is a oslog log
        /// 过长时(比nslog长)Xcode控制台和Console应用展示不完整，有macos版本限制
        case oslog
        
        public var Func: (String) -> Void {
            switch self {
            case .print: return { Swift.print("\(Tiger.logTime) \($0)") }
            case .nslog: return { NSLog("%@", $0) }
            case .oslog: return { os_log("%{public}s", $0) }
            }
        }
    }
    public static var logWay: LogWay? = .print
    public static var logEnable: Bool {
        logWay != nil
    }
    public static func log(_ content: @autoclosure () -> String) {
        logWay?.Func("\(content())")
    }
    
    static func trace(_ content: @autoclosure () -> String) {
        logWay?.Func("[Tiger] \(content())")
    }
}

import AppTrackingTransparency
public enum ATT {
    private static var didUploadShow = false
    
    public enum AuthorizationStatus: UInt {
        case restricted = 1
        case denied = 2
        case authorized = 3
    }
    public static var authorizationStatus: AuthorizationStatus? {
        if #available(iOS 14, *) {
            let status = ATTrackingManager.trackingAuthorizationStatus
            guard status != .notDetermined else { return nil }
            return .init(rawValue: status.rawValue)
        } else { return .authorized }
    }
    
    public static func requestAuthorization(_ completion: @escaping (_ status: ATT.AuthorizationStatus, _ isFirst: Bool) -> Void) {
        if #available(iOS 14, *) {
            let status = ATTrackingManager.trackingAuthorizationStatus
            if status != .notDetermined {
                completion(.init(rawValue: status.rawValue) ?? .authorized, false)
                return
            }
            if !didUploadShow {
                didUploadShow = true
                Tiger.begin4("f000_will_show_att").upload()
            }
            ATTrackingManager.requestTrackingAuthorization { status in
                // https://juejin.cn/post/7383884275228360713
                let _status = ATTrackingManager.trackingAuthorizationStatus
                if _status == .notDetermined {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        requestAuthorization(completion)
                    }
                    return
                }
                DispatchQueue.main.async {
                    completion(.init(rawValue: _status.rawValue) ?? .authorized, true)
                }
            }
        } else {
            completion(.authorized, false)
        }
    }
}
