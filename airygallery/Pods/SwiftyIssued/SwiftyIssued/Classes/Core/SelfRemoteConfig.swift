//
//  SelfRemoteConfig.swift
//  SwiftyIssued
//
//  Created by 李阳 on 2024/4/23.
//

import Foundation
import SwiftyNetwork
import SwiftyTiger


public typealias IssuedData = [RemoteConfig.Category: [String: Any]]

public final class RemoteConfig {
    public enum Category: String, Comparable, CaseIterable {
        public static func < (lhs: RemoteConfig.Category, rhs: RemoteConfig.Category) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
        
        case sub, ad, rating, channel, project
        
        var name: String {
            switch self {
            case .sub: return "订阅"
            case .ad: return "广告"
            case .rating: return "评分"
            case .channel: return "渠道开关"
            case .project: return "项目配置"
            }
        }
    }
    public typealias Key = (paid: String, normal: String)
    /// 订阅key
    public var sub: Key = ("", "")
    /// 广告key
    public var ad: Key = ("", "")
    /// 评分key
    public var rating: Key = ("", "")
    /// 渠道开关key
    public var channel: String = ""
    /// 项目配置key
    public var project: String = ""
    /// campaign 对应的订阅key
    public var subCampaign: String = ""
    /// campaign 对应的广告key
    public var adCampaign: String = ""
    /// 所有 campaign 对应的订阅key数组
    public var subCampaigns: [String] = []
    /// 所有 campaign 对应的订阅key数组
    public var adCampaigns: [String] = []
    
    public init() {}
    
    public struct SelfParam {
        public var domain: String = "https://conf.changxinteam.com"
        public var apiKey: String = "ZudJKjbjGTcXvzkuFRSLWLFiZ"
        public var signatureKey: String = "xSLHGJyxMymddkQDPszhboObjZflAbDg"
        public var country: String?
        
        fileprivate init() {}
        
        /// 逗图项目是另外的测试配置
        public static var toonpicDev: Self {
            .init(domain: "https://conf.changxinteam.com",
                  apiKey: "grfshQKTTylhIkxpadOtOgGAy",
                  signatureKey: "ecbHKywbdopfHubxoVOctjQAEzOTLAwI")
        }
        public static var development: SelfParam {
            .init()
        }
        public init(domain: String, apiKey: String, signatureKey: String) {
            self.domain = domain
            self.apiKey = apiKey
            self.signatureKey = signatureKey
        }
    }
    
    public func subCampaign(_ subKey: String) -> Self {
        self.subCampaign = subKey
        return self
    }
    
    public func adCampaign(_ adKey: String) -> Self {
        self.adCampaign = adKey
        return self
    }
    
    public func subCampaigns(_ subKeys: [String]) -> Self {
        self.subCampaigns = subKeys
        return self
    }
    
    public func adCampaigns(_ adKeys: [String]) -> Self {
        self.adCampaigns = adKeys
        return self
    }
    
    public func sub(_ paidKey: String, _ normalKey: String) -> Self {
        self.sub = (paidKey, normalKey)
        return self
    }
    public func ad(_ paidKey: String, _ normalKey: String) -> Self {
        self.ad = (paidKey, normalKey)
        return self
    }
    public func rating(_ paidKey: String, _ normalKey: String) -> Self {
        self.rating = (paidKey, normalKey)
        return self
    }
    public func channel(_ channelKey: String) -> Self {
        self.channel = channelKey
        return self
    }
    public func project(_ projectKey: String) -> Self {
        self.project = projectKey
        return self
    }
    
    public enum Way: Int {
        /// firebase下发
        case firebase
        /// 自研服务器下发
        case  `Self`
    }
    public var way: Way = .firebase
    
    public func useFirebase() {
        self.way = .firebase
    }
    
    var selfParam: SelfParam?
    public func useSelf(_ param: SelfParam, _ countryCode: String? = nil) {
        self.selfParam = param
        self.selfParam?.country = countryCode
        self.way = .Self
    }
    public func autoWay(_ param: @autoclosure () -> SelfParam) {
        if Tiger.isChinese {
            useSelf(param())
        } else {
            useFirebase()
        }
    }
    
    func self_config_names(_ isPaid: Bool) -> String {
        let pairs = [sub, ad, rating]
        var cmps: [String]
        if isPaid {
            cmps = pairs.map(\.paid) + [channel, project] + pairs.map(\.normal)
            if !adCampaign.isEmpty {
                cmps.insert(adCampaign, at: 0)
            }
            if !subCampaign.isEmpty {
                cmps.insert(subCampaign, at: 0)
            }
        } else {
            cmps = pairs.map(\.normal) + [channel, project]
        }
        return cmps.filter { !$0.isEmpty }.joined(separator: ",")
    }
    
    func self_config_all_names() -> String {
        let pairs = [sub, ad, rating]
        let cmps = pairs.map(\.paid) + [channel, project] + pairs.map(\.normal) + subCampaigns + adCampaigns
        return cmps.filter { !$0.isEmpty }.joined(separator: ",")
    }
}

