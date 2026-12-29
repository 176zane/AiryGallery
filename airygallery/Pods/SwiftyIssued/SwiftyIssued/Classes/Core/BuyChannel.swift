//
//  BuyChannel.swift
//  SwiftyIssued
//
//  Created by 李阳 on 2024/4/12.
//

import Foundation
import AppsFlyerLib
import SwiftyTiger
import SwifterKnife
import SwiftyNetwork
 

public struct AFDevKey: RawRepresentable {
    public let rawValue: String
    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}
public extension AFDevKey {
    static var development: AFDevKey {
        .init(rawValue: "BeQeJmcE6RommFezTuB7QT")
    }
}

public enum BuyChannelSource {
    /// AF买量
    case AF(_ devKey: AFDevKey)
    /// IP库归因买量
    case IP(_ case: IPBuyChannelConfig)
    /// 自研买量
    case `Self`(_ case: SelfBuyChannelConfig)
    
    public enum Name: CustomStringConvertible {
        case AF, IP, `Self`
        public var description: String {
            switch self {
            case .AF: return "AF"
            case .IP: return "IP"
            case .Self: return "Self"
            }
        }
    }
    
    var recognizer: BuyChannelRecognizer {
        switch self {
        case let .AF(devKey):
            return AFBuyChannel(devKey: devKey)
        case let .IP(config):
            return IPBuyChannel(config: config)
        case let .Self(config):
            return SelfBuyChannel(config: config)
        }
    }
}
/// 买量用户类型
//enum BuyChannelUserType: Int {
//    /// GP自然
//    case GPOrgnic = -1
//    /// 自然带量
//    case withCountOrgnic = 0
//    /// GA买量
//    case GAUserBuy = 1
//    /// FB自投
//    case FBAuto = 2
//    /// FB非自投
//    case FBNotAuto = 3
//    /// Adwords自投
//    case AdwordsAuto = 4
//    case APKUserBuy = 5
//    /// Adwords非自投
//    case AdwordsNoAuto = 6
//    /// 非自然带量
//    case withCountNoOrgnic = 7
//    /// 非GP自然
//    case GPNoOrgnic = 8
//    /// 未知买量
//    case UnknownUserBuy = 9
//
//    var firebaseChannel: Int {
//        switch self {
//        case .GPOrgnic: return 101
//        case .withCountOrgnic: return 301
//        case .GAUserBuy: return 205
//        case .FBAuto: return 201
//        case .FBNotAuto: return 202
//        case .AdwordsAuto: return 203
//        case .APKUserBuy: return 206
//        case .AdwordsNoAuto: return 204
//        case .withCountNoOrgnic: return 302
//        case .GPNoOrgnic: return 102
//        case .UnknownUserBuy: return 299
//        }
//    }
//}
protocol BuyChannelUserModel: CustomStringConvertible {
    /// 是否是买量用户
    var isPaid: Bool { get }
    var campaign: String { get }
    var mediaSource: String { get }
    var userFrom: Int { get }
    var name: BuyChannelSource.Name { get }
    
    init()
}
extension BuyChannelUserModel {
    var isBlackList: Bool {
        guard let ip = self as? IPUserInfo else { return false }
        return ip.type == .blacklist
    }
    var firebaseChannel: Int {
        /*
         103 自然买量渠道
         299 未知买量渠道
         */
        switch userFrom {
        case -1: return 103
        case 0: return 103
        case 1: return 205
        case 2: return 201
        case 3: return 202
        case 4: return 203
        case 6: return 204
        case 7: return 302
        default: return 299
        }
    }
    var firebaseCampagin: String {
        guard !campaign.isEmpty else { return "" }
        var cam = campaign
        if cam.count > 26 {
            let startIndex = cam.index(cam.startIndex, offsetBy: cam.count - 26)
            cam = String(cam[startIndex...])
        }
        return cam.replacingOccurrences(of: "_", with: "A")
    }
}
extension BuyChannelUserModel {
    var description: String {
        var cmps = ["\(name) userFrom:\(userFrom)"]
        if !campaign.isEmpty {
            cmps.append("campaign:\(campaign)")
        }
        if !mediaSource.isEmpty {
            cmps.append("mediaSource:\(mediaSource)")
        }
        cmps.append("\(isPaid ? "买量" : "自然")用户")
        return cmps.joined(separator: ",")
    }
}
final class BuyChannelResult: CustomStringConvertible {
    let result: Result<BuyChannelUserModel, Swift.Error>
    var costTime: Double = 0
    var isFromCached: Bool = false
    var name: BuyChannelSource.Name = .AF
     
