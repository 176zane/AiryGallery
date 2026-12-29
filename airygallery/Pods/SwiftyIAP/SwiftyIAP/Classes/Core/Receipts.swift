//
//  Receipts.swift
//  SwiftyIAP
//
//  Created by 李阳 on 2024/5/6.
//

import Foundation

/*
 https://www.jianshu.com/p/6de8ca03d0f5
 
 经验实际验证得到以下结果：
 in_app 与 latest_receipt_info
 查看验证接口时发现，这两个字段的数值几乎相同，不过有几点需要注意：
 
 1、自动续订订阅类型，在到期后会再生成一条购买记录，这条记录会出现在last_receipt_info里，但不会出现在in_app里
 2、自动续订订阅类型可以配置试用，试用记录只有在latest_receipt_info里，is_trial_period字段才是true
 3、消耗型购买记录未出现在latest_receipt_info，需要检查in_app来确保校验正确
 4、消耗型产品是无法查看到取消购买或者退款状态
 5、当订单信息中有 Cancellation Date 字段说明该订单被取消，不管该订阅的过期日期是什么，该订单都可以设为无效订单未进行扣款成功或者发起了退款
 6、因为自动订阅可能重视的就是到期时间，所以应该关注的是“ expires_date”、“ expires_date_ms”、“ expires_date_pst”这三个字段，expires_date表示过期时间，expires_date_ms 表示过期时间毫秒数值，expires_date_pst表示的是太平洋时间
 7、由于 expires_date 表示的是美国时间，所以一般都采用expires_date_ms数值来进行验证有效期
 8、判断是否有自动续费产品，推荐循环 latest_receipt_info订单列表判断是否有大于当前时间日期，同时判断是否有 Cancellation Date 字段；
 9、transaction.originalTransaction是 一组自动续订类型，购买过，里面originalTransactionId会一样。然后transaction.originalTransaction.transactionIdentifier这个会多单，每一单对应的就是用户的购买记录。周期到期，一般就expires_date时间到期，拿receipt去苹果服务端验证，用户是否续订了。
 
 https://www.jianshu.com/p/9531a85ba165
 iOS 的 App 内购类型有四种：
 消耗型商品：只可使用一次的产品，使用之后即失效，必须再次购买。
 示例：钓鱼 App 中的鱼食。
 非消耗型商品：只需购买一次，不会过期或随着使用而减少的产品。
 示例：游戏 App 的赛道。
 自动续期订阅：允许用户在固定时间段内购买动态内容的产品。除非用户选择取消，否则此类订阅会自动续期。
 示例：每月订阅提供流媒体服务的 App。
 非续期订阅：允许用户购买有时限性服务的产品。此 App 内购买项目的内容可以是静态的。此类订阅不会自动续期。
 示例：为期一年的已归档文章目录订阅。
 
 
 https://www.jianshu.com/p/aba2edbb7871
 
 https://www.jianshu.com/p/abd2ba4deb54
 
 https://www.jianshu.com/p/0a0006e74d28
 
 https://leomobiledeveloper.blog.csdn.net/article/details/89441828
 */


extension Date {
    init?(millisecondsSince1970: String) {
        guard let millisecondsNumber = Double(millisecondsSince1970) else {
            return nil
        }
        self = Date(timeIntervalSince1970: millisecondsNumber / 1000)
    }
}
import SwiftyTiger
public final class ReceiptItem: Codable {
    
    /// The product identifier of the item that was purchased. This value corresponds to the `productIdentifier` property of the `SKPayment` object stored in the transaction’s payment property.
    public var productId: String
    
    /// The number of items purchased. This value corresponds to the `quantity` property of the `SKPayment` object stored in the transaction’s payment property.
    public var quantity: Int
    
    /// The transaction identifier of the item that was purchased. This value corresponds to the transaction’s `transactionIdentifier` property.
    public var transactionId: String
    
    /// For a transaction that restores a previous transaction, the transaction identifier of the original transaction.
    ///
    /// Otherwise, identical to the transaction identifier. This value corresponds to the original transaction’s `transactionIdentifier` property. All receipts in a chain of renewals for an auto-renewable subscription have the same value for this field.
    public var originalTransactionId: String
    
    /// The date and time that the item was purchased. This value corresponds to the transaction’s `transactionDate` property.
    public var purchaseDate: Date
    