extension RemoteConfig {
    private static var userDefaultKey: String {
        Issued.tagKey("IssuedConfigKeys")
    }
    
    public static var issuedCfgKey: [String: Any]? {
        get {
            KVStore[json: userDefaultKey]
        }
        set {
            KVStore[json: userDefaultKey] = newValue
        }
    }
    
    private var randomKey: String {
        Issued.tagKey("RandomKey")
    }
    private var randomValue: Int? {
        get {
            KVStore[randomKey]
        }
        set {
            KVStore[randomKey] = newValue
        }
    }
}


import SwifterKnife
extension RemoteConfig {
    
    final class Record: DBRecord {
        let data: [String: Any]
        let category: Category
        /// key是否是买量key
        let isPaid: Bool
        var key: String = ""
        var source: Way = .firebase
        
        init(data: [String : Any], category: Category, isPaid: Bool, key: String? = nil) {
            self.data = data
            self.category = category
            self.isPaid = isPaid
            self.key = key ?? ""
            super.init()
        }
        required convenience init?(row: [String : Binding]) {
            guard let category: Category = row["category"]?.raw(),
                  let isPaid = row["isPaid"]?.bool else {
                return nil
            }
            let data = row["data"]?.dictionary ?? [:]
            let source = row["source"]?.int.flatMap(Way.init) ?? .firebase
            self.init(data: data, category: category, isPaid: isPaid, key: row["key"]?.string)
            self.source = source
        }
        override class var tableName: String { "config" }
        override class var extraColumns: [String] {
            ["data text", "category text", "isPaid integer", "key text", "source integer"]
        }
        override var columnValues: KeyValuePairs<String, Binding?> {
            ["data": Tiger.okJsonString(data, ""),
             "category": category.rawValue,
             "isPaid": isPaid,
             "key": key,
             "source": source.rawValue]
        }
    }
    
    public func validKeys(_ isPaid: Bool) -> [([(key: String, isPaid: Bool)], Category)] {
        var res: [([(key: String, isPaid: Bool)], Category)] = []
        let paths: [(KeyPath<RemoteConfig, Key>, Category)] = [(\.sub, .sub),
                                                               (\.ad, .ad),
                                                               (\.rating, .rating)]
        var cmps: [(key: String, isPaid: Bool)] = []
        for p in paths {
            if isPaid, p.1 == .sub, !subCampaign.isEmpty {
                cmps.append((subCampaign, true))
            }
            if isPaid, p.1 == .ad, !adCampaign.isEmpty {
                cmps.append((adCampaign, true))
            }
            let key = self[keyPath: p.0]
            if isPaid, !key.paid.isEmpty {
                cmps.append((key.paid, true))
            }
            if !key.normal.isEmpty {
                cmps.append((key.normal, false))
            }
            if !cmps.isEmpty {
                res.append((cmps, p.1))
            }
            cmps = []
        }
        if !channel.isEmpty {
            res.append(([(channel, false)], .channel))
        }
        if !project.isEmpty {
            res.append(([(project, false)], .project))
        }
        return res
    }
    func loadInfoFromCache(_ isPaid: Bool) -> (IssuedData, Bool) {
        var cond = "where source = \(way.rawValue)"
        let keys = validKeys(isPaid)
        let cmps = keys.map { "'\($0.1.rawValue)'" }.joined(separator: ", ")
        if !cmps.isEmpty {
            cond += " and category in(\(cmps))"
        }
        
        let categories = keys.map {
            switch $0.1 {
            case .sub:
                return ($0.1, isPaid ? subCampaign : "", isPaid ? sub.paid : sub.normal)
            case .ad:
                return ($0.1, isPaid ? adCampaign : "", isPaid ? ad.paid : ad.normal)
            case .rating:
                return ($0.1, "", isPaid ? rating.paid : rating.normal)
            case .channel:
                return ($0.1, "", channel)
            case .project:
                return ($0.1, "", project)
            }
        }
        
        let records = Record.db.select(cond)
        var issuedData: IssuedData = [:]
        for (c, campaignKey, key) in categories {
            var data: [String : Any] = [:]
            //买量 campaign 下发的数据
            if !campaignKey.isEmpty,
               let record = records.first(where: { $0.category == c  && $0.key == campaignKey && $0.isPaid == isPaid }) {
                data = record.data
            }
            //买量 campaign 下发的数据为空，拿通用的买量数据
            if data.isEmpty {
                if let record = records.first(where: { $0.category == c  && $0.key == key && $0.isPaid == isPaid }) {
                    data = record.data
                }
            }
            //
            if !data.isEmpty {
                issuedData[c] = data
            }
        }
        return (issuedData, !issuedData.isEmpty)
    }
    func loadFromCache(_ isPaid: Bool) -> IssuedData {
        return loadInfoFromCache(isPaid).0
    }
    