    init(result: Result<BuyChannelUserModel, Swift.Error>) {
        self.result = result
    }
    
    var userInfo: BuyChannelUserModel? {
        result.success
    }
    var isPaid: Bool {
        result.success?.isPaid ?? false
    }
    
    var description: String {
        switch result {
        case let .success(m):
            return m.description
        case let .failure(error):
            return "\(name)买量识别失败\(error)"
        }
    }
}

protocol BuyChannelRecognizer {
    var name: BuyChannelSource.Name { get }
    var defaultUserModel: BuyChannelUserModel { get }
    
    func start(_ completion: @escaping (Result<(BuyChannelUserModel, [String: Any]), Swift.Error>, Bool) -> Void)
    
}
extension BuyChannelRecognizer {
    func beginRecognize(_ completion: @escaping (BuyChannelResult) -> Void) {
        let now = CACurrentMediaTime()
        start { result, cached in
            let res = BuyChannelResult(result: result.map(\.0))
            let cost = CACurrentMediaTime() - now
            res.costTime = cost
            res.isFromCached = cached
            res.name = name
            completion(res)
            if !cached {
                let channel = res.userInfo?.userFrom ?? -99
                let ac: String
                let ob: String
                switch result {
                case let .success((_, data)):
                    ac = "1"
                    ob = Tiger.okJsonString("data")
                case let .failure(error):
                    ac = "0"
                    ob = "\(error.localizedDescription)"
                }
                Tiger.begin4("t000_buychannel_request_finish").object(cost.msec).entrance("\(channel)").table("\(res.name)").location(ac).assocObject(ob).upload()
            }
        }
    }
}
/*
 {"adgroup":null,"adgroup_id":null,"adset":null,"adset_id":null,"af_click_lookback":"7d","af_cpi":null,"af_pmod_lookback_window":"1d","af_siteid":null,"af_status":"Non-organic","af_sub1":null,"af_sub2":null,"af_sub3":null,"af_sub4":null,"af_sub5":null,"agency":null,"campaign":"attest","campaign_id":null,"cb_preload_equal_priority_enabled":false,"click_time":"2024-04-25 11:41:50.467","cost_cents_usd":"0","engmnt_source":null,"esp_name":null,"http_referrer":null,"install_time":"2024-04-25 11:50:28.383","is_branded_link":null,"is_first_launch":false,"is_incentivized":"false","is_retargeting":"false","is_universal_link":null,"iscache":true,"match_type":"probabilistic","media_source":"applovin_int","orig_cost":"0.0","redirect_response_data":null,"retargeting_conversion_type":"none"}
 */
// MARK: - AF
final class AFUserInfo: BuyChannelUserModel {
    private(set) var mediaSource: String = ""
    private(set) var campaign: String = ""
    
    /** 用户类型/买量来源
     2   FB自投
     3   FB非自投
     4   Adwords自投
     6   Adwords非自投
     1   GA买量
     0   自然带量
     7   非自然带量
     -1  GP自然
     */
    private(set) var userFrom: Int = -1
    // GA参数部分链接，45协议统计之用
    private(set) var ga: String = ""
    private(set) var agency: String = ""
    /// 买量渠道
    private(set) var channel = ""
    
    /// 是否是买量用户
    var isPaid: Bool {
        userFrom.inSet([1,2,3,4,6])
    }
     
