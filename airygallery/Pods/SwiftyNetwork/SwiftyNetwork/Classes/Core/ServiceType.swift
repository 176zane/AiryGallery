//
//  ServiceType.swift
//  SwiftyNetwork
//
//  Created by liyang on 2023/11/20.
//

import Foundation
import Alamofire

public struct LogOptions: OptionSet {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    
    /// 请求体
    public static let requestBody: LogOptions = LogOptions(rawValue: 1 << 0)
    /// 请求成功时服务器返回的原始数据
    public static let successResponseOriginBody: LogOptions = LogOptions(rawValue: 1 << 1)
    /// 请求成功时服务器返回的处理过后的数据
    public static let successResponseHandleBody: LogOptions = LogOptions(rawValue: 1 << 2)
    
    
    public static let all: LogOptions = [requestBody, successResponseOriginBody, successResponseHandleBody]
    public static let simple: LogOptions = [requestBody, successResponseHandleBody]
}

public typealias HTTPMethod = Alamofire.HTTPMethod

public struct ServiceInternalError: Swift.Error {
    public enum Code {
        case val(Int)
        case str(String)
    }
    public let code: Code
    public let message: String
    
    public init(code: Int, message: String) {
        self.code = .val(code)
        self.message = message
    }
    public init(code: String, message: String) {
        self.code = .str(code)
        self.message = message
    }
}

public protocol AppIDProvider {
    /// appID，用于设置请求头X-Source
    var appID: String { get }
}
public extension AppIDProvider {
    var appID: String { Tiger.appID }
}
public protocol ServiceType: AppIDProvider {
    /// 请求域名，必须实现
    var domain: String { get }
    /// 请求路径，必须实现
    var path: String { get }
    /// 请求方法，默认post
    var method: HTTPMethod { get }
    /// 请求超时时间
    var timeoutInterval: TimeInterval? { get }
    /// 控制日志输出的组成选项，
    var logOptions: LogOptions { get }
    // 日志标签
    var tag: String? { get }
    /// 是否需要解密返回的数据
    var needDecryptTag: (String?, String) { get }
    
    /// 填充请求头
    func fillHeader(_ header: inout Header, toBeSigned string: () -> String)
    
    /// 阿里云临时AK/SK-接口通用信息接口用（sts加解密方式）
    func getPayloadX(_ payload: String) -> String
    
    /// 请求参数参数
    var query: [String: Any]? { get }
    
    /// 公共请求参数，比如设置device
    var commonParamter: [String: Any] { get }
    /// 单独的请求参数
    var paramter: [String: Any]? { get }
    
    /// 加密请求请求数据
    func encryptBodyData(_ data: Data) throws -> Data?
    /// 解密响应数据
    func decryptResponseData(_ data: Data) throws -> Data?
    /// 处理响应数据，默认返回.success(object)
    func preprocessResponseObject(_ object: [String: Any], _ handled: inout Bool) -> Result<[String: Any], ServiceInternalError>
}

import SwiftyTiger
public extension ServiceType {
    var method: HTTPMethod { .post }
    var timeoutInterval: TimeInterval? { nil }
    
    var logOptions: LogOptions { .all }
    var tag: String? { nil }
    var needDecryptTag: (String?, String) { (nil, "") }
    
    func fillHeader(_ header: inout Header, toBeSigned string: () -> String) {}
    func getPayloadX(_ payload: String) -> String { payload }
    var query: [String: Any]? { nil }
    
    var commonParamter: [String: Any] { [:] }
    var paramter: [String: Any]? { nil }
     
    func encryptBodyData(_ data: Data) throws -> Data? { data }
    func decryptResponseData(_ data: Data) throws -> Data? { data }
    func preprocessResponseObject(_ object: [String: Any], _ handled: inout Bool) -> Result<[String: Any], ServiceInternalError> {
        .success(object)
    }
}
