//
//  IAP.swift
//  VideoCutter
//
//  Created by 李阳 on 2021/8/2.
//  Copyright © 2021 gomo. All rights reserved.
//

import Foundation
import SwiftyIAP
internal import StoreKit
import SwifterKnife

extension iTunesConfig: Choosable {
    static var distributed: iTunesConfig {
        .production("170cd5f337464ddb8a2efd5b3f0e5f4f")
    }
}
extension IPayliteConfig: Choosable {
    static var distributed: IPayliteConfig {
        .init(domain: "https://ipaylite.airygallery.com",
              clientID: "l9C0JhGBae4JiLDVqw0zQO5z",
              signatureKey: "uVO2m2vizvVRSSKaYzzocypMCOFC7Ogi",
              desKey: "UnA0pK03fPI")
    }
}

typealias TIAP = SwiftyIAP<IAP.ProductID>

final class IAP {
    static var assumePurchased: Bool?
    static var assumeTrial: Bool?
    
    private static let handle = TIAP(itunesConfig: .target,
                                     ipayConfig: .target,
                                     paygatewayConfig: .development)
}

enum PurchaseResult {
    /// 普通内购, 恢复购买
    case purchased(item: ReceiptItem)
    /// 商品过期
    case expired(item: ReceiptItem)
    /// 取消支付
    case cancelled
    /// 支付失败
    case notPurchased
    /// 其他错误
    case error(error: Error)
}

extension IAP {
    static func product(for productId: ProductID) -> SKProduct? {
        handle.product(for: productId)
    }
    static func price(for productId: ProductID) -> String? {
        product(for: productId).flatMap { $0.localizedPrice }
    }
    static func zeroPrice(for productId: ProductID) -> String? {
        product(for: productId).flatMap { $0.localizedZeroPrice }
    }
    static func introductoryPrice(for productId: ProductID) -> String? {
        product(for: productId).flatMap { $0.introductoryLocalizedPrice }
    }
    static func rawPrice(for productId: ProductID) -> NSDecimalNumber? {
        product(for: productId).flatMap { $0.price }
    }
    // 折扣价
    static func rawIntroductoryPrice(for productId: ProductID) -> NSDecimalNumber? {
        product(for: productId).flatMap { $0.introductoryPrice?.price } ?? rawPrice(for: productId)
    }
    static func product(for rawProductId: String) -> SKProduct? {
        handle.product(for: rawProductId)
    }
    static func price(for rawProductId: String) -> String? {
        product(for: rawProductId).flatMap { $0.localizedPrice }
    }
    static func rawPrice(for rawProductId: String) -> NSDecimalNumber? {
        product(for: rawProductId).flatMap { $0.price }
    }
    
    static func ob(for productId: ProductID) -> String? {
        product(for: productId).flatMap { "\($0.price):\($0.currencyCode ?? "")" }
    }
    
    
    ///
    static func rawDayPrice(for productId: ProductID) -> Decimal {
        switch productId.period {
        case .weekly:
            return ((rawPrice(for: productId) as? Decimal) ?? 0.0) / 7.0
        case .monthly:
            return ((rawPrice(for: productId) as? Decimal) ?? 0.0) / 30.0
        case .yearly:
            return ((rawPrice(for: productId) as? Decimal) ?? 0.0) / 365.0
        }
    }
    
    static func rawWeekPrice(for productId: ProductID) -> Decimal {
        switch productId.period {
        case .weekly:
            return (rawPrice(for: productId) as? Decimal) ?? 0.0
        case .monthly, .yearly:
            return rawDayPrice(for: productId) * 7.0
        }
    }
    
    static func rawMonthPrice(for productId: ProductID) -> Decimal {
        switch productId.period {
        case .weekly:
            return rawDayPrice(for: productId) * 30.0
        case .monthly:
            return (rawPrice(for: productId) as? Decimal) ?? 0.0
        case .yearly:
            return ((rawPrice(for: productId) as? Decimal) ?? 0.0) / 12.0
        }
    }
    
    static func currencyCode(for productId: ProductID) -> String {
        guard let price = price(for: productId) else {
            return ""
        }
        let beginIdx = price.distance(from: price.startIndex, to: price.firstIndex {
            $0.isNumber
        } ?? price.startIndex)
        
        var code = price.nsString.substring(to: beginIdx)
        if !code.isEmpty {
            return code
        }
        code = product(for: productId)?.currencyCode ?? ""
        return code
    }
    
    
    static func weekPrice(for productId: ProductID) -> String? {
        switch productId.period {
        case .weekly:
            return price(for: productId)
        case .monthly, .yearly:
            let price = rawWeekPrice(for: productId)
            return String(format: "%@%.2f%", currencyCode(for: productId), NSDecimalNumber(decimal: price).floatValue)
        }
    }
    
    static func monthPrice(for productId: ProductID) -> String? {
        switch productId.period {
        case .weekly, .yearly:
            let price = rawMonthPrice(for: productId)
            return String(format: "%@%.2f%", currencyCode(for: productId), NSDecimalNumber(decimal: price).floatValue)
        case .monthly:
            return price(for: productId)
        }
    }
    
}