    var name: BuyChannelSource.Name { .AF }
    init() {}
    init(data: [String: Any]) {
        let json = JSON(data)
        self.mediaSource = json["media_source"].stringValue
        self.campaign = json[multiKeys: "campaign", "campaign_id"].stringValue
        
        let source = mediaSource.lowercased()
        let camaign = campaign.lowercased()
        var agency = json["agency"].stringValue
        
        var channel = ""
        var ga = ""
        let userFrom: Int = {
            let adset = json[multiKeys: "adset", "adset_name", "af_adset"].stringValue
            if source.contains("facebook"),
               source.contains("ads") {
                let adgroup = json[multiKeys: "adgroup", "adgroup_name", "af_adgroup"].stringValue
                channel = "fb"
                ga = "utm_source=\(channel)&utm_medium=banner&utm_campaign=\(self.campaign)&ckey_channel=\(adset)&tkey_click_id=\(adgroup)"
                if camaign.contains("_"),
                   (camaign.hasPrefix("gomo") || campaign.hasPrefix("xm")) {
                    return 2 // FB自投
                } else {
                    return 3 // FB非自投
                }
            }
            
            if source == "googleadwords_int",
               agency.isEmpty {
                channel = "adwords"
                ga = "utm_source=\(channel)&utm_medium=banner&utm_campaign=\(self.campaign)&ckey_channel=\(adset)&tkey_click_id="
                return 4 // Adwords 自投
            }
            if (source == "googleadwords_int" || source.isEmpty),
               !agency.isEmpty {
                channel = "adwords"
                ga = "utm_source=\(channel)&utm_medium=banner&utm_campaign=\(self.campaign)&ckey_channel=\(adset)&tkey_click_id="
                return 6 // Adwords 非自投
            }
            if source != "facebook ads",
               source != "googleadwords_int",
               !source.isEmpty {
                let transaction_id = json["transaction_id"].stringValue
                channel = self.mediaSource
                ga = "utm_source=\(channel)&utm_medium=banner&utm_campaign=\(self.campaign)&ckey_channel=&tkey_click_id=\(transaction_id)"
                return 1 // GA买量
            }
            
            let fromChannel = json["from_channel"].boolValue
            let boundleid = json["from_boundleid"].stringValue
            if !boundleid.isEmpty {
                channel = boundleid
                ga = "utm_source=\(channel)"
                return fromChannel ? 0 /*自然带量 */ : 7 /*非自然带量*/
            }
            channel = "apple-store"
            ga = "utm_source=\(channel)&utm_medium=organic"
            return -1 // GP自然
        }()
        self.agency = agency
        self.userFrom = userFrom
        self.channel = channel
        self.ga = ga
    }
}
// https://dev.appsflyer.com/hc/docs/integrate-ios-sdk
final class AFBuyChannel: NSObject, BuyChannelRecognizer {
    deinit {
//        Utils.trace("AFBuyChannel deinit")
    }
    static func logEvent(_ name: String, withValues values: [String: Any]?) {
        Utils.logEvent("开始上传AF打点:\(name)\(Tiger.okJsonString(values))")
        AppsFlyerLib.shared().logEvent(name, withValues: values)
    }
    
    var devKey: AFDevKey
    init(devKey: AFDevKey) {
        self.devKey = devKey
        super.init()
    }
    
    var name: BuyChannelSource.Name { .AF }
    private var userDefaultKey: String {
        /// GOMOBuyChannelSDK_afOriginalData
        Issued.tagKey("buyChannelAFData")
    }
    var defaultUserModel: BuyChannelUserModel {
        AFUserInfo()
    }
    private var originAFData: [String: Any]? {
        get {
            KVStore[json: userDefaultKey]
        }
        set {
            KVStore[json: userDefaultKey] = newValue
        }
    }
    lazy var pairs: (AFUserInfo, [String: Any])? = {
        guard let info = originAFData,
              let fValues = Tiger.deepFilterNullValue(info, ["none"]) as? [String: Any] else { return nil }
        return (AFUserInfo(data: fValues.lowercasedKeys), fValues)
    }()
    
    
    /// 标记是否已经回调买量身份
    private var didHandledData: Bool = false
    /// 标记是否正在请求 GCD 接口
    private var GCDRequesting: Bool = false
    /// 买量身份在一定时间内未获取到识别结果，自动发起一次 GCD 查询
    private var activeQueryItem: DispatchWorkItem?
    /// 临时记录买量身份识别获取到的身份数据
    private var tempInfo: [String : Any] = [:]
    /// 买量身份识别结束回调
    private var completion: ((Result<(BuyChannelUserModel, [String: Any]), Swift.Error>, Bool) -> Void)?
     
