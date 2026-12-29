//
//  SelfConfig.swift
//  SwiftyIssued
//
//  Created by xuqisheng on 2025/3/21.
//

import Foundation

// 自研配置下发
typealias SelfConfigName = String
typealias SelfConfigCompletion = ([String: Any]) -> Void

enum SelfConfig {
    private enum SelfConfigStatus {
        case idle
        case requesting
        case success
        case failed
    }
    private static var statusMap: [SelfConfigName : SelfConfigStatus] = [:]
    private static var closuresMap: [SelfConfigName : [SelfConfigCompletion]] = [:]
    private static var dataMap: [SelfConfigName : [String : Any]] = [:]
    
    private static func status(for configName: SelfConfigName) -> SelfConfigStatus {
        statusMap[configName] ?? .idle
    }
    private static func setStatus(for configName: SelfConfigName, status: SelfConfigStatus) {
        statusMap[configName] = status
    }
    private static func closures(for configName: SelfConfigName) -> [SelfConfigCompletion] {
        closuresMap[configName] ?? []
    }
    private static func appendClosures(for configName: SelfConfigName, closure: @escaping SelfConfigCompletion) {
        var closures = closures(for: configName)
        closures.append(closure)
        closuresMap[configName] = closures
    }
    private static func clearClosures(for configName: SelfConfigName) {
        closuresMap[configName] = []
    }
    
    private static func data(for configName: SelfConfigName) -> [String : Any] {
        dataMap[configName] ?? [:]
    }
    private static func setData(for configName: SelfConfigName, data: [String: Any]) {
        dataMap[configName] = data
    }
    
    // 已经存在请求的所有 names
    private static func allNames() -> [String] {
        Array(statusMap.keys)
    }
    private static func mapNames(for names: String) -> String? {
        let allNames = allNames()
        let _nameKeys = names.components(separatedBy: ",")
        var _mapNames: String? = nil
        allNames.forEach {
            let nameKeys = $0.components(separatedBy: ",")
            if Set(_nameKeys).isSubset(of: Set(nameKeys)) {
                _mapNames = $0
            }
        }
        return _mapNames
    }
    
    
    static func request(_ param: RemoteConfig.SelfParam,
                        _ names: String,
                        completion: @escaping SelfConfigCompletion = {_ in } ) {
        // 如果当前请求的 names 已经被包含在之前的请求里，那就不再重复请求了
        var _names = names
        if let mapNames = mapNames(for: names) {
            _names = mapNames
        }
        _request(param, _names, completion: completion)
    }
    
    static func _request(_ param: RemoteConfig.SelfParam,
                         _ names: String,
                         completion: @escaping SelfConfigCompletion) {
        let status = status(for: names)
        if status == .requesting {
            appendClosures(for: names, closure: completion)
            return
        }
        
        if status == .success {
            completion(data(for: names))
            return
        }
        
        setStatus(for: names, status: .requesting)
        appendClosures(for: names, closure: completion)
        
        ConfService.v4(param, names).request { response in
            if case let .success(data) = response.result {
                setStatus(for: names, status: .success)
                setData(for: names, data: data)
            }else {
                setStatus(for: names, status: .failed)
                setData(for: names, data: [:])
            }
            
            let closures = closures(for: names)
            closures.forEach {
                $0(data(for: names))
            }
            clearClosures(for: names)
        }
    }
}
