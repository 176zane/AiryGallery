//
//  Service.swift
//  SwiftyIAP
//
//  Created by 李阳 on 2024/5/7.
//

import Foundation
import SwiftyNetwork

enum ServiceConfig {
    static var ipayConfig: IPayliteConfig!
    static var paygatewayConfig: PaygatewayConfig!
}

public final class IPayliteConfig {
    public let domain: String
    public let clientID: String
    public let signatureKey: String
    public let desKey: String
    
    public init(domain: String, clientID: String, signatureKey: String, desKey: String) {
        self.domain = domain
        self.clientID = clientID
        self.signatureKey = signatureKey
        self.desKey = desKey.paddingTo4
    }
    public static var development: IPayliteConfig {
        .init(domain: "https://ipaylite-stage.ourstrade.com",
              clientID: "vPD2moYN6lyQ6zWHwYMMVoWS",
              signatureKey: "cDuAdOHXXlGdIA0j7kJANRY7CtAbljAu",
              desKey: "XdlJxJRDTOU")
    }
}

/// Apple订阅服务 https://wiki.3g.net.cn/pages/viewpage.action?pageId=24610526
enum IPayliteService: String, ServiceType {
    var config: IPayliteConfig { ServiceConfig.ipayConfig! }
    
    case verifySubscription = "/api/v3/subscription/report"
    
    var domain: String {
        config.domain
    }
    var tag: String? { "[IAP]" }
    var logOptions: LogOptions {
        [.successResponseOriginBody, .successResponseHandleBody]
    }
    var path: String { rawValue }
    var query: [String : Any]? {
        ["client_id": config.clientID]
    }
    func fillHeader(_ header: inout Header, toBeSigned string: () -> String) {
        header[.xSignature] = HMAC.sign(message: string, with: config.signatureKey)
        header[.xCrypto] = "des"
    }
    var commonParamter: [String : Any] {
        ["device": Device.subscription()]
    }
    func encryptBodyData(_ data: Data) throws -> Data? {
        data.encrypt(keyData: config.desKey.base64EncodedData)
    }
    func decryptResponseData(_ data: Data) throws -> Data? {
        data.decrypt(keyData: config.desKey.base64EncodedData)
    }
    func preprocessResponseObject(_ object: [String : Any], _ handled: inout Bool) -> Result<[String : Any], ServiceInternalError> {
        PaygatewayService.preorder.preprocessResponseObject(object, &handled)
    }
}


public final class PaygatewayConfig {
    
    public let domain: String
    public let clientID: String
    public let signatureKey: String
    public let desKey: String
    /// 有用户系统的话请设置此值，没有的话默认会传uuid
    public var accountId: String?
    
    public init(domain: String,
                clientID: String,
                signatureKey: String,
                desKey: String,
                accountId: String? = nil) {
        self.domain = domain
        self.clientID = clientID
        self.signatureKey = signatureKey
        self.desKey = desKey.paddingTo4
        self.accountId = accountId
    }
    
    public static var development: PaygatewayConfig {
        .init(domain: "http://paygateway.stage.gomo.com",
              clientID: "face_test",
              signatureKey: "45EvPNpXljNBbfCSbFGkIRzoFgO0nR2S",
              desKey: "ipJ7PoDQuYwqCePH",
              accountId: nil)
    }
}
/// 支付网关 https://wiki.3g.net.cn/pages/viewpage.action?pageId=20025053
enum PaygatewayService: String, ServiceType {
    
    /// 生成预支付订单接口
    case preorder = "/api/v2/ios/preorder"
    /// 内购订单验单接口
    case verificationProduct = "/api/v2/ios/verification/product"
    
    var config: PaygatewayConfig { ServiceConfig.paygatewayConfig! }
    
    var domain: String {
        config.domain
    }
    
    var tag: String? { "[IAP]" }
    var logOptions: LogOptions {
        switch self {
        case .preorder: return .all
        case .verificationProduct:
            return [.successResponseOriginBody, .successResponseHandleBody]
        }
    }
    var path: String { rawValue }
    
    var query: [String : Any]? {
        ["client_id": config.clientID,
         "timestamp": Device.timestamp]
    }
    func fillHeader(_ header: inout Header, toBeSigned string: () -> String) {
        header[.xSignature] = HMAC.sign(message: string, with: config.signatureKey)
        header[.xCrypto] = "des"
//        header[.xAccountId] = config.clientID
        header[.xAccountId] = config.accountId ?? Tiger.uuid
    }
    var commonParamter: [String : Any] {
        ["device": Device.paygateway()]
    }
    