    func start(_ completion: @escaping (Result<(BuyChannelUserModel, [String: Any]), Swift.Error>, Bool) -> Void) {
        let lib = AppsFlyerLib.shared()
        lib.isDebug = Tiger.logEnable
        
        if Tiger.isChinese {
            // https://dev.appsflyer.com/hc/docs/ios-sdk-reference-appsflyerlib#sethost
            lib.setHost("appsflyer-cn.com", withHostPrefix: "")
        }
        lib.appsFlyerDevKey = devKey.rawValue
        let appID = Tiger.appID
        let uuid = Tiger.uuid
        lib.appleAppID = appID
        lib.customerUserID = uuid
        lib.enableTCFDataCollection(true)
        lib.deepLinkDelegate = self
        lib.delegate = self
        lib.start()
        
        if let afActiveGCDTime = Issued.afActiveGCDTime {
            activeQueryItem = DispatchQueue.main.afterItem(afActiveGCDTime) { [weak self] in
                // 超过一定时间 af 还没回调，主动发起一次 GCD 查询
                guard let weakSelf = self else { return }
                guard weakSelf.judgeIfNeedRequestAgain() else { return }
                Utils.trace("AF 买量识别流程启动 7s 后无回调，主动发起查询")
                weakSelf.startGetConversionData()
            }
        }
        
        if let res = pairs {
            Utils.trace("AF 使用AF身份缓存数据\n\(Tiger.okJsonString(res.1))")
            completion(.success(res), true)
            return
        }
        guard self.completion == nil else {
            return
        }
        self.completion = completion
        Utils.trace("AF 开始请求AF身份识别 version:\(lib.getSDKVersion()) appID:\(appID), devKey:\(devKey.rawValue), userID:\(uuid)")
    }
    
    private func handleConversionData() {
        guard !didHandledData else { return }
        
        let lowkeyInfo = tempInfo.lowercasedKeys
        let okLowInfo = Tiger.deepFilterNullValue(lowkeyInfo, ["none"]) as! [String: Any]
        let user = AFUserInfo(data: okLowInfo)
        if let pair = pairs {
            let oldUser = pair.0
            if oldUser.isPaid, !user.isPaid {
                // 上次是买量，此次是自然，不能覆盖
                completion?(.success(pair), true)
                markHandled()
                return
            }
        }
        let jsonString = Tiger.okJsonString(lowkeyInfo, "")
        if !(tempInfo as NSDictionary).isEqual(to: (originAFData ?? [:])) {
            originAFData = tempInfo
            Tiger.begin2(jsonString)
                .afAgency(user.agency)
                .gaLink(user.ga)
                .referrer("")
                .upload()
        }
        if completion == nil {
            Utils.trace("AF 收到AF后台数据更新, 原始数据\n\(jsonString)")
        } else {
            Utils.trace("AF AF身份识别成功, 原始数据\n\(jsonString)")
        }
        Utils.trace("AF 过滤后数据\n\(Tiger.okJsonString(okLowInfo))")
        let pair = (user, okLowInfo)
        self.pairs = pair
        completion?(.success(pair), false)
        markHandled()
    }
}
extension AFBuyChannel: AppsFlyerLibDelegate {
    func onConversionDataSuccess(_ conversionInfo: [AnyHashable : Any]) {
        guard let info = conversionInfo as? [String: Any] else {
            /// 这里基本不可能
            completion?(.failure(Tiger.urlError("cast failed")), false)
            markHandled()
            return
        }
        
        activeQueryItem?.cancel()
        activeQueryItem = nil
        
        tempInfo = info
        if judgeIfNeedRequestAgain() {
            Utils.trace("AF 识别为自然用户，重新发起查询")
            startGetConversionData()
            return
        }
        
        handleConversionData()
    }
     