    /// For a transaction that restores a previous transaction, the date of the original transaction. This value corresponds to the original transaction’s `transactionDate` property. In an auto-renewable subscription receipt, this indicates the beginning of the subscription period, even if the subscription has been renewed.
    public var originalPurchaseDate: Date
    
    /// The expiration date for the subscription, expressed as the number of milliseconds since January 1, 1970, 00:00:00 GMT. This key is **only** present for **auto-renewable** subscription receipts.
    public var subscriptionExpirationDate: Date?
    
    /// For a transaction that was canceled by Apple customer support, the time and date of the cancellation.
    ///
    /// Treat a canceled receipt the same as if no purchase had ever been made.
    public var cancellationDate: Date?
    
    /// Indicates whether or not the subscription item is currently within a given trial period.
    public var isTrialPeriod: Bool
    
    public var requestDate: Date
    
    public init?(receiptInfo: ReceiptInfo, requestDate: Date) {
        guard
            let productId = receiptInfo["product_id"] as? String,
            let quantityString = receiptInfo["quantity"] as? String,
            let quantity = Int(quantityString),
            let transactionId = receiptInfo["transaction_id"] as? String,
            let originalTransactionId = receiptInfo["original_transaction_id"] as? String,
            let purchaseDate = ReceiptItem.parseDate(from: receiptInfo, key: "purchase_date_ms"),
            let originalPurchaseDate = ReceiptItem.parseDate(from: receiptInfo, key: "original_purchase_date_ms")
        else {
            Utils.trace("Warning could not parse receipt item: \(receiptInfo). Skipping...")
            return nil
        }
        self.productId = productId
        self.quantity = quantity
        self.transactionId = transactionId
        self.originalTransactionId = originalTransactionId
        self.purchaseDate = purchaseDate
        self.originalPurchaseDate = originalPurchaseDate
        self.subscriptionExpirationDate = ReceiptItem.parseDate(from: receiptInfo, key: "expires_date_ms")
        self.cancellationDate = ReceiptItem.parseDate(from: receiptInfo, key: "cancellation_date_ms")
        if let isTrialPeriod = receiptInfo["is_trial_period"] as? String {
            self.isTrialPeriod = Bool(isTrialPeriod) ?? false
        } else {
            self.isTrialPeriod = false
        }
        self.requestDate = requestDate
    }
    
    public init(oldSDKSubItem: SubscriptionItem) {
        self.productId = oldSDKSubItem.productId
        self.quantity = 1
        self.transactionId = oldSDKSubItem.transactionId
        self.originalTransactionId = oldSDKSubItem.originalTransactionId ?? ""
        self.purchaseDate = oldSDKSubItem.purchaseDate
        self.originalPurchaseDate = oldSDKSubItem.originalPurchaseDate ?? Date()
        self.subscriptionExpirationDate = oldSDKSubItem.expirationDate
        self.cancellationDate = Date()
        self.isTrialPeriod = oldSDKSubItem.isTrialPeriod
        self.requestDate = oldSDKSubItem.requestDate
    }
    
    private static func parseDate(from receiptInfo: ReceiptInfo, key: String) -> Date? {
        guard let msString = receiptInfo[key] as? String else {
            return nil
        }
        return Date(millisecondsSince1970: msString)
    }
    var subscriptionInfo: (desc: String, isSubscribed: Bool, validInterval: Int?) {
        let id = "id:\(productId)"
        guard let expiryDate = subscriptionExpirationDate else {
            return (id + ", no expiryDate", false, nil)
        }
        let dates = { (date: Date) -> String in
            Tiger.chineseDateTime(of: date)
        }
        let expirs = id + ", expryDate:\(dates(expiryDate))"
        let now = Date()
        let maxDate = max(requestDate, now)
        // 用验单时间做校验，只是为了保证 app 在重新冷启动前会员状态保持不变
        let isValid = expiryDate > requestDate
        let interval = Int(expiryDate.timeIntervalSince1970 - maxDate.timeIntervalSince1970)
        if isValid {
            return (expirs + ", valid in \(interval)s", true, interval)
        }
        return (expirs + ", requestDate:\(dates(requestDate))" + ", now:\(dates(now)), expired \(abs(interval))s", false, interval)
    }
}

