//
//  Tiger+Add.swift
//  SwiftyTiger
//
//  Created by 李阳 on 2024/4/7.
//

import Foundation
import UIKit
import AppTrackingTransparency
import AdSupport
import CoreTelephony

extension Tiger {
    private static var firstLaunchKey: String {
        "SwiftyTiger_isFirstLaunch"
    }
    private static var _isFirstLaunch: Bool = KVStore[firstLaunchKey] ?? true
    public static var isFirstLaunch: Bool {
        get { _isFirstLaunch }
        set {
            KVStore[firstLaunchKey] = newValue
        }
    }
    
    static var subAidKey: String {
        "SwiftyTiger_subAid"
    }
}

extension Tiger {
    public static let keychain = KeyChain(service: appID)
    
    // UUID 存储的 Key
    private static var uuidKeychainAccount: String {
        "\(appID)_XD_DEVICE_TOKEN"
    }
    private static var uuidUserDefaultsKey: String {
        "SwiftyTiger_UUID_\(appID)"
    }
    
    public static func clearAll() {
        KVStore.remove(key: firstLaunchKey)
        KVStore.remove(key: subAidKey)
        try? keychain.deleteAllPasswords()
        UserDefaults.standard.removeObject(forKey: uuidUserDefaultsKey)
    }
    public static func clear() {
        KVStore.remove(key: firstLaunchKey)
        KVStore.remove(key: subAidKey)
        clearUUID()
        clearIDFA()
    }
    
    public static var uuid: String {
        let account = uuidKeychainAccount
        
        // 1. 优先从 Keychain 读取
        if let uuid = try? keychain.password(for: account), !uuid.isEmpty {
            // 同时保存到 UserDefaults 作为备份
            UserDefaults.standard.set(uuid, forKey: uuidUserDefaultsKey)
            return uuid
        }
        
        // 2. 如果 Keychain 读取失败，尝试从 UserDefaults 读取（降级方案）
        // 这种情况通常发生在 App 转移主体后，Team ID 变化导致 Keychain 无法访问
        if let uuid = UserDefaults.standard.string(forKey: uuidUserDefaultsKey), !uuid.isEmpty {
            // 尝试将 UserDefaults 中的 UUID 迁移回 Keychain（使用新的 Team ID）
            _ = try? keychain.setPassword(uuid, for: account)
            return uuid
        }
        
        // 3. 如果都失败，生成新的 UUID
        let uuid = UUID().uuidString
        
        // 4. 同时保存到 Keychain 和 UserDefaults（双重备份）
        _ = try? keychain.setPassword(uuid, for: account)
        UserDefaults.standard.set(uuid, forKey: uuidUserDefaultsKey)
        
        return uuid
    }
    
    @discardableResult
    public static func clearUUID() -> Bool {
        let account = uuidKeychainAccount
        var success = true
        
        // 清除 Keychain
        success = success && .create {
            try keychain.deletePassword(for: account)
        }
        
        // 清除 UserDefaults
        UserDefaults.standard.removeObject(forKey: uuidUserDefaultsKey)
        
        return success
    }
    
    /*
     以下操作均会改变IDFA的值:

     通过设置→通用→还原→抹掉所有内容和设置
     通过iTunes还原设备
     通过设置→隐私→广告→限制广告追踪(一旦用户限制了广告追踪，我们获取到的IDFA将是一个固定的IDFA，即一连串零：00000000-0000-0000-0000-000000000000)
     */
    public static var idfa: String {
        var idfa: String = ""
        if #available(iOS 14, *) {
            let status = ATTrackingManager.trackingAuthorizationStatus
            if status == .authorized {
                idfa = ASIdentifierManager.shared().advertisingIdentifier.uuidString
            } else {
                Tiger.trace("Warning 获取idfa时ATT权限状态\(status)")
            }
        } else {
            if ASIdentifierManager.shared().isAdvertisingTrackingEnabled {
                idfa = ASIdentifierManager.shared().advertisingIdentifier.uuidString
            } else {
                Tiger.trace("Warning 获取idfa时isAdvertisingTrackingEnabled为false")
            }
        }
        if !idfa.isEmpty, idfa != "00000000-0000-0000-0000-000000000000" {
            return idfa
        }
        Tiger.trace("Warning 将使用自定义idfa")
        let account = "\(appID)_AD_ID"
        if let idfa = try? keychain.password(for: account), !idfa.isEmpty {
            return idfa
        }
        idfa = "custom-" + UUID().uuidString
        try? keychain.setPassword(idfa, for: account)
        return idfa
    }
    @discardableResult
    public static func clearIDFA() -> Bool {
        let account = "\(appID)_AD_ID"
        return .create {
            try keychain.deletePassword(for: account)
        }
    }
    
    private static var cachedIDFV: String? = nil
    public static var idfv: String {
        if let _idfv = cachedIDFV {
            return _idfv
        }
        if let _idfv = UIDevice.current.identifierForVendor?.uuidString {
            cachedIDFV = _idfv
            return _idfv
        }
        return ""
    }
    
    public static var timeZone: String {
        let seconds = TimeZone.current.secondsFromGMT()
        let offset = seconds / 3600
        if offset < 0 { return "GMT\(offset)" }
        return "GMT+\(offset)"
    }
    
    public static let countryCode = (simCountryCode ?? deviceCountryCode ?? languageCountryCode).lowercased()
    
    public static let isChinese = countryCode.contains("cn")
    
    public static let telephony = CTTelephonyNetworkInfo()
    public static var simCountryCode: String? {
        return telephony.subscriberCellularProvider?.safeCountryCode
    }
    
    public static var locale: NSLocale {
        NSLocale.current as NSLocale
    }
    public static var deviceCountryCode: String? {
        return locale.countryCode
    }
    public static var languageCountryCode: String {
        let code = locale.localeIdentifier
        return (code as NSString).components(separatedBy: "_").last ?? code
    }
    
    public private(set) static var lowISO639LanguageCode = locale.languageCode.lowercased()
    /// 有项目有应用内切换多语言需求
    public static func setISO639LanguageCode(_ code: String) {
        if let code = (code as NSString).components(separatedBy: "-").first {
            lowISO639LanguageCode = code.lowercased()
        }
    }
    
    public static var appVersion: String {
        string(for: "CFBundleShortVersionString") ?? ""
    }
    
    public static var appBuild: String {
        string(for: "CFBundleVersion") ?? ""
    }
    
    public static var deviceName: String {
        return Device.current.description
    }
}