    func encryptBodyData(_ data: Data) throws -> Data? {
        data.encrypt(keyData: config.desKey.base64EncodedData)
    }
    func decryptResponseData(_ data: Data) throws -> Data? {
        data.decrypt(keyData: config.desKey.base64EncodedData)
    }
    /*
     {"error_result":{"error_code":"SUCCESS","error_msg":"SUCCESS"},"tran_id":"122024050714174601006896210085","pay_method":"IN_APP_PRODUCT_PURCHASE","partner":{}}
     */
    func preprocessResponseObject(_ object: [String : Any], _ handled: inout Bool) -> Result<[String : Any], ServiceInternalError> {
        guard let result = object["error_result"] as? [String: Any],
              let code = (result["error_code"] as? String)?.lowercased() else {
            return .failure(.init(code: "Invalid format", message: "invalid response format"))
        }
        if code == "success" {
            handled = true
            var json = object
            json.removeValue(forKey: "error_result")
            return .success(json)
        }
        let msg = (result["error_msg"] as? String) ?? code
        return .failure(.init(code: code, message: msg))
    }
}


import SwiftyTiger
final class ReceiptRecord<P: ProductIDRepresentable>: DBRecord {
    let productID: String
    let receipt: Data
    let tranID: String
    let originTranID: String
    
    init(_ productID: String, _ receipt: Data, tranID: String = "", originTranID: String = "") {
        self.productID = productID
        self.receipt = receipt
        self.tranID = tranID
        self.originTranID = originTranID
        super.init()
    }
    required public convenience init?(row: [String : Binding]) {
        guard let id = row["productID"] as? String,
              let receipt = row["receipt"] as? Data,
              let tranID = row["tranID"] as? String else { return nil }
        let ids = tranID.components(separatedBy: ",")
        var _tranID = tranID
        var _originTranID = ""
        if ids.count >= 2 {
            _tranID = ids[0]
            _originTranID = ids[1]
        }
        self.init(id, receipt, tranID: _tranID, originTranID: _originTranID)
    }
    
    override class var tableName: String {
        "receipts"
    }
    override class var extraColumns: [String] {
        ["productID text", "receipt blob", "tranID text"]
    }
    override var columnValues: KeyValuePairs<String, Binding?> {
        ["productID": productID,
         "receipt": receipt,
         "tranID": "\(tranID),\(originTranID)"]
    }
}
extension ReceiptRecord: JobHandleable {
    
    static func fetchBatchJobs() -> [ReceiptRecord] {
        guard let one = ReceiptRecord.db.oldest else { return [] }
        return [one]
    }
    static func doJobs(_ jobs: [ReceiptRecord], for worker: SwiftyTiger.Worker<ReceiptRecord>, completion: @escaping (SwiftyTiger.JobHandlResult) -> Void) {
        let record = jobs[0]
        let pid = record.productID
        
        var isIPay = true
        if let p = P(rawValue: pid), p.productType.isPurchase {
            isIPay = false
        }else {
            isIPay = true
        }
        let finished = { (res: Response) in
            switch res.result {
            case let .success(data):
                completion(.remove(data))
            case let .failure(error):
                if !isIPay,
                   let code = res.response?.statusCode,
                   code == 409 {
                    Utils.trace("Error 上传收据响应状态码为409,一般为支付凭证重复上传导致,强制删除此记录")
                    completion(.forceRemove(error))
                } else {
                    if worker.retryCount >= 2 {
                        completion(.forceRemove(error))
                    } else {
                        completion(.retryAfter(30, error))
                    }
                }
            }
        }
        
        let receipt = record.receipt.base64EncodedString()
        if isIPay {
            Utils.trace("ReceiptUpload 开始上传收据 商品ID:\(pid)")
            var originTranID = record.tranID
            if !record.originTranID.isEmpty {
                originTranID = record.originTranID
            }
            IPayliteService.verifySubscription.request(params: [
                "original_transaction_id": originTranID,
                "account_id": Tiger.uuid
            ], completion: finished)
        } else {
            guard !record.tranID.isEmpty else {
                completion(.remove("tranID empty"))
                return
            }
            Utils.trace("ReceiptUpload 开始上传收据 商品ID:\(pid) tran_id:\(record.tranID)")
            PaygatewayService.verificationProduct.request(params: [
                "tran_id": record.tranID,
                "receipt": receipt
            ], completion: finished)
        }
    }
    
    static func onFinishJobs(_ jobs: [ReceiptRecord], for worker: SwiftyTiger.Worker<ReceiptRecord>, result: SwiftyTiger.JobHandlResult) {
        guard let f = Tiger.logWay?.Func else { return }
        let desc = jobs[0].productID
        switch result {
        case .remove(let data):
            let res = Tiger.okJsonString(data, "success")
            f("[IAP] ReceiptUpload 收据上传成功 \(res) 商品id:\(desc)")
        case .forceRemove(let error):
            f("[IAP] ReceiptUpload 收据上传失败\(error) 失败\(worker.retryCount + 1)次将移除 商品id:\(desc)")
        case .retry: break
        case let .retryAfter(delay, error):
            f("[IAP] ReceiptUpload 收据上传失败\(error) 重试次数\(worker.retryCount + 1) \(delay)s后重试 商品id:\(desc)")
        }
    }
}
