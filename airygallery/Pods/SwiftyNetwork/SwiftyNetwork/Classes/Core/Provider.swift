//
//  Provider.swift
//  SwiftyNetwork
//
//  Created by liyang on 2023/11/20.
//

import Foundation
import Dispatch
import Alamofire

fileprivate final class Preprocess: URLRequestConvertible {
    let service: ServiceType
    let timeoutInterval: TimeInterval
    let params: [String: Any]?
    
    private(set) var reqParam: [String: Any] = [:]
    init(_ service: ServiceType, params: [String: Any]?, timeout: TimeInterval) {
        self.service = service
        self.params = params
        self.timeoutInterval = timeout
    }
    
    var plainBody: String?
    
    func asURLRequest() throws -> URLRequest {
        let domain = service.domain
        let path = service.path
        guard let url = URL(string: path, relativeTo: URL(string: domain)) else {
            throw AFError.invalidURL(url: domain + path)
        }
        
        let method = service.method
        var req = try URLRequest(url: url, method: method)
        
        // 处理query
        req = try URLEncoding.queryString.encode(req, with: service.query)
        
        guard let url = req.url else {
            throw AFError.parameterEncodingFailed(reason: .missingURL)
        }
        
        // 处理请求参数
        var param = service.commonParamter
        if let temp = service.paramter, !temp.isEmpty {
            param.merge(temp) { $1 }
        }
        if let temp = self.params, !temp.isEmpty {
            param.merge(temp) { $1 }
        }
        self.reqParam = param
        if !param.isEmpty {
            if method == .get {
                req = try URLEncoding.queryString.encode(req, with: param)
            } else {
                req = try JSONEncoding.default.encode(req, with: param)
            }
        }
        // 设置请求超时
        req.timeoutInterval = self.timeoutInterval
        
        /// 处理请求头
        var header = Header()
        header[.contentType] = "application/json"
        header[.xSource] = service.appID
        let payload: String
        if let data = req.httpBody {
            payload = String(data: data, encoding: .utf8) ?? ""
        } else { payload = "" }
        let payloadX = service.getPayloadX(payload)
        service.fillHeader(&header) {
            return [method.rawValue, url.path, url.query ?? "", payloadX]
                .joined(separator: "\n")
        }
        if payloadX != payload {
            req.httpBody = payloadX.utf8Data
        }
        req.allHTTPHeaderFields = header.fields
        
        if let data = req.httpBody {
            plainBody = String(data: data, encoding: .utf8)
            guard let bodyData = try service.encryptBodyData(data) else {
                throw Crypto.Error.encrypt
            }
            req.httpBody = bodyData
        }
        return req
    }
}
fileprivate final class Postprocess: DataResponseSerializerProtocol {
    let service: ServiceType
    init(_ service: ServiceType) {
        self.service = service
    }
    private(set) var successLog: String = ""
    private(set) var failtureLog: String?
    func serialize(request: URLRequest?, response: HTTPURLResponse?, data: Data?, error: Error?) throws -> [String: Any] {
        if let err = error { throw err }
        
        guard let data = data, !data.isEmpty else {
            return [:]
        }
        
        var needDecrypt = false
        if service.needDecryptTag.0 == nil {
            needDecrypt = true
        }else {
            if let key = service.needDecryptTag.0,
               !key.isEmpty,
               response?.headers[key] == service.needDecryptTag.1 {
                needDecrypt = true
            }else {
                needDecrypt = false
            }
        }
        
        var decryptData = data
        if needDecrypt {
            guard let data = try service.decryptResponseData(data) else {
                throw Crypto.Error.decrypt
            }
            decryptData = data
        }
        
        do {
            let result = try JSONSerialization.jsonObject(with: decryptData, options: .allowFragments)
            
            var handled = false
            var json: [String: Any]
            if let res = result as? [String: Any] {
                json = res
            } else if let arr = result as? [[String: Any]],
                      arr.count == 1 {
                handled = true
                json = arr[0]
            } else {
                handled = true
                json = ["data": result]
            }
            if let xVector = response?.headers[Header.Field.xVector.rawValue] as? String {
                json[Header.Field.xVector.rawValue] = xVector
            }
            switch service.preprocessResponseObject(json, &handled) {
            case let .success(result):
                if Tiger.logEnable {
                    let utf8String = String(data: decryptData, encoding: .utf8) ?? "Empty"
                    let op = service.logOptions
                    if handled {
                        var cmps: [String] = []
                        if op.contains(.successResponseOriginBody) {
                            cmps.append("原数据：\(utf8String)")
                        }
                        if op.contains(.successResponseHandleBody) {
                            cmps.append("处理后数据：\(Tiger.okJsonString(result))")
                        }
                        successLog = cmps.joined(separator: "\n")
                    } else {
                        if op.contains(.successResponseOriginBody) {
                            successLog = utf8String
                        }
                    }
                }
                return result
            case let .failure(error): throw error
            }
        } catch {
            failtureLog = String(data: decryptData, encoding: .utf8)
            throw AFError.responseSerializationFailed(reason: .jsonSerializationFailed(error: error))
        }
    }
}

public enum GomoError: Swift.Error, LocalizedError {
    case af(AFError)
    case ret1(code: Int, msg: String)
    case ret2(code: String, msg: String)
    
    public var message: String? {
        switch self {
        case let .ret1(_, msg),
            let .ret2(_, msg):
            return msg
        default: return nil
        }
    }
    
