//
//  Utils.swift
//  SwiftyIAP
//
//  Created by 李阳 on 2024/4/28.
//

import Foundation
import SwiftyTiger

enum Utils {
    static func trace(_ content: @autoclosure () -> String) {
        guard let f = Tiger.logWay?.Func else { return }
        f("[IAP] \(content())")
    }
}

import StoreKit
extension Utils {
     
    static var notAllowError: SKError {
        return skError(.paymentNotAllowed, reason: "this device is not allowed to make the payment")
    }
    static func unknown(_ reason: String?) -> SKError {
        return skError(.unknown, reason: reason ?? "Unknown error")
    }
    static func cast(_ error: Swift.Error?) -> SKError {
        if let err = error as? SKError { return err }
        return skError(.unknown, reason: "Unknown error")
    }
    
    private static func skError(_ code: SKError.Code, reason: String) -> SKError {
        SKError(code, userInfo: [NSLocalizedDescriptionKey: reason])
    }
}


public extension SKProduct {
    func localizedPrice(from price: NSNumber) -> String? {
        return priceFormatter.string(from: price)
    }
    var localizedPrice: String? {
        return localizedPrice(from: price)
    }
    var currencyCode: String? {
        priceLocale.currencyCode
    }
    var localizedCurrency: String? {
        currencyCode.flatMap {
            priceLocale.localizedString(forCurrencyCode: $0)
        }
    }
     
    private var priceFormatter: NumberFormatter {
        let formatter = NumberFormatter()
        formatter.locale = priceLocale
        formatter.numberStyle = .currency
//        formatter.formatterBehavior = .behavior10_4
        return formatter
    }
}


@available(iOS 11.2, *)
public extension SKProductDiscount {
    var localizedPrice: String? {
        return priceFormatter.string(from: price)
    }
    
    private var priceFormatter: NumberFormatter {
        let formatter = NumberFormatter()
        formatter.locale = priceLocale
        formatter.numberStyle = .currency
        return formatter
    }
}