    func onConversionDataFail(_ error: Error) {
        activeQueryItem?.cancel()
        activeQueryItem = nil
        
        if completion == nil {
            Utils.trace("AF 收到AF后台数据更新错误:\(error)")
        } else {
            Utils.trace("AF AF身份识别错误:\(error)")
        }
        
        guard !didHandledData else { return }
        completion?(.failure(error), false)
        markHandled()
    }
}
extension AFBuyChannel: DeepLinkDelegate {
    func didResolveDeepLink(_ result: DeepLinkResult) {
        Console.trace("AF 收到deepLink回调 \(result.description)")
        if let clickEvent = result.deepLink?.clickEvent, !clickEvent.isEmpty {
            Console.trace("AF 收到deepLink回调 clickEvent\n\(Tiger.okJsonString(clickEvent))")
        }
    }
}

extension AFBuyChannel {
    /// 标记已经回调过  af 服务端返回的数据
    private func markHandled() {
        didHandledData = true
        completion = nil
    }
    
    /// 判断是否要再次查询买量身份
    ///  ①首启
    ///  ②用户为自然用户
    ///  ③未处理过 af 服务器返回的数据
    ///  满足以上三个条件才继续发起买量身份查询
    private func judgeIfNeedRequestAgain() -> Bool {
        guard Tiger.isFirstLaunch else { return false }
        if tempInfo.isEmpty { return true }
        let lowkeyInfo = tempInfo.lowercasedKeys
        let okLowInfo = Tiger.deepFilterNullValue(lowkeyInfo, ["none"]) as! [String: Any]
        let user = AFUserInfo(data: okLowInfo)
        if !user.isPaid && (!didHandledData) {
            return true
        }
        return false
    }
    
    /// 二次获取 AF 用户数据
    /// 首次识别为自然用户，需要隔一段时间再进行二次请求用户数据，尽量保证数据买量数据的准确
    public func startGetConversionData() {
        guard !GCDRequesting else { return }
        GCDRequesting = true
        
        Tiger.begin4("t000_gcd").entrance(Issued.afABTestDes).upload()
        let lib = AppsFlyerLib.shared()
        let url = URL(string: "https://gcdsdk.appsflyer.com/install_data/v4.0/id\(lib.appleAppID)")!
        var components = URLComponents(url: url, resolvingAgainstBaseURL: true)!
        let queryItems: [URLQueryItem] = [
          URLQueryItem(name: "devkey", value: lib.appsFlyerDevKey),
          URLQueryItem(name: "device_id", value: lib.getAppsFlyerUID()),
        ]
        components.queryItems = components.queryItems.map { $0 + queryItems } ?? queryItems

        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        request.allHTTPHeaderFields = ["accept": "application/json"]

        let task = URLSession.shared.dataTask(with: request) { [weak self] (data, response, error) in
            DispatchQueue.main.async {
                guard let weakSelf = self else { return }
                weakSelf.GCDRequesting = false
                guard error == nil,
                      let conversionInfo = Tiger.json(from: data) as? [AnyHashable : Any],
                      let info = conversionInfo as? [String: Any] else {
                    Tiger.begin4("a000_gcd").entrance(Issued.afABTestDes).object("0").upload()
                    weakSelf.handleConversionData()
                    return
                }
                Tiger.begin4("a000_gcd").entrance(Issued.afABTestDes).object("1").upload()
                let lowkeyInfo = info.lowercasedKeys
                let okLowInfo = Tiger.deepFilterNullValue(lowkeyInfo, ["none"]) as! [String: Any]
                let user = AFUserInfo(data: okLowInfo)
                if user.isPaid {
                    Tiger.begin4("a000_gcd_change").entrance(Issued.afABTestDes).upload()
                }
                weakSelf.tempInfo = info
                weakSelf.handleConversionData()
            }
        }
        task.resume()
    }
}