extension CTCarrier {
    public var safeCountryCode: String? {
        guard let code = isoCountryCode, !code.isEmpty else {
            return nil
        }
        if code == "--" { return nil }
        return code
    }
}

extension Tiger {
    private static func string(for key: String) -> String? {
        guard let value = Bundle.main.infoDictionary?[key] as? String else {
            return nil
        }
        return value
    }
}


private protocol _OptionalProtocol {
    var _deepUnwrapped: Any? { get }
}
extension Optional: _OptionalProtocol {
    fileprivate var _deepUnwrapped: Any? {
        if let wrapped = self {
            if let op = wrapped as? _OptionalProtocol {
                return op._deepUnwrapped
            } else {
                return wrapped
            }
        }
        return nil
    }
}
extension Tiger {
    public static func json(from string: String?) -> Any? {
        guard let str = string, let data = str.data(using: .utf8) else {
            return nil
        }
        return json(from: data)
    }
    public static func json(from data: Data?) -> Any? {
        data.flatMap { try? JSONSerialization.jsonObject(with: $0) }
    }
    
    public static func filterNullValue(_ value: Any, _ nullableString: [String] = []) -> Any? {
        switch value {
        case let str as String:
            let lowstr = str.lowercased()
            if lowstr == "nil" || lowstr == "null" ||
                nullableString.contains(lowstr) { return nil }
            return str
        case _ as NSNull: return nil
        case let opVal as _OptionalProtocol:
            if let v = opVal._deepUnwrapped {
                return filterNullValue(v, nullableString)
            } else {
                return nil
            }
        default: return value
        }
    }
    public static func deepFilterNullValue(_ value: Any, _ nullableString: [String] = []) -> Any? {
        guard let json = filterNullValue(value, nullableString) else {
            return nil
        }
        switch json {
        case let array as [Any]:
            return array.compactMap { deepFilterNullValue($0, nullableString) }
        case let dictionary as [AnyHashable: Any]:
            return dictionary.compactMapValues{ deepFilterNullValue($0, nullableString) }
        default: return value
        }
    }
    
    public static func jsonData(_ obj: Any) throws -> Data {
        var options: JSONSerialization.WritingOptions = [.sortedKeys]
        if #available(iOS 13.0, *) {
            options.insert(.withoutEscapingSlashes)
        }
        return try JSONSerialization.data(withJSONObject: obj, options: options)
    }
    public static func jsonData(of object: Any?) -> Data? {
        guard let obj = object else { return nil }
        guard JSONSerialization.isValidJSONObject(obj) else { return nil }
        return try? jsonData(obj)
    }
    public static func jsonString(of object: Any?) -> String? {
        guard let data = jsonData(of: object) else { return nil }
        return String(data: data, encoding: .utf8)
    }
    public static func okJsonString(_ object: Any?, _ nilDesc: @autoclosure () -> String = "nil") -> String {
        jsonString(of: object) ?? nilDesc()
    }
    
    public static func data<T: Encodable>(of object: T) -> Data? {
        return try? JSONEncoder().encode(object)
    }
}
/*
fileprivate protocol OptionalType {
    associatedtype Wrapped
    
    var value: Optional<Wrapped> { get }
}
extension OptionalType {
    fileprivate var wrapType: Any {
        if let val = value, let opVal = val as? (any OptionalType) {
            return opVal.wrapType
        }
        return Wrapped.self
    }
}
extension Optional: OptionalType {
    var value: Optional<Wrapped> { self }
}
extension Tiger {
    public static func propertiesType(of val: Any) -> [(String, Any)] {
        let mirror = Mirror(reflecting: val)
        let childs = sequence(first: mirror, next: \.superclassMirror).flatMap(\.children)
        if childs.isEmpty { return [] }
        var res: [(String, Any)] = []
        for child in childs {
            guard case let (label?, value) = child else { continue }
            let lbl = label.hasPrefix("_") ? String(label.dropFirst()) : label
            let t: Any
            if let op = value as? (any OptionalType) {
                t = op.wrapType
            } else { t = type(of: val) }
            res.append((lbl, t))
        }
        return res
    }
}
*/

