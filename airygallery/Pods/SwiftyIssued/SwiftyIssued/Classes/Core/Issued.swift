//
//  Issued.swift
//  SwiftyIssued
//
//  Created by 李阳 on 2024/4/16.
//

import UIKit
import Foundation
import Alamofire
import SwifterKnife
import SwiftyTiger
import AppTrackingTransparency
import BDASignalSDK

/// Firebase 用户属性（Analytics UserProperty）。
public enum FirebaseUserProperty: String {
    /// 买量渠道
    case maliq
    /// 0正式 1测试
    case isTest
    /// build号
    case vc
    /// 客户端国家
    case country
    case campaign = "Campaign"
    case iosVersion
}

/// Firebase 接入协议。
///
/// SwiftyIssued/Core 不直接依赖 Firebase SDK，由宿主项目在 `Issued.setup` 时注入具体实现。
public protocol FirebaseSDKServiceProtocol: AnyObject {
    func configure(isDev: Bool)
    func request(completion: ((Bool) -> Void)?)
    func request(_ config: RemoteConfig,
                 isPaid: Bool,
                 completion: @escaping ([String: Any]) -> Void)
    func resetCfgKey(_ config: RemoteConfig, _ dict: [String: Any])
    func setValue(_ value: String?, forUserProperty property: FirebaseUserProperty)
    func logEvent(_ name: String, withValues values: [String: Any]?)
}

public protocol IssuedDelegate: AnyObject {
    /// 配置Tiger统计，必须实现
    func tigerConfigFor(_ issued: Issued) -> Tiger.Config
    
    /// 欧盟地区 UMP 弹窗，回调整个 UMP 弹窗流程中是否有报错以及是否需要 SwiftyIssued SDK 内部处理 ATT 弹窗的逻辑
    func requestUMPAlert(_ complete: ((Bool, Bool)->())?)
    /// ATT授权结束回调
    /// - Parameters:
    ///   - status: ATT权限状态
    ///   - isFirst: 是否是第一次请求ATT
    func didRequestTrackingAuthorizationStatus(_ status: ATT.AuthorizationStatus, isFirst: Bool)
    
    /// 网络可用发生变化时回调
    /// - Parameter isReachable: 网络是否可用
    func networkReachabilityStatusDidChange(_ isReachable: Bool)
    
    /// 首次网络可用时回调，并控制何时启动买量下发
    /// - Parameter launchIssue: 做完一些事情后调用此参数启动买量下发
    func onNetworkFirstReachable(_ launchIssue: @escaping () -> Void)
    
    /// 启动买量识别的同时是否启动firebase下发, 默认不启动
    func shouldFetchFirbaseConfigWhenLaunchIssue() -> Bool
    
    /// 启动买量识别的同时是否启动自研下发，默认不启动
    func shouldFetchSelfConfigWhenLaunchIssue() -> Bool
    
    /// 需要支持的买量类型
    /// 优先级按照顺序依次递减，必须实现
    func buyChannelSourceForIssued(_ issued: Issued) -> [BuyChannelSource]
    
    /// 优先级更高的买量方案
    func higherPriorityOfBuyChannelSource() -> BuyChannelSource.Name?
    
    /// 控制是否允许拿下发数据
    /// - Parameter isPaid: 是否是买量用户
    func shouldFetchRemoteConfig(_ isPaid: Bool) -> Bool
    
    /// 配置下发key，下发方式(使用firebase下发/自研服务器下发)等，必须实现
    func remoteConnfigForIssued(_ issued: Issued, campaign: String, config: RemoteConfig)
    
    /// 除非需要设定19协议的其他业务字段，否则不需要实现该方法
    ///
    /// - warning: 请不要调用model.upload()方法
    func willUpload19Statistis(_ model: Chain<TigerModel1>)
    
    /// 下发结束时调用
    /// - Parameters:
    ///   - data: 下发数据
    ///   - isTimeout: 是否是超时进入
    ///   - isFirst: 是否是首次回调此方法，方便判断是否进入主流程
    ///   必须实现
    func issuedProcessDidFinish(_ data: IssuedData, isTimeout: Bool, isFirst: Bool)
    