// MARK: - IP
// https://wiki.3g.net.cn/pages/viewpage.action?pageId=126124171
final class IPUserInfo: BuyChannelUserModel {
    enum UserType: Int, CustomStringConvertible {
        /// 黑名单（苹果审核IP）
        case blacklist = 1
        /// 白名单（买量用户IP）
        case whitelist = 2
        /// 未知
        case unknown = 3
        
        var description: String {
            switch self {
            case .blacklist: return "黑名单用户"
            case .whitelist: return "白名单用户-买量"
            case .unknown: return "未知-自然"
            }
        }
    }
    let type: UserType
    
    var isPaid: Bool {
        type == .whitelist
    }
    var campaign: String { "" }
    var mediaSource: String { "" }
    var userFrom: Int { return type == .whitelist ? 9 : -1 }
    var name: BuyChannelSource.Name { .IP }
    
    init() { type = .unknown }
    init(data: Int) {
        self.type = UserType(rawValue: data) ?? .unknown
    }
    
    var description: String {
        var cmps = ["IP \(type.description)"]
        cmps.append("\(isPaid ? "买量" : "自然")用户")
        return cmps.joined(separator: ",")
    }
}
final class IPBuyChannel: BuyChannelRecognizer {
    deinit {
//        Utils.trace("IPBuyChannel deinit")
    }
    private let config: IPBuyChannelConfig
    init(config: IPBuyChannelConfig) {
        self.config = config
    }
    var name: BuyChannelSource.Name { .IP }
    var defaultUserModel: BuyChannelUserModel {
        IPUserInfo()
    }
    private var userDefaultKey: String {
        /// buyChannelIPCheckData
        Issued.tagKey("buyChannelIPData")
    }
    private var originIPData: Int? {
        get {
            KVStore[userDefaultKey]
        }
        set {
            KVStore[userDefaultKey] = newValue
        }
    }
    lazy var pairs: (IPUserInfo, Int)? = {
        guard let data = originIPData else { return nil }
        return (IPUserInfo(data: data), data)
    }()
     
    func start(_ completion: @escaping (Result<(BuyChannelUserModel, [String: Any]), Swift.Error>, Bool) -> Void) {
        if let res = pairs {
            Utils.trace("IP 使用IP身份缓存数据\(res.1)")
            let data: [String: Any] = ["data": res.1]
            completion(.success((res.0, data)), true)
            return
        }
        Utils.trace("IP 开始请求IP身份识别")
        config.service.request { [weak self] response in
            guard let this = self else { return }
            switch response.result {
            case let .success(data):
                guard let val = data["data"] as? Int else {
                    let errorMsg = (data["message"] as? String) ?? "unknow error"
                    Utils.trace("IP IP身份识别错误 \(errorMsg)")
                    completion(.failure(Tiger.urlError(errorMsg)), false)
                    return
                }
                this.originIPData = val
                let user = IPUserInfo(data: val)
                this.pairs = (user, val)
                Utils.trace("IP IP身份识别成功 \(val) \(user.type.description)")
                completion(.success((user, data)), false)
            case let .failure(error):
                Utils.trace("IP IP身份识别错误 \(error)")
                completion(.failure(error), false)
            }
        }
    }
}

/*
 {"msg":"","status":1,"userInfo":{"userFrom":1,"channel":"bytedance_int","campaignId":"123456","campaign":"hair","aid":"xxxxx","aidName":"name"}}
 {"msg":"","status":1,"userInfo":{"userFrom":1,"channel":"kuaishou_int","campaignId":"123456","campaign":"hair","aid":"xxxxx","aidName":"name"}}
 */
