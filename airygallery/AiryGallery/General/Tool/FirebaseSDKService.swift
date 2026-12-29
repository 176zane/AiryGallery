//
//  FirebaseSDKService.swift
//  SwiftyIssued-Example
//
//  宿主项目提供的 Firebase 实现示例。
//  与库内 Firebase.swift 保持高度一致（函数命名、日志、逻辑）。
//

import Foundation
import FirebaseCore
import FirebaseRemoteConfig
import FirebaseAnalytics
import SwiftyTiger
import SwiftyIssued
import UIKit

typealias FRemoteConfig = FirebaseRemoteConfig.RemoteConfig
typealias IssuedRemoteConfig = SwiftyIssued.RemoteConfig

final class FirebaseSDKService: FirebaseSDKServiceProtocol {
    private lazy var remote: FRemoteConfig = {
        let remote = FRemoteConfig.remoteConfig()
        remote.configSettings.fetchTimeout = 10
        return remote
    }()
    
    private enum Status {
        case idle
        case requesting
        case success
        case failed
    }
    private var status: Status = .idle
    private var closures: [((Bool) -> Void)?] = []
    
    func configure(isDev: Bool) {
        FirebaseApp.configure()
        FirebaseConfiguration.shared.setLoggerLevel(.warning)
        let build = Tiger.appBuild
        let isTest = isDev ? "1" : "0"
        let iosVersion = UIDevice.current.systemVersion
        let country = (Locale.current as NSLocale).localeIdentifier
        
        setValue(build, forUserProperty: .vc)
        setValue(isTest, forUserProperty: .isTest)
        setValue(iosVersion, forUserProperty: .iosVersion)
        setValue(country, forUserProperty: .country)
        Utils.trace("Fireabse身份信息{build:\(build), isTest:\(isTest),iosVersion:\(iosVersion),country:\(country)}")
    }
    
    func request(completion: ((Bool) -> Void)? = nil) {
        if status == .requesting {
            closures.append(completion)
            return
        }
        if status == .success {
            completion?(true)
            return
        }
        closures.append(completion)
        status = .requesting
        remote.fetchAndActivate { s, error in
            switch s {
            case .successFetchedFromRemote:
                self.status = .success
            case .successUsingPreFetchedData:
                self.status = .success
            case .error:
                self.status = .failed
            @unknown default:
                self.status = .failed
            }
            let isSuccess = self.status == .success
            let closures = self.closures
            self.closures = []
            for c in closures {
                c?(isSuccess)
            }
        }
    }
    
    func request(_ config: IssuedRemoteConfig,
                 isPaid: Bool,
                 completion: @escaping ([String: Any]) -> Void) {
        request { flag in
            guard flag else {
                completion([:])
                return
            }
            
            let cfg_key = self.remote["cfg_key"].stringValue
            if let dict = IssuedRemoteConfig.decrypt(string: cfg_key) as? [String: Any],
               !dict.isEmpty {
                self.resetCfgKey(config, dict)
                IssuedRemoteConfig.issuedCfgKey = dict
            }
            
            let allkeys = config.validKeys(isPaid).flatMap { $0.0.map(\.key) }
            var data: [String: Any] = [:]
            for key in allkeys {
                let str = self.remote[key].stringValue
                data[key] = str
            }
            data = IssuedRemoteConfig.decrypt(data).0
            completion(data)
        }
    }
    
    func resetCfgKey(_ config: IssuedRemoteConfig, _ dict: [String: Any]) {
        let infos: [(String, ReferenceWritableKeyPath<IssuedRemoteConfig, String>)] = [("key_dy", \.subCampaign), ("key_gg", \.adCampaign)]
        for (k, path) in infos {
            guard let cfgs = dict[k] as? [[String: Any]] else { continue }
            for cfg in cfgs {
                guard let key = cfg["key"] as? String else { continue }
                
                var channelHit = true
                var campHit = true
                if let at_c = cfg["at_c"] as? [String], !at_c.isEmpty {
                    if let channel = Issued.firebaseChannel,
                       at_c.contains("\(channel)") {
                        channelHit = true
                    }else {
                        channelHit = false
                    }
                }
                
                if let camps = cfg["camp"] as? [String], !camps.isEmpty {
                    if let camp = Issued.campaign,
                       !camp.isEmpty,
                       camps.contains(where: { camp.range(of: $0) != nil }) {
                        campHit = true
                    }else {
                        campHit = false
                    }
                }
                
                if channelHit && campHit {
                    config[keyPath: path] = key
                    break
                }
            }
        }
    }
    
    func setValue(_ value: String?, forUserProperty property: FirebaseUserProperty) {
        Analytics.setUserProperty(value, forName: property.rawValue)
    }
    
    func logEvent(_ name: String, withValues values: [String: Any]?) {
        Utils.logEvent("开始上传Firebase打点\(Tiger.okJsonString(values))")
        Analytics.logEvent(name, parameters: values)
    }
}