// MARK: - Interface
extension IAP {
    static var products: [String: SKProduct] {
        handle.products
    }
    
    static var isPurchased: Bool {
        if let purchase = Self.assumePurchased {
            return purchase
        }
//        if App.isCoding { return true }
        return handle.isSubscribed
    }
    
    /// 是否处在试用期
    static var isTrial: Bool {
        guard isPurchased else { return false }
//        if App.isDebug { return true }
        if let trial = Self.assumeTrial {
            return trial
        }
        return handle.isTrialPeriod
    }
    
    static var purchasedNoTrial: Bool {
        isPurchased && (!isTrial)
    }
    
    static var purchasedTrial: Bool {
        isPurchased && isTrial
    }
    
    static var canMakePayments: Bool {
        handle.canMakePayments
    }
    
    static func retrieveProducts(_ completion: ((Result<[String: SKProduct], SKError>) -> Void)? = nil) {
        handle.retrieveProducts { res, _ in
            completion?(res.map(\.products))
        }
    }
    
    static func purchaseProduct(with productId: String, completion: @escaping (PurchaseResult) -> Void) {
        handle.purchase(productId) { res, _ in
            switch res {
            case let .purchased(item, _):
                completion(.purchased(item: item))
            case let .expired(item, _):
                if let subItem = handle.subItem {
                    completion(.purchased(item: subItem))
                }else {
                    completion(.expired(item: item))
                }
            case .cancelled:
                completion(.cancelled)
            case let .failed(error, _):
                if let subItem = handle.subItem {
                    completion(.purchased(item: subItem))
                }else {
                    completion(.error(error: error))
                }
            case let .verify(error, _):
                completion(.error(error: error))
            case let .retriveProduct(error):
                completion(.error(error: error))
            default: completion(.notPurchased)
            }
        }
    }
    
    static func restorePurchases(_ completion: @escaping (PurchaseResult) -> Void) {
        handle.restore { res, _ in
            switch res {
            case let .restored(normal, expires, _):
                if let item = normal.first {
                    completion(.purchased(item: item))
                } else if let item = expires.first {
                    completion(.expired(item: item))
                } else {
                    completion(.notPurchased)
                }
            case .nothingToRestore:
                completion(.notPurchased)
            case let .request(error):
                completion(.error(error: error))
            case let .failed(error):
                completion(.error(error: error))
            }
        }
    }
}

extension IAP {
    enum ProductID: CaseIterable {
        case weekly
        case weeklyTrial
        case weeklyDiscount
        case yearly
    }
}
extension IAP.ProductID: ProductIDRepresentable {
    var productType: ProductType {
        .subscription
    }
    init?(rawValue: String) {
        self.init(rawValue)
    }
}
extension IAP.ProductID {
    init?(_ productId: String) {
        let target = Self.allCases.first {
            $0.representValue(isTestModel: true) == productId ||
            $0.representValue(isTestModel: false) == productId
        }
        if let id = target {
            self = id
        } else {
            return nil
        }
    }
    static func transform(_ productIds: [String]?) -> [IAP.ProductID]? {
        guard let ids = productIds else { return nil }
        return ids.compactMap(IAP.ProductID.init(_:))
    }
    static var allCasesSet: Set<String> {
        return Set(allCases.map { $0.rawValue })
    }
    var rawValue: String {
        return representValue(isTestModel: App.isDevelopment)
    }
    
    private func representValue(isTestModel: Bool) -> String {
        if isTestModel {
            switch self {
            case .weekly:
                return "bingo_test_weekly"
            case .weeklyTrial:
                return "bingo_test_weekly_trial"
            case .weeklyDiscount:
                return "bingo_test_weekly_discount"
            case .yearly:
                return "com.as.face.test.yearly"
            }
        } else {
            switch self {
            case .weekly:
                return "airygallery_weekly_14.99"
            case .weeklyTrial:
                return "airygallery_weekly_3dfree_14.99"
            case .weeklyDiscount:
                return "airygallery_weekly_0.99sale_14.99"
            case .yearly:
                return "airygallery_yearly_49.99"
            }
        }
    }
    
    
    enum Period {
        case weekly, monthly, yearly
         
        var rawValue: String {
            switch self {
            case .weekly:
                return "week".aglocal
            case .monthly:
                return "month".aglocal
            case .yearly:
                return "year".aglocal
            }
        }
        var unit: String {
            switch self {
            case .weekly:
                return "Weekly".aglocal
            case .monthly:
                return "Monthly".aglocal
            case .yearly:
                return "Yearly".aglocal
            }
        }
    }
    var period: Period {
        switch self {
        case .weekly, .weeklyTrial, .weeklyDiscount:
            return .weekly
        case .yearly:
            return .yearly
        }
    }
    var isTrial: Bool {
        switch self {
        case .weeklyTrial:
            return true
        default:
            return false
        }
    }
}


extension Array where Element == IAP.ProductID {
    func first(for period: IAP.ProductID.Period) -> Element? {
        first { $0.period == period }
    }
    var containsTrial: Bool {
        first { $0.isTrial } != nil
    }
}