    public var errorDescription: String? {
        switch self {
        case .af(let err):
            return err.errorDescription
        case let .ret1(code: code, msg: msg):
            return "Internal error with code \(code) message \(msg)"
        case let .ret2(code: code, msg: msg):
            return "Internal error with code \(code) message \(msg)"
        }
    }
    
    public var statusCode: Int? {
        guard case let .af(afError) = self else {
            return nil
        }
        return afError.responseCode
    }
}

import SwiftyTiger
public struct Response {
    public let request: URLRequest?
    /// 请求参数
    public let reqParam: [String: Any]
    public let result: Result<[String: Any], GomoError>
    /// 请求耗时
    public let duration: TimeInterval
    public let response: HTTPURLResponse?
}
public enum Provider {
    
    private static let session = Alamofire.Session()
    
    public static var timeout: TimeInterval {
        get { session.sessionConfiguration.timeoutIntervalForRequest }
        set {
            session.sessionConfiguration.timeoutIntervalForRequest = newValue
        }
    }
    
    @discardableResult
    public static func request(_ service: ServiceType,
                               params: [String: Any]? = nil,
                               timeout: TimeInterval? = nil,
                               completion: @escaping (Response) -> Void) -> Cancellable {
        let interval = timeout ?? service.timeoutInterval ?? Self.timeout
        let process1 = Preprocess(service, params: params, timeout: interval)
        
        let process2 = Postprocess(service)
        let req = session.request(process1)
//            .validate()
            .response(queue: .global(qos: .userInitiated), responseSerializer: process2) { response in
            let newRes = response.mapError { (afErr) -> GomoError in
                guard let underlyErr = afErr.underlyingError else {
                    return .af(afErr)
                }
                if let err = underlyErr as? GomoError {
                    return err
                }
                if let err = underlyErr as? ServiceInternalError {
                    switch err.code {
                    case .val(let code):
                        return .ret1(code: code, msg: err.message)
                    case .str(let code):
                        return .ret2(code: code, msg: err.message)
                    }
                }
                return .af(afErr)
            }
            if let way = Tiger.logWay {
                let items = newRes.buildLog(service.logOptions,
                                            process1: process1,
                                            process2: process2)
                let f = way.Func
                let t = service.tag ?? "[Network]"
                if way == .print {
                    f("\(t)\n\(items.0)\n\(items.1)")
                } else {
                    f("\n\(t)\n\(items.0)")
                    f("\n\(items.1)")
                }
            }
            
            let result = Response(request: newRes.request,
                                  reqParam: process1.reqParam,
                                  result: newRes.result,
                                  duration: newRes.taskDuration ?? 0,
                                  response: newRes.response)
            DispatchQueue.main.async {
                completion(result)
            }
        }
        return CancellableToken(request: req)
    }
}
extension ServiceType {
    
    @discardableResult
    public func request(params: [String: Any]? = nil,
                        timeout: TimeInterval? = nil,
                        completion: @escaping (Response) -> Void) -> Cancellable {
        return Provider.request(self,
                                params: params,
                                timeout: timeout,
                                completion: completion)
    }
}


fileprivate extension URLRequest {
    func buildLog(_ options: LogOptions, body: String?) -> String {
        var cmps: [String] = []
        let path = url?.absoluteString ?? "none"
        cmps.append("请求路径：\(httpMethod ?? "unknown") \(path)")
        let headers = Tiger.okJsonString(allHTTPHeaderFields, "none")
        cmps.append("请求头：\(headers)")
        if options.contains(.requestBody) {
            let paylod: String
            if let b = body, !b.isEmpty {
                paylod = b
            } else {
                if let data = httpBody {
                    paylod = String(data: data, encoding: .utf8) ?? ""
                } else { paylod = "none" }
            }
            cmps.append("请求体：\(paylod)")
        }
        return cmps.joined(separator: "\n")
    }
}

fileprivate extension Alamofire.DataResponse where Success == [String: Any], Failure == GomoError {
    var taskDuration: TimeInterval? {
        metrics.map(\.taskInterval.duration)
    }
    func buildLog(_ options: LogOptions,
                  process1: Preprocess,
                  process2: Postprocess) -> (String, String) {
        let first = "******* Request Info *******\n\(request?.buildLog(options, body: process1.plainBody) ?? "None")"
        let second = "******* Response Info *******\n\(buildResponseLog(with: process2.successLog, failure: process2.failtureLog))"
        return (first, second)
    }
    
    func buildResponseLog(with success: String, failure: String?) -> String {
        guard let res = response else {
            return "请求结果 \(self.result)"
        }
        var components: [String] = []
        components.append("响应信息：Status Code: \(res.statusCode), Data Length: \(data?.count ?? 0)")
        components.append("响应头：\(Tiger.okJsonString(res.allHeaderFields, "none"))")
        
        switch self.result {
        case .failure(let error):
            var log = error.errorDescription ?? "none"
            if let text = failure, !text.isEmpty {
                log = "\(text), error: " + log
            }
            let tmp = "请求失败：\(log)"
            components.append(tmp)
        case .success:
            let tmp = "请求成功：\n\(success)"
            components.append(tmp)
        }
        components.append("请求耗时：\(taskDuration.map { "\($0)s" } ?? "None")")
        return components.joined(separator: "\n")
    }
}