// MARK: - Self
final class SelfUserInfo: BuyChannelUserModel {
    /// 买量来源。-1.自然 1.GA买量; 字节跳动，广点通，百度，均属于1
    private(set) var userFrom: Int = -1
    /// 买量渠道。如 bytedance_int
    private(set) var channel: String = "apple-store"
    private(set) var campaign: String = ""
    
    // 以下仅字节跳动的会下发
    /// 广告计划id
    private(set) var aid: String = ""
    /// 广告计划名称
    private(set) var aidName: String = ""
    /// 推广账号id
    private(set) var accountId: String = ""
    
    var mediaSource: String { channel }
    var name: BuyChannelSource.Name { .Self }
    var isPaid: Bool {
        userFrom == 1
    }
    
    private(set) var ga: String = "utm_source=apple-store&utm_medium=organic"
     
    init() {}
    init(data: [String: Any]) {
        let json = JSON(data)
        
        userFrom = json["userFrom"].int ?? -1
        let channel = json["channel"].stringValue
        self.channel = channel.isEmpty ? "apple-store" : channel
        campaign = json["campaign"].stringValue
        aid = json["aid"].stringValue
        aidName = json["aidName"].stringValue
        accountId = json["accountId"].stringValue
        
        if isPaid {
            ga = "utm_source=\(channel)&utm_medium=banner&utm_campaign=\(campaign)&ckey_channel=&tkey_click_id="
        } else {
            ga = "utm_source=apple-store&utm_medium=organic"
        }
    }
}



final class SelfEvent: DBRecord {
    let body: [String: Any]
    
    init(body: [String: Any]) {
        self.body = body
        super.init()
    }
    required convenience init?(row: [String : Binding]) {
        guard let body = row["body"]?.dictionary else {
            return nil
        }
        self.init(body: body)
    }
    override class var tableName: String { "events" }
    override class var extraColumns: [String] { ["body text"] }
    override var columnValues: KeyValuePairs<String, Binding?> {
        ["body": Tiger.okJsonString(body, "")]
    }
}
extension SelfEvent: JobHandleable {
    
    static func fetchBatchJobs() -> [SelfEvent] {
        guard let one = SelfEvent.db.oldest else { return [] }
        return [one]
    }
    static func shouldDoJobs(_ jobs: [SelfEvent], completion: @escaping (Bool) -> Void) {
        guard let service = uploadService else {
            completion(false)
            return
        }
        completion(Tiger.isNetworkReachable)
    }
    
    static func doJobs(_ jobs: [SelfEvent], for worker: SwiftyTiger.Worker<SelfEvent>, completion: @escaping (SwiftyTiger.JobHandlResult) -> Void) {
        let service = uploadService!
        service.bodyParam = jobs[0].body
        service.request { response in
            switch response.result {
            case let .success(data):
                completion(.remove(data))
            case let .failure(error):
                if worker.retryCount >= 2 {
                    completion(.forceRemove(error))
                } else {
                    completion(.retryAfter(30, error))
                }
            }
        }
    }
    
    static func onFinishJobs(_ jobs: [SelfEvent], for worker: SwiftyTiger.Worker<SelfEvent>, result: SwiftyTiger.JobHandlResult) {
        guard let f = Tiger.logWay?.Func else { return }
        let desc = Tiger.okJsonString(jobs[0].body)
        switch result {
        case .remove(let _):
            f("[Issued] Event 自研打点上传成功 body:\(desc)")
        case .forceRemove(let error):
            f("[Issued] Event 自研打点上传失败\(error) 失败\(worker.retryCount + 1)次将移除 body:\(desc)")
        case .retry: break
        case let .retryAfter(delay, error):
            f("[Issued] Event 自研打点上传失败\(error) 重试次数\(worker.retryCount + 1) \(delay)s后重试 body:\(desc)")
        }
    }
}