/// Result for Consumable and NonConsumable
public enum VerifyPurchaseResult {
    case purchased(_ items: [ReceiptItem])
    case notPurchased
}

/// Verify subscription result
public enum VerifySubscriptionResult {
    case purchased(_ normal: [ReceiptItem], _ expires: [ReceiptItem])
    case notPurchased
}

public enum VerifyMixedResult {
    case purchased(_ normal: [ReceiptItem],
                   _ expires: [ReceiptItem],
                   _ purchases: [ReceiptItem])
    case notPurchased
}

enum Receipts {
    
    static func verifyMixed(_ purchaseIDs: Set<String>, _ renewableIDs: Set<String>, in receipt: ReceiptInfo) -> VerifyMixedResult {
        let pRes = verifyPurchase(productIds: purchaseIDs, inReceipt: receipt)
        let rRes = verifyAutoRenewable(productIds: renewableIDs, inReceipt: receipt)
        switch (pRes, rRes) {
        case let (.purchased(items), .purchased(normal, expires)):
            return .purchased(normal, expires, items)
        case let (.purchased(items), .notPurchased):
            return .purchased([], [], items)
        case let (.notPurchased, .purchased(normal, expires)):
            return .purchased(normal, expires, [])
        case (.notPurchased, .notPurchased):
            return .notPurchased
        }
    }
    
    /**
     *  Verify the purchase of a Consumable or NonConsumable product in a receipt
     *  - Parameter productId: the product id of the purchase to verify
     *  - Parameter inReceipt: the receipt to use for looking up the purchase
     *  - return: either notPurchased or purchased
     */
    static func verifyPurchase(
        productIds: Set<String>,
        inReceipt receipt: ReceiptInfo
    ) -> VerifyPurchaseResult {
        if productIds.isEmpty {
            return .notPurchased
        }
        // Get receipts info for the product
        guard let receipts = getInAppReceipts(receipt: receipt), !receipts.isEmpty else {
            return .notPurchased
        }
        let requestDate = getRequestDate(in: receipt) ?? Date()
        var ids: Set<String> = []
        let items = receipts.compactMap { receipt -> ReceiptItem? in
            guard let _productId = receipt["product_id"] as? String,
                  !_productId.isEmpty else { return nil }
            guard productIds.contains(_productId) else { return nil }
            if ids.contains(_productId) { return nil }
            
            guard receipt["cancellation_date"] == nil else { return nil }
            ids.insert(_productId)
            
            return ReceiptItem(receiptInfo: receipt, requestDate: requestDate)
        }
        if items.isEmpty {
            return .notPurchased
        }
        return .purchased(items)
    }
    
    static func verifyAutoRenewable(productIds: Set<String>,
                                    inReceipt receipt: ReceiptInfo) -> VerifySubscriptionResult {
        if productIds.isEmpty { return .notPurchased }
        guard let receipts = receipt["latest_receipt_info"] as? [ReceiptInfo], !receipts.isEmpty else {
            return .notPurchased
        }
        let receiptsInfo = filterReceiptsInfo(receipts: receipts, withProductIds: productIds)
        let nonCancelledReceiptsInfo = receiptsInfo.filter { receipt in receipt["cancellation_date"] == nil }
        if nonCancelledReceiptsInfo.isEmpty {
            return .notPurchased
        }
        
        let requestDate = getRequestDate(in: receipt) ?? Date()
        
        let receiptPairs = nonCancelledReceiptsInfo.compactMap { info -> (Date, ReceiptItem)? in
            guard let item = ReceiptItem(receiptInfo: info, requestDate: requestDate),
                  let expiryDate = item.subscriptionExpirationDate else {
                return nil
            }
            return (expiryDate, item)
        }
        return verifySubscription(of: receiptPairs, requestDate: requestDate)
    }
    