    ///  买量识别超时限制
    func recognizeRequestTimeOut() -> RecognizeRequestTimeOut?
    
    /// 支持部分项目传本地方案（本地生成的随机方案）字符串用于 19 协议统计
    func localSchemeDesc() -> String?
}
public extension IssuedDelegate {
    func requestUMPAlert(_ complete: ((Bool, Bool)->())?) { complete?(true, false) }
    func didRequestTrackingAuthorizationStatus(_ status: ATT.AuthorizationStatus, isFirst: Bool) {}
    func networkReachabilityStatusDidChange(_ isReachable: Bool) {}
    
    /// 第一次网络可用的回调
    func onNetworkFirstReachable(_ launchIssue: @escaping () -> Void) {
        launchIssue()
    }
    func shouldFetchFirbaseConfigWhenLaunchIssue() -> Bool { false }
    func shouldFetchSelfConfigWhenLaunchIssue() -> Bool { false }
    func shouldFetchRemoteConfig(_ isPaid: Bool) -> Bool { true }
    
    func willUpload19Statistis(_ model: Chain<TigerModel1>) {}
    func higherPriorityOfBuyChannelSource() -> BuyChannelSource.Name? { nil }
    func recognizeRequestTimeOut() -> RecognizeRequestTimeOut? { nil }
    func localSchemeDesc() -> String? { nil }
}

public final class Issued {
    private init() {}
    
    private weak var delegate: IssuedDelegate?
    static let shared = Issued()
    
    /// 启动 SwiftyIssued
    /// - Parameters:
    ///   - firebaseService: Firebase 实现（必传，由宿主项目提供）。
    public static func setup(_ delegate: IssuedDelegate,
                             isDev: Bool,
                             timeoutInterval interval: TimeInterval? = nil,
                             launchOptions: [UIApplication.LaunchOptionsKey: Any]?,
                             firebaseService: FirebaseSDKServiceProtocol) {
        shared.setup(delegate, isDev: isDev, timeoutInterval: interval, firebaseService: firebaseService)
        shared.startBDASDK(launchOptions)
    }
    
    public static func BDAAnylyseDeeplinkClickid(with url: URL) {
        shared.BDAAnylyseDeeplinkClickid(with: url)
    }
    
    public static func start() {
        shared.start()
    }
    
    private var remoteConfig: RemoteConfig = RemoteConfig()
    
    private var launchTimeInterval: Double = 0
    private var hadLaunchIssued = false
    private var hasDoAfterReachNetwork = false
    private var hadRequestATT = false
    
    public var isNetworkReachable: Bool {
        Tiger.isNetworkReachable
    }
    private var appBecomeActiveInterval: Double = 0
    private var userInfo: BuyChannelUserModel?
    private(set) var eventUpload: VrfService?
    private var timeoutInterval: TimeInterval?
    /// 买量身份识别超时限制
    private var recognizeRequestTimeout: RecognizeRequestTimeOut? = nil
    private var recognizeTimeoutInterval: Double? {
        if Tiger.isFirstLaunch {
            return recognizeRequestTimeout?.timeInterval
        }
        return nil
        
    }
    /// AF 在一定时间间隔内没有返回数据，主动发起一次 GCD 查询
    private var afActiveGCDTime: CGFloat = 7.0
    /// AF 识别对象
    private var afRecognizer: AFBuyChannel? = nil
    //
    private var workItem: DispatchWorkItem?
    private var isFirstCallFinish = true
    
    // 是否已激活 BDASignalSDK
    private var didActiveBDA: Bool = false
    // Firebase 实现（由 setup 强制注入，宿主项目提供）
    private var firebaseService: FirebaseSDKServiceProtocol?
}


extension Issued {
    