    @discardableResult
    func parse(_ data: [String: Any], isPaid: Bool) -> IssuedData {
        let cmps = validKeys(isPaid)
        let json = JSON(data)
        for c in cmps {
            for (key, isPaid) in c.0 {
                if let obj = json[key].dictionaryObject, !obj.isEmpty {
                    let pair = (key, isPaid, obj)
                    
                    let key = pair.0
                    let keyIsPaid = pair.1
                    let configDict = pair.2
                    
                    let config = JSON(configDict)
                    
                    let percentKey = "percent"
                    let cfgData: [String: Any]? = {
                        guard let lists = config["datalist"].array, !lists.isEmpty else {
                            return config["data"].dictionaryObject
                        }
                        if lists.count == 1 {
                            return lists.first?.dictionaryObject
                        }
                        var random = 50
                        if let randomValue = randomValue {
                            random = randomValue
                        }else {
                            random = (1...100).randomElement() ?? 50
                            randomValue = random
                        }
                        for list in lists {
                            if let percent = list[percentKey].int, random <= percent {
                                return list.dictionaryObject
                            }
                        }
                        return lists.first?.dictionaryObject
                    }()
                    guard var cfgData = cfgData?.filter(keys: percentKey) else { continue }
                    
                    for (k, v) in configDict {
                        if k == "datalist" || k == "data" { continue }
                        cfgData[k] = v
                    }
                    cfgData["key"] = key
                    
                    let kind = c.1
                    if let record = Record.db.select("where category = '\(kind.rawValue)' and key = '\(key)' and source = \(way.rawValue)").first {
                        if record.isPaid, !keyIsPaid {
                            /// 缓存的是买量，拿到的是自然，不更新缓存
                            continue
                        } else {
                            let tmp = Record(data: cfgData, category: kind, isPaid: keyIsPaid, key: key)
                            tmp.source = self.way
                            record.db.update(tmp.columnValues)
                        }
                    } else {
                        let record = Record(data: cfgData, category: kind, isPaid: keyIsPaid, key: key)
                        record.source = self.way
                        record.db.insert()
                    }
                }
            }
        }
        return loadFromCache(isPaid)
    }
}


/*
 
 国内下发配置 https://wiki.3g.net.cn/pages/viewpage.action?pageId=16254127
 
 特点:
 GET请求
 有请求参数: api_key, device
 
 请求体/响应体无需加解密
 */
enum ConfService: ServiceType {
    case v4(_ config: RemoteConfig.SelfParam, _ keys: String)
    
    var logOptions: LogOptions { .simple }
    var tag: String? { "[Issued]" }
    var method: HTTPMethod { .get }
    
    var domain: String {
        switch self {
        case let .v4(config, _):
            return config.domain
        }
    }
    
    var path: String {
        "/api/v4/configurations"
    }
    var query: [String : Any]? {
        
        switch self {
        case let .v4(config, keys):
            let device = {
                var param = configurationDevices
                if let country = config.country, !country.isEmpty {
                    param["country"] = country
                }
                if let channel = Issued.channel {
                    param["channel"] = channel
                }
                guard let data = try? JSONSerialization.data(withJSONObject: param) else { return "" }
                return data.safeBase64EncodedString
            }()
            
            return ["config_names": keys,
                    "app_key": config.apiKey,
                    "device": device,
                    "timestamp": Device.timestamp]
        }
    }
    func fillHeader(_ header: inout Header, toBeSigned string: () -> String) {
        switch self {
        case let .v4(config, _):
            header[.xAuthToken] = HMAC.sign(message: string, with: config.signatureKey)
        }
    }
    func preprocessResponseObject(_ object: [String : Any], _ handled: inout Bool) -> Result<[String : Any], ServiceInternalError> {
        let info = RemoteConfig.decrypt(object)
        handled = info.1
        return .success(info.0)
    }
}

extension RemoteConfig {
    public static func decrypt(_ object: [String : Any]) -> ([String : Any], Bool) {
        var handled = false
        var result: [String: Any] = [:]
        for (key, val) in object {
            if let jsonString = val as? String,
               let data = jsonString.data(using: .utf8),
               var config = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] {
                guard let extra = config["extra"] as? String, extra.lowercased() == "at" else {
                    result[key] = val
                    continue
                }
                if let cryptoText = config["data"] as? String {
                    config["data"] = decrypt(string: cryptoText)
                } else if let cryptoTexts = config["datalist"] as? [String] {
                    config["datalist"] = cryptoTexts.compactMap(decrypt(string:))
                } else { continue }
                handled = true
                result[key] = config
            } else {
                result[key] = val
            }
        }
        return (result, handled)
    }
    
    public static func decrypt(string: String) -> Any? {
        guard let data = string.safeBase64DecodedData(padded: false)?.decrypt(keyData: des.utf8Data) else { return nil }
        return try? data.jsonObject()
    }
    
    private static var des: String {
        "yJYAskGNpYjNlnQ1"
    }
}