extension Tiger {
    
    private static func rawValue(of val: Any) -> Any {
        if let raw = val as? (any RawRepresentable) {
            return raw.rawValue
        }
        if let dict = val as? [AnyHashable: Any] {
            return dict.reduce(into: [String: Any]()) {
                $0[$1.key.description] = rawValue(of: $1.value)
            }
        }
        if let array = val as? [Any] {
            return array.map(rawValue)
        }
        let mirror = Mirror(reflecting: val)
        if mirror.displayStyle == .enum {
            return String(describing: val)
        }
        let childs = sequence(first: mirror, next: \.superclassMirror).flatMap(\.children)
        if childs.isEmpty { return val }
        var res: [String: Any] = [:]
        for child in childs {
            guard case let (label?, value) = child else { continue }
            guard let x = filterNullValue(value) else { continue }
            let lbl = label.hasPrefix("_") ? String(label.dropFirst()) : label
            res[lbl] = rawValue(of: x)
        }
        return res
    }
    public static func keyValues(of val: Any) -> [String: Any] {
        let map = (rawValue(of: val) as? [String: Any]) ?? [:]
        return map
    }
 }

extension Tiger {
    public static func urlError(_ desc: String) -> NSError {
        NSError(domain: NSURLErrorDomain, code: NSURLErrorUnknown, userInfo: [NSLocalizedDescriptionKey: desc])
    }
}
extension URLSession {
    public func at_dataTask(with request: URLRequest, completion: @escaping @Sendable (Result<(Data, URLResponse), Error>) -> Void) -> URLSessionDataTask {
        dataTask(with: request) { data, response, error in
            if let data = data, let res = response {
                completion(.success((data, res)))
            } else {
                let err = error ?? Tiger.urlError("cast failure error")
                completion(.failure(err))
            }
        }
    }
}
//extension Mirror {
//    public var allValidChilds: [(label: String, value: Any)] {
//        let childs = sequence(first: self, next: \.superclassMirror).flatMap(\.children)
//        if childs.isEmpty { return [] }
//        return childs.compactMap { child -> (String, Any)? in
//            guard let label = child.label else { return nil }
//            return (label, child.value)
//        }
//    }
//}

extension Tiger {
    private static let queueKey = DispatchSpecificKey<Bool>()
    private static let queueContext = true
    public static let queue = {
        let queue = DispatchQueue(label: "SwiftyTiger.queue")
        queue.setSpecific(key: queueKey, value: queueContext)
        return queue
    }()
    
    public static func queue_after(_ delay: TimeInterval, execute closure: @escaping () -> Void) {
        queue.asyncAfter(deadline: .now() + delay, execute: closure)
    }
    /// 可以取消
    public static func queue_afterItem(_ delay: TimeInterval, execute closure: @escaping () -> Void) -> DispatchWorkItem {
        let item = DispatchWorkItem(block: closure)
        queue.asyncAfter(deadline: .now() + delay, execute: item)
        return item
    }
    public static func queue_sync<T>(_ block: () throws -> T) rethrows -> T {
        if DispatchQueue.getSpecific(key: queueKey) == queueContext {
            return try block()
        } else {
            return try queue.sync(execute: block)
        }
    }
}


extension Bool {
    public static func create(_ action: () throws -> Void) -> Bool {
        do {
            try action()
            return true
        } catch {
            return false
        }
    }
}


import CommonCrypto
extension Tiger {
    static func encrypt(_ plainText: String) -> String? {
        guard let data = plainText.data(using: .utf8, allowLossyConversion: true),
              let keyData = config.desKey.data(using: .utf8) else {
            return nil
        }
        
        let cryptSize = data.count + kCCBlockSizeDES
        var crpytData = [UInt8](repeating: 0, count: cryptSize)
        var actualOutSize: Int = 0
        let status = keyData.withUnsafeBytes { keyBytes in
            return data.withUnsafeBytes { dataBytes in
                let ecbMode = CCOptions(kCCOptionECBMode + kCCOptionPKCS7Padding)
                return CCCrypt(CCOperation(kCCEncrypt),
                               CCAlgorithm(kCCAlgorithmDES),
                               ecbMode,
                               keyBytes.baseAddress,
                               kCCKeySizeDES, nil,
                               dataBytes.baseAddress,
                               dataBytes.count,
                               &crpytData,
                               cryptSize,
                               &actualOutSize)
            }
        }
        // kCCKeySizeError -4310
        if status == kCCSuccess {
            return Data(bytes: crpytData, count: actualOutSize).base64EncodedString()
        }
        return nil
    }
}