    @objc private func appDidBecomeActive() {
        appBecomeActiveInterval = CACurrentMediaTime()
        
        launchIssuedProcessIfNeed()
    }
    @objc private func appDidEnterBackground() {
        upload19Statistics(0, appBecomeActiveInterval.at.cost.sec)
    }
    /*
     每次启动 打开次数uo 1，使用时长te 0，计时
     退到后台 打开次数uo 0，使用时长te 距上次启动时长 秒
     */
    private func upload19Statistics(_ uo: Int = 1, _ te: String = "0") {
        // 上传19协议
        let m = Tiger.begin1()
        delegate?.willUpload19Statistis(m)
        var abtestID = Tiger.subAid
        if let localSchemeDesc = delegate?.localSchemeDesc() {
            abtestID = "\(localSchemeDesc)#\(Tiger.subAid)"
        }
        m.openCount(uo).useInterval(te).abtestID(abtestID).upload()
    }
}
extension Issued {
    
    private func start() {
        guard let del = delegate else {
            Utils.trace("Warning please call setup first")
            return
        }
        if hadLaunchIssued {
            hadLaunchIssued = false
            userInfo = nil
            launchIssuedProcessIfNeed()
        }
    }
    private func setup(_ delegate: IssuedDelegate,
                       isDev: Bool,
                       timeoutInterval interval: TimeInterval? = nil,
                       firebaseService: FirebaseSDKServiceProtocol) {
        self.timeoutInterval = interval
        guard self.delegate == nil else {
            Utils.trace("Warning 已经启动过SwiftyIssued")
            return
        }
        self.delegate = delegate
        
        Tiger.setup(with: delegate.tigerConfigFor(self))
        self.firebaseService = firebaseService
        firebaseService.configure(isDev: isDev)
        
        if Tiger.isChinese {
            remoteConfig.way = .Self
        } else {
            remoteConfig.way = .firebase
        }
        
        NotificationCenter.default.addObserver(self, selector: #selector(appDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appDidEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        
        listenNetworkStatus()
        
        recognizeRequestTimeout = self.delegate?.recognizeRequestTimeOut()
    }
    
    // ByteDance 巨量广告转化启动上报
    private func startBDASDK(_ launchOptions: [UIApplication.LaunchOptionsKey: Any]?) {
        guard !didActiveBDA else { return }
        didActiveBDA = true
        // 开启延时上报
        BDASignalManager.enableDelayUpload()
        //
        BDASignalManager.register(withOptionalData: [kBDADSignalSDKUserUniqueId : Tiger.uuid])
        BDASignalManager.didFinishLaunching(options: launchOptions, connect: nil)
    }
    
    private func BDAAnylyseDeeplinkClickid(with url: URL) {
        guard didActiveBDA else { return }
        BDASignalManager.anylyseDeeplinkClickid(withOpenUrl: url.absoluteString)
    }
    
    private func requestATT(_ noRequest: Bool, _ complete: @escaping (() -> Void)) {
        if (noRequest) {
            var status: ATT.AuthorizationStatus = ATT.AuthorizationStatus.authorized
            if #available(iOS 14, *) {
                status = .init(rawValue: ATTrackingManager.trackingAuthorizationStatus.rawValue) ?? .authorized
            }
            let now = CACurrentMediaTime()
            let cost = now.at.cost
            let desc = "\(status)"
            Tiger.begin4("f000_new_att_request_finish").object(desc).entrance(cost.msec).upload()
            self.delegate?.didRequestTrackingAuthorizationStatus(status, isFirst: true)
            hadRequestATT = true
            complete()
            return
        }
        
        Utils.trace("ATT 开始请求ATT权限")
        let now = CACurrentMediaTime()
        ATT.requestAuthorization { status, isFirst in
            let cost = now.at.cost
            let desc = "\(status)"
            Utils.trace("ATT 请求ATT权限结束，授权状态:\(desc), 耗时:\(cost), 是否是首次:\(isFirst ? "是" : "否")")
            if isFirst {
                Tiger.begin4("f000_att_request_finish").object(desc).entrance(cost.msec).upload()
                switch status {
                case .restricted, .denied:
                    Tiger.begin4("c000_att_click").table("2").upload()
                case .authorized:
                    Tiger.begin4("c000_att_click").table("1").upload()
                }
            }
            self.delegate?.didRequestTrackingAuthorizationStatus(status, isFirst: isFirst)
            self.hadRequestATT = true
            complete()
        }
    }
    private func listenNetworkStatus() {
        // 仅是为了触发网络监听及网络权限弹窗
        let hasListen = Tiger.startListenIfNeeded()
        guard hasListen == true else {
            fatalError("这里应该作为网络监听的起始点，否则容易造成时序问题")
        }
        
        NotificationCenter.default.addObserver(self, selector: #selector(networkReachabilityStatusDidChange), name: Tiger.networkReachableDidChangeNotification, object: nil)
    }
    @objc private func networkReachabilityStatusDidChange() {
        let isReachable = self.isNetworkReachable
        delegate?.networkReachabilityStatusDidChange(isReachable)
        guard isReachable else { return }
        if hasDoAfterReachNetwork {
            launchIssuedProcessIfNeed()
            return
        }
        hasDoAfterReachNetwork = true
        
        let issuedProcess = {
            self.delegate?.onNetworkFirstReachable {
                if self.didActiveBDA {
                    // 延迟上报 BDA 数据
                    BDASignalManager.startSendingEvents()
                    // 因为巨量上报结束没有回调，在这里加一个延迟 500ms 再进行买量识别的逻辑
                    DispatchQueue.main.after(0.5) {
                        self.launchIssuedProcessIfNeed()
                    }
                }else {
                    self.launchIssuedProcessIfNeed()
                }
            }
        }
        
        delegate?.requestUMPAlert { finished, noRequest in
            self.requestATT(noRequest) {
                issuedProcess()
            }
        }
    }
    private func launchIssuedProcessIfNeed() {
        guard UIApplication.shared.applicationState == .active else { return }
        guard !hadLaunchIssued, hasDoAfterReachNetwork, isNetworkReachable, hadRequestATT else { return }
        hadLaunchIssued = true
        
        upload19Statistics()
        
        if let interval = self.timeoutInterval {
            Utils.trace("设置超时时间 \(interval)")
            workItem = DispatchQueue.main.afterItem(interval) { [weak self] in
                Utils.trace("下发超时")
                Tiger.begin4("t000_issued_timeout").object(interval.sec).upload()
                Utils.trace("Config Finish 超时，下发数据为空")
                self?.finishIssuedProcess(data: [:], timeout: true)
            }
        }
        if delegate?.shouldFetchFirbaseConfigWhenLaunchIssue() ?? false {
            if remoteConfig.way == .firebase {
                Utils.trace("启动买量识别的同时启动firebase下发")
                firebaseService?.request(completion: nil)
            }
        }
        if delegate?.shouldFetchSelfConfigWhenLaunchIssue() ?? false {
            if remoteConfig.way == .Self  {
                delegate?.remoteConnfigForIssued(self, campaign: "", config: remoteConfig)
                if let param = remoteConfig.selfParam {
                    Utils.trace("启动买量识别的同时启动自研下发")
                    SelfConfig.request(param, remoteConfig.self_config_all_names())
                }
            }
        }
        
        launchTimeInterval = CACurrentMediaTime()
        
        guard let sources = delegate?.buyChannelSourceForIssued(self), !sources.isEmpty else { return }
        let recognizers = sources.map { $0.recognizer }
        if recognizers.isEmpty {
            recognizerFinish(AFUserInfo())
        } else {
            eventUpload = recognizers.firstMap { ($0 as? SelfBuyChannel)?.config }?.eventUploadService
            let now = CACurrentMediaTime()
            Utils.trace("BuyChannel Entrace 开始买量识别 \(recognizers.map(\.name))")
            let highWay = delegate?.higherPriorityOfBuyChannelSource()
            if let way = highWay {
                Utils.trace("BuyChannel 设置\(way)方案优先")
            } else {
                Utils.trace("BuyChannel 未设置优先买量方案")
            }
            let isFL = Tiger.isFirstLaunch
            beginRecognizerBuyChannel(recognizers, higherWay: highWay) {
                let cost = now.at.cost
                Utils.trace("BuyChannel Entrace 结束买量识别 耗时:\(cost) 最终使用\($0)")
                Tiger.begin4("t000_buychannel_boss").object(cost.msec).entrance($0.isPaid.at.oj).table("\($0.name)").location("\($0.userFrom)").assocObject($0.campaign).remark($0.mediaSource).upload()
                
                Tiger.begin4("t000_time_stamp").object(cost.msec).entrance("buychannel").table(isFL.at.oj).upload()
                self.recognizerFinish($0)
            }
        }
    }
    private func beginRecognizerBuyChannel(
        _ recognizers: [BuyChannelRecognizer],
        higherWay: BuyChannelSource.Name?,
        completion: @escaping (BuyChannelUserModel) -> Void) {
            let N = recognizers.count
            var hasCallBack = false
            //        let defaultModel = recognizers[0].defaultUserModel
            var results: [BuyChannelResult?] = .init(repeating: nil, count: N)
            for (i, r) in recognizers.enumerated() {
                if let af = r as? AFBuyChannel { afRecognizer = af }
                r.beginRecognize { res in
                    results[i] = res
                    
                    if !hasCallBack,
                       let user = res.userInfo,
                       user.isBlackList {
                        hasCallBack = true
                        Utils.trace("BuyChannel \(user.name)返回黑名单(苹果审核IP), 结束买量识别")
                        completion(user)
                    }
                    
                    if !hasCallBack,
                       // 确实是提前了
                       i < N - 1,
                       // 此次返回的结果是买量
                       let user = res.userInfo, user.isPaid {
                        let finishRes = results[0..<i].compactMap { $0 }
                        
                        // 前i个都有返回结果
                        if finishRes.count == i,
                           // 且前i个返回的都是自然身份
                           finishRes.allSatisfy({ !$0.isPaid }) {
                            hasCallBack = true
                            Utils.trace("BuyChannel \(user.name)返回买量，提前结束买量识别")
                            completion(user)
                        }
                    }
                    if !hasCallBack, let way = higherWay, res.name == way, let user = res.userInfo {
                        hasCallBack = true
                        Utils.trace("BuyChannel 优先方案\(way)识别返回，结束买量识别")
                        completion(user)
                    }
                    let allFinishRes = results.compactMap { $0 }
                    if allFinishRes.count == N {
                        Utils.trace("BuyChannel 买量识别全部结束 \(allFinishRes.map(\.description).joined(separator: "; "))")
                        
                        if !hasCallBack {
                            hasCallBack = true
                            let users = allFinishRes.flatMap(\.userInfo)
                            let user = users.first { $0.isPaid } ?? users.first ?? recognizers[0].defaultUserModel
                            completion(user)
                        }
                    }
                }
            }
            
            // 买量身份识别超时处理
            if let recognizeTimeoutInterval = recognizeTimeoutInterval {
                DispatchQueue.main.after(recognizeTimeoutInterval) {
                    if !hasCallBack {
                        let allFinishRes = results.compactMap { $0 }
                        Utils.trace("BuyChannel 买量识别超时 \(allFinishRes.map(\.description).joined(separator: "; "))")
                        hasCallBack = true
                        let users = allFinishRes.flatMap(\.userInfo)
                        let user = users.first { $0.isPaid } ?? users.first ?? recognizers[0].defaultUserModel
                        completion(user)
                    }
                }
            }
        }
    private func recognizerFinish(_ user: BuyChannelUserModel) {
        guard userInfo == nil else { return }
        userInfo = user
        if user.isBlackList {
            Utils.trace("审核用户拿下发数据, 下发数据为空")
            finishIssuedProcess(data: [:], timeout: false)
            return
        }
        guard let del = delegate else {
            return
        }
        let isPaid = user.isPaid
        guard del.shouldFetchRemoteConfig(isPaid) else {
            Utils.trace("外界指明不允许获取下发数据, 下发数据为空")
            finishIssuedProcess(data: [:], timeout: false)
            return
        }
        
        del.remoteConnfigForIssued(self, campaign: user.campaign, config: remoteConfig)
        if remoteConfig.way == .firebase,
           let dict = RemoteConfig.issuedCfgKey,
           !dict.isEmpty {
            firebaseService?.resetCfgKey(remoteConfig, dict)
        }
        
        do {
            let pair = remoteConfig.loadInfoFromCache(isPaid)
            if pair.1 {
                self.finishIssuedProcess(data: pair.0, tag: "使用缓存", timeout: false)
            }
        }
        
        let start = launchTimeInterval
        let isFL = Tiger.isFirstLaunch
        Tiger.begin4("t000_app_launch_time").object(start.at.cost.sec).entrance("cfg_request").table(isFL.at.oj).assocObject(Issued.afABTestDes).upload()
        let now = CACurrentMediaTime()
        Utils.trace("Config Entrace 开始获取下发配置")
        fetchRemoteConfig(remoteConfig, user: user) {
            let cost = now.at.cost
            Utils.trace("Config Entrace 下发配置获取结束 耗时:\(cost)")
            
            Tiger.begin4("t000_app_launch_time").object(start.at.cost.sec).entrance("cfg_get").table(isFL.at.oj).assocObject(Issued.afABTestDes).upload()
            Tiger.begin4("t000_time_stamp").object(cost.msec).entrance("fetch_cfg").table(isFL.at.oj).upload()
            
            let data = self.remoteConfig.loadFromCache(isPaid)
            self.finishIssuedProcess(data: data, tag: "Config Finish请求到", timeout: false)
            let subJSON = JSON(data[.sub])
            
            let et = subJSON["key"].stringValue
            Tiger.begin4("t000_issued_cfg_got").object(cost.msec).entrance(et).table(Tiger.isFirstLaunch.at.oj).location(Tiger.subAid).upload()
        }
    }
    private func fetchRemoteConfig(_ config: RemoteConfig,
                                   user: BuyChannelUserModel,
                                   complete: @escaping () -> Void) {
        let isPaid = user.isPaid
        switch config.way {
        case .firebase:
            Utils.trace("Config Firebase 开始请求Firebase下发")
            let fChannel = "\(user.firebaseChannel)"
            firebaseService?.setValue(fChannel, forUserProperty: .maliq)
            Utils.trace("Fireabse设置买量渠道信息\(fChannel)")
            let fCampaign = user.firebaseCampagin
            if !fCampaign.isEmpty {
                Utils.trace("Fireabse设置campaign信息\(fCampaign)")
                firebaseService?.setValue(fCampaign, forUserProperty: .campaign)
            }
            firebaseService?.request(config, isPaid: isPaid) { data in
                guard !data.isEmpty else {
                    complete()
                    return
                }
                config.parse(data, isPaid: isPaid)
                complete()
            }
        case .Self:
            Utils.trace("Config 自研 开始请求自研服务器下发")
            guard let param = config.selfParam else {
                Utils.trace("Warning Config 自研 未配置自研服务器！")
                complete()
                return
            }
            let names = config.self_config_names(isPaid)
            guard !names.isEmpty else {
                Utils.trace("Warning Config 自研 未配置自研下发key！")
                complete()
                return
            }
            Utils.trace("Config 自研 自研服务器下发key \(names)")
            
//            let et = isPaid ? config.sub.paid : config.sub.normal
//            Tiger.begin6("ab_request").et(et).upload()
            SelfConfig.request(param, names) { data in
                self.remoteConfig.parse(data, isPaid: isPaid)
                complete()
            }
        }
    }
    
    @discardableResult
    private func finishIssuedProcess(data: IssuedData, tag: String = "", timeout: Bool) -> Bool {
        if let aid = JSON(data[.sub])[multiKeys: "aid", "abtest_id", "abtestID"].string {
            if Tiger.subAid != aid {
                Tiger.subAid = aid
                /// 重新上传一次19协议更正abtestid
                self.upload19Statistics()
            }
        }
        if let aid = JSON(data[.ad])[multiKeys: "aid", "abtest_id", "abtestID"].string {
            Tiger.adAid = aid
        }
//        if isFirstCallFinish, Tiger.isFirstLaunch {
//            Tiger.begin4("t000_cfg_action").object(Tiger.subAid).upload()
//        }
        workItem?.cancel()
        workItem = nil
        guard let del = delegate else { return false }
        del.issuedProcessDidFinish(data, isTimeout: timeout, isFirst: isFirstCallFinish)
        if isFirstCallFinish { isFirstCallFinish = false }
        guard Tiger.logEnable else { return true }
        if !tag.isEmpty, !data.isEmpty {
            Utils.trace("\(tag)下发数据")
            for c in RemoteConfig.Category.allCases {
                guard var val = data[c], !val.isEmpty else { continue }
                if Tiger.logWay == .print {
                    Utils.trace("\(c.name): \(Tiger.okJsonString(val))")
                } else {
                    let cfgs = val.removeValue(forKey: "cfgs")
                    Utils.trace("\(c.name): \(Tiger.okJsonString(val))")
                    Utils.trace("\(c.name) cfgs: \(Tiger.okJsonString(cfgs))")
                }
            }
        }
        return true
    }
    
    private func startGCD() {
        afRecognizer?.startGetConversionData()
    }
}

extension Issued {
    static var prefixTag: String { "SwiftyIssued_" }
    
