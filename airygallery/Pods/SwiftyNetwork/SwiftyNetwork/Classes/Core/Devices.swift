//
//  Device.swift
//  SwifterKnife_Example
//
//  Created by liyang on 2023/11/16.
//  Copyright © 2023 CocoaPods. All rights reserved.
//

import Foundation
import UIKit
import CoreTelephony
import Alamofire
import SwiftyTiger

public enum Device {
}


public extension Device {
    /// 版本号
    static var appBuild: String {
        Tiger.appBuild
    }
    /// 版本名
    static var appVersion: String {
        Tiger.appVersion
    }
    
    static var dtype: Int { 2 }
    
    static var phoneModel: String {
        UIDevice.current.model
    }
    static var network: String {
        switch Alamofire.NetworkReachabilityManager.default?.status {
        case let .reachable(type):
            switch type {
            case .ethernetOrWiFi:
                return "wifi"
            case .cellular:
                guard let technology = Tiger.telephony.currentRadioAccessTechnology else {
                    return "unknown"
                }
                if #available(iOS 14.1, *) {
                    if technology == CTRadioAccessTechnologyNR ||
                        technology == CTRadioAccessTechnologyNRNSA {
                        return "5G"
                    }
                }
                switch technology {
                case CTRadioAccessTechnologyGPRS,
                CTRadioAccessTechnologyEdge:
                    return "2G"
                case CTRadioAccessTechnologyWCDMA,
                    CTRadioAccessTechnologyHSDPA,
                    CTRadioAccessTechnologyHSUPA,
                    CTRadioAccessTechnologyCDMA1x,
                    CTRadioAccessTechnologyCDMAEVDORev0,
                    CTRadioAccessTechnologyCDMAEVDORevA,
                    CTRadioAccessTechnologyCDMAEVDORevB,
                CTRadioAccessTechnologyeHRPD:
                    return "3G"
                case CTRadioAccessTechnologyLTE:
                    return "4G"
                default: return "unknown"
                }
            }
        case .unknown, .notReachable, .none:
            return "unknown"
        }
    }
    
    static var country: String = {
        (Tiger.deviceCountryCode ?? Tiger.languageCountryCode).uppercased()
    }()
    
    static var timeZone: String {
        TimeZone.current.abbreviation() ?? ""
    }
    
    static var language: String {
        return Tiger.lowISO639LanguageCode
    }
    
    static var sysVersion: String {
        UIDevice.current.systemVersion
    }
    
    static var channel: String { "500" }
    static var timestamp: Int {
        Int(round(Date().timeIntervalSince1970 * 1000))
    }

    public static var uuid: String {
        Tiger.uuid
    }
    /// 旧面相接口Device
    static func facecore(_ appID: String) -> [String: Any] {
        ["cversion": appBuild,
         "country": country,
         "zone_id": timeZone,
         "lang": language,
         "pkgname": appID,
         "did": uuid,
         "platform": dtype]
    }

    /// 新图形接口Device
    static func graphics(_ appID: String) -> [String: Any] {
        ["version_number": appBuild,
         "type": dtype,
         "phone_model": phoneModel,
         "pkgname": appID,
         "device_id": uuid,
         "net_type": network]
    }

    /// 下发配置接口Device
    static func configuration(_ appID: String) -> [String: Any] {
        ["country": country,
         "lang": language,
         "channel": channel,
         "pkgname": appID,
         "aid": uuid,
         "version_number": appBuild,
         "system_version_name": sysVersion]
    }

    /// 订阅上报接口Device
    static func subscription() -> [String: Any] {
        ["dtype": dtype,
         "did": uuid,
         "lang": language,
         "country": country,
         "channel": channel,
         "net_type": network,
         "phone_model": phoneModel,
         "app_version_number": appBuild,
         "app_version_name": appVersion,
         "system_version_name": sysVersion]
    }

    /// 反馈上报接口Device
    static func feedback(_ appID: String, productID: String) -> [String: Any] {
        ["app_version": appBuild,
         "device_type": dtype,
         "phone_model": phoneModel,
         "product_id": productID,
         "device_id": uuid,
         "system_version": sysVersion,
         "package_name": appID,
         "language": language,
         "zone": timeZone,
         "net_type": network]
    }
    /// 短信验证接口Device
    static func account(_ appID: String) -> [String: Any] {
        ["app_version_number": appBuild,
         "app_version_name": appVersion,
         "dtype": dtype,
         "did": uuid,
         "lang": language,
         "country": country,
         "net_type": network,
         "package_name": appID]
    }

    /// geniusArt接口Device
    static func geniusArt(_ appID: String) -> [String: Any] {
        ["version_number": appBuild,
         "type": dtype,
         "phone_model": phoneModel,
         "net_type": network,
         "device_id": uuid,
         "country": country,
         "lang": language]
    }

    /// 支付网关接口Device
    static func paygateway() -> [String: Any] {
        ["dtype": dtype,
         "did": uuid,
         "lang": language,
         "country": country,
         "app_version_number": appBuild]
    }

    /// 买量识别信息单元
    static func vrf(_ appID: String) -> [String: Any] {
        ["udid": uuid,
         "idfa": Tiger.idfa,
         "cversion": appBuild,
         "country": country,
         "lang": language,
         "pkgName": appID,
         "platform": "IOS",
         "model": phoneModel,
         "system": sysVersion,
         "ua": HTTPHeader.defaultUserAgent.value,
         "idfv" : Tiger.idfv,
         "bundleid" : Bundle.main.bundleIdentifier ?? ""]
    }

    /// go-cloud信息单元
    static func goCloud(_ appID: String, imgLabel: String?) -> [String: Any] {
        var info: [String: Any] = ["pkg_name": appID,
                                   "version_number": appBuild,
                                   "type": dtype,
                                   "phone_model": phoneModel,
                                   "net_type": network,
                                   "device_id": uuid,
                                   "lang": language,
                                   "country": country]
        if let lbl = imgLabel, !lbl.isEmpty {
            info["image_label"] = lbl
        }
        return info
    }
}

public extension AppIDProvider {
    var facecoreDevices: [String: Any] {
        Device.facecore(appID)
    }
    var graphicsDevices: [String: Any] {
        Device.graphics(appID)
    }
    var configurationDevices: [String: Any] {
        Device.configuration(appID)
    }
    var accountDevices: [String: Any] {
        Device.account(appID)
    }
    func feedbackDevices(productID: String) -> [String: Any] {
        Device.feedback(appID, productID: productID)
    }
    var geniusArtDevices: [String: Any] {
        Device.geniusArt(appID)
    }
    
    var vrfDevices: [String: Any] {
        Device.vrf(appID)
    }
    
    func goCloud(imgLabel: String? = nil) -> [String: Any] {
        Device.goCloud(appID, imgLabel: imgLabel)
    }
}

public extension Dictionary where Key == String, Value == Any {
    public func safeBase64String(desKey: String? = nil) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: self, options: [.sortedKeys]) else { return "" }
        guard let key = desKey, !key.isEmpty else {
            return data.safeBase64EncodedString
        }
        guard let keyData = key.paddingTo4.base64EncodedData else {
            return ""
        }
        return data.encrypt(keyData: keyData)?.safeBase64EncodedString ?? ""
    }
}
