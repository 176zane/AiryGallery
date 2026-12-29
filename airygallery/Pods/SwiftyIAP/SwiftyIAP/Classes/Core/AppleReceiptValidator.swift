//
//  AppleReceiptValidator.swift
//  SwiftyIAP
//
//  Created by 李阳 on 2024/4/30.
//

import Foundation
import SwiftyTiger
import SwiftyNetwork
import StoreKit

public typealias ReceiptInfo = [String: Any]

enum ReceiptStatus: Int {
    /// Not decodable status
    case unknown = -2
    /// The App Store could not read the JSON object you provided.
    case jsonNotReadable = 21000
    /// The data in the receipt-data property was malformed or missing.
    case malformedOrMissingData = 21002
    /// The receipt could not be authenticated.
    case receiptCouldNotBeAuthenticated = 21003
    /// The shared secret you provided does not match the shared secret on file for your account.
    case secretNotMatching = 21004
    /// The receipt server is not currently available.
    case receiptServerUnavailable = 21005
    /// This receipt is valid but the subscription has expired. When this status code is returned to your server, the receipt data is also decoded and returned as part of the response.
    case subscriptionExpired = 21006
    
    ///  This receipt is from the test environment, but it was sent to the production environment for verification. Send it to the test environment instead.
    //    case testReceipt = 21007
    /// This receipt is from the production environment, but it was sent to the test environment for verification. Send it to the production environment instead.
    //    case productionEnvironment = 21008
}


public enum iTunesConfig {
    case production(_ secret: String)
    case sandbox(_ secret: String)
    
    public static var development: iTunesConfig {
        .sandbox("e12db2977f1a41e2a4b33b3512eb727e")
    }
}


enum iTunesService: ServiceType {
    case production
    case sandbox
    
    var domain: String {
        switch self {
        case .sandbox:
            return "https://sandbox.itunes.apple.com/"
        case .production:
            return "https://buy.itunes.apple.com/"
        }
    }
    var path: String { "verifyReceipt" }
    
    var tag: String? { "[Apple]" }
    var logOptions: LogOptions {
        []
    }
}

final class AppleReceiptValidator {
    var service: iTunesService
    var secret: String?
    
    init(service: iTunesService, secret: String? = nil) {
        self.service = service
        self.secret = secret
    }
    init(config: iTunesConfig) {
        switch config {
        case .production(let secret):
            self.service = .production
            self.secret = secret
        case .sandbox(let secret):
            self.service = .sandbox
            self.secret = secret
        }
    }
}



extension AppleReceiptValidator { 
    
    var localReceiptData: Data? {
        guard let url = Bundle.main.appStoreReceiptURL,
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return data
    }
    enum Result {
        case success(ReceiptInfo)
        case noReceiptData
        case failed(_ error: Swift.Error)
    }
    func validate(forceRefresh: Bool = false,
                  receiptData: @escaping (Data) -> Void,
                  completion: @escaping (Result) -> Void) {
        if let data = localReceiptData, !forceRefresh {
            receiptData(data)
            _validate(receiptData: data, completion: completion)
        } else {
            let req = ReceiptRefreshRequest()
            req.start { [weak self] result in
                let _ = req // 强引用，防止被释放
                guard let this = self else { return }
                switch result {
                case .success:
                    guard let data = this.localReceiptData else {
                        completion(.noReceiptData)
                        return
                    }
                    this._validate(receiptData: data, completion: completion)
                case let .failed(error):
                    completion(.failed(error))
                }
            }
        }
    }
    private func _validate(receiptData data: Data,
                           completion: @escaping (Result) -> Void) {
        var param: [String: Any] = ["receipt-data": data.base64EncodedString()]
        if let password = secret {
            param["password"] = password
        }
        service.request(params: param) { [weak self] res in
            guard let this = self else { return }
            switch res.result {
            case .failure(let error):
                completion(.failed(error))
            case let .success(info):
                guard let status = info["status"] as? Int else {
                    completion(.failed(Tiger.urlError("response data format is invalid when verify receipt from apple")))
                    return
                }
                if status == 21007 {
                    this.service = .sandbox
                    this._validate(receiptData: data, completion: completion)
                } else if status == 21008 {
                    this.service = .production
                    this._validate(receiptData: data, completion: completion)
                } else if status == 0 {
                    completion(.success(info))
                } else {
                    completion(.failed(Tiger.urlError("receipt data status \(status) invalid")))
                }
            }
        }
    }
}


fileprivate final class ReceiptRefreshRequest: NSObject {
    enum Result {
        case success
        case failed(_ error: Swift.Error)
    }
    private let request: SKReceiptRefreshRequest
    private var completion: ((Result) -> Void)?
    
    override init() {
        request = SKReceiptRefreshRequest()
        super.init()
        request.delegate = self
    }
    func start(completion: @escaping (Result) -> Void) {
        let now = CACurrentMediaTime()
        self.completion = { res in
            let cost = CACurrentMediaTime() - now
            Utils.trace("[RefreshReceipt] cost time \(cost)")
            completion(res)
        }
        request.start()
    }
}

extension ReceiptRefreshRequest: SKRequestDelegate {
    func requestDidFinish(_ request: SKRequest) {
        performCallback(.success)
    }
    func request(_ request: SKRequest, didFailWithError error: Error) {
        performCallback(.failed(error))
    }
    private func performCallback(_ result: Result) {
        DispatchQueue.main.async {
            let closure = self.completion
            self.completion = nil
            closure?(result)
        }
    }
}