    static func tagKey(_ key: String) -> String {
        prefixTag + key
    }
    
    public static func clear() {
//        KVStore.remove(key: tagKey("buyChannelAFData"))
//        KVStore.remove(key: tagKey("buyChannelIPData"))
//        KVStore.remove(key: tagKey("buyChannelSelfData"))
        
        KVStore.remove(keyGlob: "\(prefixTag)*")
        RemoteConfig.Record.db.delete()
        Tiger.clear()
    }
    
    /// 支持项目主动触发一次 GCD 查询
    public static func startGCD() {
        guard Tiger.isFirstLaunch else { return }
        shared.startGCD()
    }
    
    /// 是否是买量用户
    public static var isPaid: Bool {
        shared.userInfo?.isPaid ?? false
    }
    /// 是否是自然用户
    public static var isNormal: Bool {
        !isPaid
    }
    public static var campaign: String? {
        shared.userInfo?.campaign
    }
    public static var mediaSource: String? {
        shared.userInfo?.mediaSource
    }
    public static var channel: Int? {
        shared.userInfo?.userFrom
    }
    public static var firebaseChannel: Int? {
        shared.userInfo?.firebaseChannel
    }
    public static var launchTimeInterval: Double {
        shared.launchTimeInterval
    }
    public static func logAFEvent(_ name: String, withValues values: [String: Any]?) {
        AFBuyChannel.logEvent(name, withValues: values)
    }
    public static func logFBEvent(_ name: String, withValues values: [String: Any]?) {
        shared.firebaseService?.logEvent(name, withValues: values)
    }
    