    static func verifyNonRenweing(
        validDuration duration: TimeInterval,
        productIds: Set<String>,
        inReceipt receipt: ReceiptInfo
    ) -> VerifySubscriptionResult {
        if productIds.isEmpty { return .notPurchased }
        
        let receipts = getInAppReceipts(receipt: receipt)
        let receiptsInfo = filterReceiptsInfo(receipts: receipts, withProductIds: productIds)
        let nonCancelledReceiptsInfo = receiptsInfo.filter { receipt in receipt["cancellation_date"] == nil }
        if nonCancelledReceiptsInfo.isEmpty {
            return .notPurchased
        }
        
        let requestDate = getRequestDate(in: receipt) ?? Date()
        
        let receiptPairs = nonCancelledReceiptsInfo.compactMap { info -> (Date, ReceiptItem)? in
            guard let item = ReceiptItem(receiptInfo: info, requestDate: requestDate) else {
                return nil
            }
            let expiryDate = Date(timeIntervalSince1970: item.originalPurchaseDate.timeIntervalSince1970 + duration)
            return (expiryDate, item)
        }
        return verifySubscription(of: receiptPairs, requestDate: requestDate)
    }
    private static func verifySubscription(of pairs: [(Date, ReceiptItem)], requestDate: Date) -> VerifySubscriptionResult {
        guard !pairs.isEmpty else { return .notPurchased }
        let sortedPairs = pairs.sorted { a, b in
            return a.0 > b.0
        }
        var ids: Set<String> = []
        var normals: [ReceiptItem] = []
        var expires: [ReceiptItem] = []
        for (date, item) in sortedPairs {
            if ids.contains(item.productId) { continue }
            ids.insert(item.productId)
            if date > requestDate {
                normals.append(item)
            } else {
                expires.append(item)
            }
        }
        return .purchased(normals, expires)
    }
    
    private static func getInAppReceipts(receipt: ReceiptInfo) -> [ReceiptInfo]? {
        let appReceipt = receipt["receipt"] as? ReceiptInfo
        return appReceipt?["in_app"] as? [ReceiptInfo]
    }
    
    private static func getRequestDate(in receipt: ReceiptInfo) -> Date? {
        
        guard let receiptInfo = receipt["receipt"] as? ReceiptInfo,
              let requestDateString = receiptInfo["request_date_ms"] as? String else {
            return nil
        }
        return Date(millisecondsSince1970: requestDateString)
    }
    /**
     *  Get all the receipts info for a specific product
     *  - Parameter receipts: the receipts array to grab info from
     *  - Parameter productId: the product id
     */
    private static func filterReceiptsInfo(receipts: [ReceiptInfo]?, withProductIds productIds: Set<String>) -> [ReceiptInfo] {
        
        guard let receipts = receipts else { return [] }
        
        // Filter receipts with matching product ids
        let matches = receipts.filter { (receipt) -> Bool in
            if let productId = receipt["product_id"] as? String {
                return productIds.contains(productId)
            }
            return false
        }
        
        return matches
    }
}


// MARK: - 旧 SDK 缓存的订阅项，新版本 SDK 无需关注这个
public struct SubscriptionItem: Codable {
    /// 商品ID
    public var productId: String
    /// 交易ID
    public var transactionId: String
    /// 交易时间
    public var purchaseDate: Date
    /// 初始交易ID, 可用来判断是否是自动续费交易
    public var originalTransactionId: String?
    /// 初始交易时间
    public var originalPurchaseDate: Date?
    /// 订阅失效时间
    public var expirationDate: Date?
    /// 收据请求时间
    public var requestDate: Date
    /// 是否在试用阶段
    public var isTrialPeriod: Bool
    /// 是否是续订订单
    public var isRenewal: Bool {
        return originalTransactionId != nil
    }
    
    public init(productId: String,
                transactionId: String,
                originalTransactionId: String?,
                purchaseDate: Date,
                originalPurchaseDate: Date?,
                expirationDate: Date?,
                isTrialPeriod: Bool,
                requestDate: Date) {
        self.productId = productId
        self.transactionId = transactionId
        self.originalTransactionId = originalTransactionId
        self.purchaseDate = purchaseDate
        self.originalPurchaseDate = originalPurchaseDate
        self.expirationDate = expirationDate
        self.isTrialPeriod = isTrialPeriod
        self.requestDate = requestDate
    }
    
    init(item: ReceiptItem, requestDate: Date) {
        self.productId = item.productId
        self.transactionId = item.transactionId
        self.originalTransactionId = item.originalTransactionId
        self.purchaseDate = item.purchaseDate
        self.originalPurchaseDate = item.originalPurchaseDate
        self.expirationDate = item.subscriptionExpirationDate
        self.isTrialPeriod = item.isTrialPeriod
        self.requestDate = requestDate
    }
}