private let eventManager = Worker<SelfEvent>()
private var uploadService: VrfService? {
    Issued.shared.eventUpload
}
final class SelfBuyChannel: BuyChannelRecognizer {
    deinit {
//        Utils.trace("SelfBuyChannel deinit")
    }
    static var canUploadSelfEvent: Bool {
        uploadService != nil
    }
    static func logEvent(_ name: String, withValues values: [String: Any]) {
        guard let service = uploadService else {
            Utils.logEvent("Warning buyChannelSourceForIssued代理方法未配置自研买量，无法上传自研打点事件")
            return
        }
        guard !values.isEmpty else {
            Utils.logEvent("Warning 自研打点事件无效")
            return
        }
        var values = values
        if values.index(forKey: "type") == nil {
            values["type"] = name
        }
        if values.index(forKey: "eventTime") == nil {
            values["eventTime"] = Device.timestamp
        }
        Utils.logEvent("自研打点入库\(Tiger.okJsonString(values))")
        eventManager.append(SelfEvent(body: values))
    }
    
    let config: SelfBuyChannelConfig
    init(config: SelfBuyChannelConfig) {
        self.config = config
        eventManager.awake()
    }
    var name: BuyChannelSource.Name { .Self }
    var defaultUserModel: BuyChannelUserModel {
        SelfUserInfo()
    }
    
    private var userDefaultKey: String {
        /// buyChannelScrviceData
        Issued.tagKey("buyChannelSelfData")
    }
    private var originSelfData: [String: Any]? {
        get {
            KVStore[json: userDefaultKey]
        }
        set {
            KVStore[json: userDefaultKey] = newValue
        }
    }

    private lazy var pairs: (SelfUserInfo, [String: Any])? = {
        guard let data = originSelfData else { return nil }
        return (SelfUserInfo(data: data), data)
    }()
     
    var needRequestIPv6: Bool {
        guard config.enableIPv6 else { return false }
        guard let geoipAPIURL = config.geoipAPIURL, !geoipAPIURL.isEmpty else { return false }
        return true
    }
    
    func start(_ completion: @escaping (Result<(BuyChannelUserModel, [String: Any]), Swift.Error>, Bool) -> Void) {
        if let res = pairs {
            Utils.trace("Self 使用自研身份缓存数据\n\(Tiger.okJsonString(res.1))")
            completion(.success(res), true)
            return
        }
        Utils.trace("Self 开始请求自研身份识别")
        if needRequestIPv6 {
            requestGeoIPv6Address { [weak self] in
                self?._start(completion)
            }
        }else {
            _start(completion)
        }
    }
    
    func requestGeoIPv6Address(_ completion: @escaping () -> Void) {
        var request = URLRequest(url: URL(string: config.geoipAPIURL!)!)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        request.allHTTPHeaderFields = ["accept": "application/json"]

        let task = URLSession.shared.dataTask(with: request) { [weak self] (data, response, error) in
            guard let weakSelf = self else { return }
            DispatchQueue.main.async {
                guard error == nil,
                      let json = Tiger.json(from: data) as? [AnyHashable : Any],
                      let jsonInfo = json as? [String: Any],
                      let query = jsonInfo["query"] as? String,
                      !query.isEmpty else {
                    completion()
                    return
                }
                weakSelf.config.geoip6 = query
                completion()
            }
        }
        task.resume()
    }
    
    func _start(_ completion: @escaping (Result<(BuyChannelUserModel, [String: Any]), Swift.Error>, Bool) -> Void) {
        config.service.request { [weak self] response in
            guard let this = self else { return }
            switch response.result {
            case let .success(data):
                guard let res = data["userInfo"] as? [String: Any] else {
                    completion(.failure(Tiger.urlError("IPType.init failed")), false)
                    return
                }
                this.originSelfData = res
                let user = SelfUserInfo(data: res)
                let af = Tiger.okJsonString(res, "")
                Tiger.begin2(af)
                    .afAgency("")
                    .gaLink(user.ga)
                    .referrer("")
                    .upload()
                let pair = (user, res)
                this.pairs = pair
                completion(.success(pair), false)
            case let .failure(error):
                completion(.failure(error), false)
            }
        }
    }
}