    public static var canUploadSelfEvent: Bool {
        SelfBuyChannel.canUploadSelfEvent
    }
    public static func logSelfEvent(_ name: String, withValues values: [String: Any]) {
        SelfBuyChannel.logEvent(name, withValues: values)
    }
    
    public static var afABTestId: String {
        var abtestID = Tiger.subAid
        if let recognizeRequestTimeout = shared.recognizeRequestTimeout {
            abtestID = "\(recognizeRequestTimeout.desc)#\(Tiger.subAid)"
        }
        return abtestID
    }
    public static var afABTestDes:String? {
        shared.recognizeRequestTimeout?.desc
    }
    public static var afActiveGCDTime: CGFloat? {
        if Tiger.isFirstLaunch {
            return shared.afActiveGCDTime
        }
        return nil
    }
}

// 买量身份识别超时时间
public enum RecognizeRequestTimeOut : String, CaseIterable {
    case timeOut15s = "A"
    case timeOut10s = "B"
    case timeOut13s = "C"
    
    var timeInterval: Double {
        switch self {
        case .timeOut15s:
            return 15.0
        case .timeOut10s:
            return 10.0
        case .timeOut13s:
            return 13.0
        }
    }
    
    var desc: String {
        switch self {
        case .timeOut15s:
            return "A"
        case .timeOut10s:
            return "B"
        case .timeOut13s:
            return "C"
        }
    }
}
