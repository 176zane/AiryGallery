//
//  SwiftyIAP.swift
//  SwiftyIAP
//
//  Created by 李阳 on 2024/4/28.
//

import StoreKit
import SwiftyTiger

fileprivate enum EventType: String {
    case local = "Local"
    case pending = "Pending"
    case purchase = "Purchase"
    case restore = "Restore"
}

/// 商品类型
public enum ProductType {
    /// 消耗型
    case consume
    /// 非消耗型
    case nonConsume
    /// 订阅-自动续期型
    case subscription
    
    var isPurchase: Bool {
        switch self {
        case .consume, .nonConsume: return true
        case .subscription: return false
        }
    }
    
    var tranPurpose: String {
        switch self {
        case .consume: return "VCOIN_RECHARGE"
        case .nonConsume: return "PRODUCT_PURCHASE"
        case .subscription: return "PRODUCT_SUBSCRIPTION"
        }
    }
}

fileprivate enum _ValidateResult {
    case success(_ normal: [ReceiptItem],
                 _ expires: [ReceiptItem],
                 _ purchases: [ReceiptItem])
    // 可能是生成预支付订单接口出错/或者苹果验证出错
    case request(_ error: Swift.Error)
    case failed(_ error: SKError)
}


public typealias PurchaseInfo = (transaction: SKPaymentTransaction, product: SKProduct)
public enum PurchasePhase: CustomStringConvertible {
    /// 获取到预支付订单接口生成的交易订单号
    case generateTranID(_ tranID: String, _ product: SKProduct)
    /// 交易状态变为purchasing
    case purchasing(_ info: PurchaseInfo)
    /// 弹出系统弹窗,可能有多次，index表示弹出次数
    case willPresentSheet(_ index: Int, _ info: PurchaseInfo)
    /// 关闭系统弹窗,可能有多次，index表示弹出次数
    case didDismissSheet(_ index: Int, _ info: PurchaseInfo)
    /// 交易状态变为purchased
    case purchased(_ info: PurchaseInfo)
    /// 购买失败
    case failed(_ error: SKError, _ info: PurchaseInfo)
    
    public var isFirstPresentSheet: Bool {
        if case let .willPresentSheet(idx, _) = self, idx == 0 {
            return true
        }
        return false
    }
    
    public var description: String {
        switch self {
        case let .generateTranID(id, _):
            return "generateTranID \(id)"
        case .purchasing: return "purchasing"
        case let .willPresentSheet(idx, _):
            return "willPresentSheet\(idx)"
        case let .didDismissSheet(idx, _):
            return "didDismissSheet\(idx)"
        case .purchased: return "purchased"
        case let .failed(error, _):
            return "failed\(error.localizedDescription)"
        }
    }
}

public typealias PurchasePhaseClosure = (_ phase: PurchasePhase) -> Void
/// $3参数为耗时
public typealias PurchasePhaseDetailClosure = (_ phase: PurchasePhase, _ cost: Double) -> Void


public enum PurchaseResult {
    /// 商品id无效
    case invalidProductID(_ id: String)
    /// 获取商品时出错
    case retriveProduct(_ error: SKError)
    /// 可能是生成预支付订单接口出错
    case request(_ error: Swift.Error, _ product: SKProduct)
    /// 购买成功
    case purchased(_ item: ReceiptItem, _ info: PurchaseInfo)
    /// 过期
    case expired(_ item: ReceiptItem, _ info: PurchaseInfo)
    /// 取消购买
    case cancelled(_ info: PurchaseInfo)
    // 苹果验证出错
    case verify(_ error: Swift.Error, _ info: PurchaseInfo)
    /// storekit内部错误
    case failed(_ error: SKError, _ info: PurchaseInfo)
}

public typealias PurchaseCompletionClosure = (_ result: PurchaseResult) -> Void
public typealias PurchaseCompletionDetailClosure = (_ result: PurchaseResult,
                                                    _ cost: Double) -> Void
public enum RestoreResult {
    
    /// 恢复购买成功
    /// - Parameters:
    ///   - normal: 恢复购买成功的订阅类商品
    ///   - expires: 过期订阅类商品
    ///   - purchases: 恢复购买成功的购买(即消耗及非消耗)型商品
    case restored(_ normal: [ReceiptItem],
                  _ expires: [ReceiptItem],
                  _ purchases: [ReceiptItem])
    case nothingToRestore
    // 可能是生成预支付订单接口出错/或者苹果验证出错
    case request(_ error: Swift.Error)
    case failed(_ error: SKError)
}

public typealias QueryProductsResult = Result<(products: [String: SKProduct], invalidProductIDs: [String]), SKError>
public typealias PaymentConfigClosure = (SKMutablePayment, SKProduct) -> Void

public protocol ProductIDRepresentable: Hashable, RawRepresentable, CaseIterable where RawValue == String, AllCases == [Self] {
    
    var productType: ProductType { get }
    
    /// 是否是试用，这个是上传统计所要求实现的
    var isTrial: Bool { get }
}
extension ProductIDRepresentable {
    var isPurchase: Bool { productType.isPurchase }
}
public protocol PurchasableUnit: AnyObject {
    associatedtype ProductID: ProductIDRepresentable
    
    var purchasingProductID: ProductID { get }
    
    /// 即将购买时回调
    /// - Parameter product: 即将购买的商品
    func willPurchaseProduct(_ product: SKProduct)
    
    /// 购买商品阶段发生变化时回调
    /// - Parameters:
    ///   - phase: 阶段
    ///   - costTime: 从开始购买起所消耗的时间
    func purchasePhaseDidChangeTo(_ phase: PurchasePhase,
                                  costTime: Double)
    
    /// 购买结束的回调
    /// - Parameters:
    ///   - result: 购买结果
    ///   - info: 购买详情
    ///   - costTime: 从开始购买起所消耗的时间
    func purchaseFinish(with result: PurchaseResult, costTime: Double)
    
    /// 购买成功的回调
    /// - Parameters:
    ///   - receipt: 收据明细
    ///   - info: 购买详情
    ///   - costTime: 从开始购买起所消耗的时间
    func purchaseSuccess(with receipt: ReceiptItem, info: PurchaseInfo, costTime: Double)
}
public extension PurchasableUnit {
    func willPurchaseProduct(_ product: SKProduct) { }
    func purchasePhaseDidChangeTo(_ phase: PurchasePhase,
                                  costTime: Double) { }
    func purchaseFinish(with result: PurchaseResult, costTime: Double) { }
    
    func purchaseSuccess(with receipt: ReceiptItem, info: PurchaseInfo, costTime: Double) { }
}


public final class SwiftyIAP<P: ProductIDRepresentable> {
    
    private let queryController = ProductsInfoController()
    private let paymentController = PaymentQueueController()
    private let receiptManager = Worker<ReceiptRecord<P>>()
    private let appleValidator: AppleReceiptValidator
    
    private let allProductIDs: Set<String>
    
    private var subscriptionItem: ReceiptItem?
    public var subItem: ReceiptItem? {
        subscriptionItem
    }
    
    private var pendingRenewInfo: ReceiptInfo?
    public var pendingInfo: ReceiptInfo? {
        pendingRenewInfo
    }
    
    /// 便于外界修改accountId
    public var paygatewayConfig: PaygatewayConfig {
        get { ServiceConfig.paygatewayConfig }
        set {
            ServiceConfig.paygatewayConfig = newValue
        }
    }
    /// 初始化
    /// - Parameters:
    ///   - itunesConfig: 苹果校验配置
    ///   - ipayConfig: 订阅服务接口配置
    ///   - paygatewayConfig: 支付网关接口配置
    public init(itunesConfig: iTunesConfig,
                ipayConfig: IPayliteConfig,
                paygatewayConfig: PaygatewayConfig)  {
        appleValidator = AppleReceiptValidator(config: itunesConfig)
        
        ServiceConfig.ipayConfig = ipayConfig
        ServiceConfig.paygatewayConfig = paygatewayConfig
        
        let allCases = P.allCases
        self.allProductIDs = Set(allCases.map(\.rawValue))
        
        syncOldSDKSubscribeStatusIfNeeded()
        
        subscriptionItem = cachedSubsciptionItem
        pendingRenewInfo = cachedPendingRenewInfo
        paymentController.delegate = self
        
        Tiger.doOnNetworkReachable {
            self.launch()
        }
    }
    
    /// 同步旧订阅库的订阅状态
    private var OldSDKIapSubRecordKey: String { "iap.subitem.key" }
    private func syncOldSDKSubscribeStatusIfNeeded() {
        guard let data = UserDefaults.standard.data(forKey: OldSDKIapSubRecordKey),
              let oldSDKSubItem = try? JSONDecoder().decode(SubscriptionItem.self, from: data) else {
            return
        }
        let newSDKSubItem = ReceiptItem(oldSDKSubItem: oldSDKSubItem)
        cachedSubsciptionItem = newSDKSubItem
        // 同步完后清空
        UserDefaults.standard.removeObject(forKey: OldSDKIapSubRecordKey)
    }
}


extension SwiftyIAP {
    /// 清除订阅信息
    public func clear() {
        cachedSubsciptionItem = nil
        cachedPendingRenewInfo = nil
    }
    public var canMakePayments: Bool {
        SKPaymentQueue.canMakePayments()
    }
    /// 是否订阅
    public var isSubscribed: Bool {
        _isSubscribed()
    }
    /// 便于看日志排查问题
    public var isSubscribedWithLog: Bool {
        _isSubscribed(loged: true)
    }
    
    /// 是否试用
    public var isTrialPeriod: Bool {
        _isTrialPeriod()
    }
    /// 便于看日志排查问题
    public var isTrialPeriodWithLog: Bool {
        _isTrialPeriod(loged: true)
    }
    
    /// 请在有网的情况下调用此方法
    private func launch(_ completion: ((Bool) -> Void)? = nil) {
        retrieveProducts(allProductIDs) { result, _ in
            let isSuccess: Bool
            if case .success = result { isSuccess = true }
            else { isSuccess = false }
            completion?(isSuccess)
        }
        if let item = subscriptionItem {
            let info = item.subscriptionInfo
            
            var log = info.0
            let need: Bool
            if let interval = info.2, interval > 0 {
                need = interval < 24 * 60 * 60
                if need { log += "，有效时长不足超过一天，校验本地订单" }
                else { log += "，有效时长超过一天，不再校验本地订单" }
            } else { need = true; log += "，校验本地订单" }
            Utils.trace("[Local] 本地订阅订单状态\(log)")
            if need {
                _validate([], .local) { _ in }
            }
        } else if Tiger.isFirstLaunch {
            if localReceiptData == nil {
                Utils.trace("[Local] 无本地订阅订单，无本地收据，首次启动校验本地订单")
                _validate([], .local) { _ in }
            }
        }
        receiptManager.awake()
    }
}

// MARK: - Retrive Products
extension SwiftyIAP {
    public var products: [String: SKProduct] {
        queryController.products
    }
    public func product(for id: String) -> SKProduct? {
        queryController.products[id]
    }
    public func product(for id: P) -> SKProduct? {
        queryController.products[id.rawValue]
    }
    
    /// 获取商品信息
    /// - Parameters:
    ///   - productIds: 要获取商品的商品id
    ///   - callback: 获取完成的回调
    public func retrieveProducts(_ productIds: [P] = P.allCases, callback: @escaping (QueryProductsResult, Double) -> Void) {
        retrieveProducts(Set(productIds.map(\.rawValue)), callback: callback)
    }
    
    public func retrieveProducts(_ productIds: Set<String>, callback: @escaping (QueryProductsResult, Double) -> Void) {
        let now = CACurrentMediaTime()
        Utils.trace("[Retrive] begin retrive products \(productIds)")
        queryController.retrieveProducts(productIds) { result in
            let use = CACurrentMediaTime() - now
            switch result {
            case let .success((products, invalidIDs)):
                if !invalidIDs.isEmpty {
                    Utils.trace("invalid product ids \(invalidIDs) when retrive")
                }
                Utils.trace("[Retrive] retrived success\(products.keys) has retrived, cost \(use)")
            case let .failure(error):
                Utils.trace("[Retrive] retrived failed \(error), cost \(use)")
            }
            callback(result, use)
        }
    }
}

// MARK: - Purchase

extension SwiftyIAP {
    
    public func purchase<Unit>(_ unit: Unit,
                               config: PaymentConfigClosure? = nil,
                               phaseClosure: PurchasePhaseDetailClosure? = nil,
                               completion: @escaping PurchaseCompletionDetailClosure) where Unit: PurchasableUnit, Unit.ProductID == P {
        purchase(unit.purchasingProductID.rawValue,
                  onGotProduct: { unit.willPurchaseProduct($0) },
                  config: config,
                  phaseClosure: { phase, cost in
            phaseClosure?(phase, cost)
            unit.purchasePhaseDidChangeTo(phase, costTime: cost)
        }) { result, cost in
            completion(result, cost)
            unit.purchaseFinish(with: result, costTime: cost)
            if case let .purchased(item, info) = result {
                unit.purchaseSuccess(with: item, info: info, costTime: cost)
            }
        }
    }
    
    /// 购买商品
    /// - Parameters:
    ///   - productID: 商品ID
    ///   - onGotProduct: 获取到对应商品时调用
    ///   - config: 即将发起购买时调用，用来配置SKMutablePayment的其他属性
    ///   - phaseClosure: 购买阶段发生变化时调用
    ///   - completion: 购买完成时调用
    public func purchase(_ productID: P,
                         onGotProduct: ((SKProduct) -> Void)? = nil,
                         config: PaymentConfigClosure? = nil,
                         phaseClosure: PurchasePhaseDetailClosure? = nil,
                         completion: @escaping PurchaseCompletionDetailClosure) {
        purchase(productID.rawValue,
                 onGotProduct: onGotProduct,
                 config: config,
                 phaseClosure: phaseClosure,
                 completion: completion)
    }
    public func purchase(_ productID: String,
                         onGotProduct: ((SKProduct) -> Void)? = nil,
                         config: PaymentConfigClosure? = nil,
                         phaseClosure: PurchasePhaseDetailClosure? = nil,
                         completion: @escaping PurchaseCompletionDetailClosure) {
        guard canMakePayments else {
            let error = Utils.notAllowError
            completion(.retriveProduct(error), 0)
            return
        }
        guard allProductIDs.contains(productID) else {
            completion(.invalidProductID(productID), 0)
            return
        }
        
        let now1 = CACurrentMediaTime()
        let now2 = now1
        Utils.trace("[Purchase] 开始购买商品 \(productID)")

        _purchase(productID, onGotProduct: onGotProduct, config: config) { phase in
            phaseClosure?(phase, CACurrentMediaTime() - now1)
        } completion: { result in
            let cost = CACurrentMediaTime() - now2
            Utils.trace("[Purchase] 结束购买商品 \(productID)，耗时\(cost)")
            switch result {
            case let .invalidProductID(id):
                Utils.trace("[Purchase] 购买商品 \(productID)商品ID无效")
            case let .retriveProduct(error):
                Utils.trace("[Purchase] 购买商品 \(productID)获取商品出错 \(error)")
            case let .request(error, _):
                Utils.trace("[Purchase] 购买商品 \(productID)请求出错 \(error)")
            case let .purchased(item, _):
                Utils.trace("[Purchase] 成功购买商品 \(productID)")
            case let .expired(item, _):
                Utils.trace("[Purchase] 购买商品 \(productID)过期")
            case .cancelled:
                Utils.trace("[Purchase] 购买商品 \(productID)取消购买")
            case let .verify(error, _):
                Utils.trace("[Purchase] 购买商品 \(productID)校验出错 \(error)")
            case let .failed(error, _):
                Utils.trace("[Purchase] 购买商品 \(productID)StoreKit出错 \(error)")
            }
            
            completion(result, cost)
        }
    }
    private func _purchase(_ productID: String,
                           onGotProduct: ((SKProduct) -> Void)? = nil,
                           config: PaymentConfigClosure? = nil,
                           phaseClosure: @escaping PurchasePhaseClosure,
                           completion: @escaping PurchaseCompletionClosure) {
        
        if let product = product(for: productID) {
            onGotProduct?(product)
            _purchase(product, config: config, phaseClosure: phaseClosure, completion: completion)
        } else {
            retrieveProducts([productID]) { result, _ in
                switch result {
                case let .success((products, invalidIDs)):
                    if invalidIDs.contains(productID) {
                        completion(.invalidProductID(productID))
                        return
                    }
                    guard let product = products[productID] else {
                        completion(.retriveProduct(Utils.unknown("unable retrive the product with identifie")))
                        return
                    }
                    onGotProduct?(product)
                    self._purchase(product, config: config, phaseClosure: phaseClosure, completion: completion)
                case let .failure(error):
                    completion(.retriveProduct(error))
                }
            }
        }
    }
    private func _purchase(_ product: SKProduct,
                           config: PaymentConfigClosure? = nil,
                           phaseClosure: @escaping PurchasePhaseClosure,
                           completion: @escaping PurchaseCompletionClosure) {
        let productID = product.productIdentifier
        guard let type = P(rawValue: productID)?.productType else {
            completion(.invalidProductID(productID))
            return
        }
        
        if type.isPurchase {
            let purpose = type.tranPurpose
            PaygatewayService.preorder.request(params: [
                "tran_purpose": purpose,
                "amount": Int(Darwin.round(product.price.doubleValue * 100)),
                "product_id": productID,
                "body": purpose]) { res in
                    switch res.result {
                    case let .success(data):
                        guard let tranID = data["tran_id"] as? String else {
                            completion(.request(Tiger.urlError("invalid tran_id"), product))
                            return
                        }
                        phaseClosure(.generateTranID(tranID, product))
                        self._purchase(product, config: {
                            config?($0, $1)
                            $0.applicationUsername = tranID
                        }, phaseClosure: phaseClosure, completion: completion)
                    case let .failure(error):
                        completion(.request(error, product))
                    }
                }
        } else {
            _purchase(product, config: {
                config?($0, $1)
                $0.applicationUsername = nil
            }, phaseClosure: phaseClosure, completion: completion)
        }
    }
    private func _purchase(_ product: SKProduct,
                           config: PaymentConfigClosure,
                           phaseClosure: @escaping PurchasePhaseClosure,
                           completion: @escaping PurchaseCompletionClosure) {
        let productID = product.productIdentifier
        
        paymentController.purchase(product, config: config, phaseClosure: phaseClosure) { result in
            switch result {
            case let .success(tran):
                self._validate([tran], .purchase) { vResult in
                    switch vResult {
                    case let .success(normal, expires, purchases):
                        let cond = { (item: ReceiptItem) -> Bool in
                            return item.productId == productID
                        }
                        if let item = (normal + purchases).first(where: cond) {
                            completion(.purchased(item, (tran, product)))
                        } else if let item = expires.first(where: cond) {
                            completion(.expired(item, (tran, product)))
                        } else {
                            completion(.failed(Utils.unknown("this should not be happen"), (tran, product)))
                        }
                    case let .request(error):
                        completion(.verify(error, (tran, product)))
                    case let .failed(error):
                        completion(.failed(error, (tran, product)))
                    }
                }
            case let .failure(tran, error):
                if error.code == .paymentCancelled {
                    completion(.cancelled((tran, product)))
                } else {
                    completion(.failed(error, (tran, product)))
                }
            }
        }
    }
}

// MARK: - Restore
extension SwiftyIAP {
    
    /// 恢复购买
    /// - Parameters:
    ///   - applicationUsename: applicationUsename
    ///   - completion: 恢复购买完成的回调
    public func restore(_ applicationUsename: String = "",
                        completion: @escaping (RestoreResult, Double) -> Void) {
        let now = CACurrentMediaTime()
        Utils.trace("[Restore] 开始恢复购买")
        _restore(applicationUsename) { result in
            let cost = CACurrentMediaTime() - now
            Utils.trace("[Restore] 结束恢复购买 耗时\(cost)")
            switch result {
            case let .restored(normal, expires, purchases):
                if !normal.isEmpty {
                    Utils.trace("[Restore] 恢复购买成功的订阅型商品有\(normal.map(\.productId))")
                }
                if !expires.isEmpty {
                    Utils.trace("[Restore] 恢复购买过期的商品有\(expires.map(\.productId))")
                }
                if !purchases.isEmpty {
                    Utils.trace("[Restore] 恢复购买成功的购买型商品有\(purchases.map(\.productId))")
                }
            case .nothingToRestore:
                Utils.trace("[Restore] 没有可恢复购买商品")
            case let .request(error):
                Utils.trace("[Restore] 恢复购买出错 \(error)")
            case let .failed(error):
                Utils.trace("[Restore] 恢复购买出错 \(error)")
            }
            completion(result, cost)
        }
    }
    private func _restore(_ applicationUsename: String = "",
                          completion: @escaping (RestoreResult) -> Void) {
        guard canMakePayments else {
            completion(.failed(Utils.notAllowError))
            return
        }
        paymentController.restore(applicationUsename) { result in
            switch result {
            case let .success(trans):
                guard !trans.isEmpty else {
                    completion(.nothingToRestore)
                    return
                }
                self._validate(trans, .restore) { vResult in
                    switch vResult {
                    case let .success(normal, expires, purchases):
                        if normal.isEmpty, expires.isEmpty, purchases.isEmpty {
                            completion(.nothingToRestore)
                        } else {
                            completion(.restored(normal, expires, purchases))
                        }
                    case let .request(error):
                        completion(.request(error))
                    case let .failed(error):
                        completion(.failed(error))
                    }
                }
            case let .failure(error):
                completion(.failed(error))
            }
        }
    }
}

extension SwiftyIAP: PaymentQueueControllerDelegate {
    func handleTransations(_ transations: [SKPaymentTransaction], fromPaymentQueue queue: SKPaymentQueue) {
        let trans = transations.filter {
            let state = $0.transactionState
            let pass = (state == .purchased || state == .restored)
            if !pass, state != .purchasing { queue.finishTransaction($0) }
            return pass
        }
        _validate(trans, .pending) { result in
            switch result {
            case let .success(normal, expires, purchases):
                if let item = normal.first {
                    self.postNotification(named: Self.didRenewBackgroundNotification, userInfo: ["item": item])
                }
                if !purchases.isEmpty {
                    self.postNotification(named: Self.didResumePurchaseNotification, userInfo: ["items": purchases])
                }
            default: break
            }
        }
    }
}

// MARK: - Validate

extension SwiftyIAP {
    private func _validate(_ trans: [SKPaymentTransaction],
                           _ eventType: EventType,
                           _ invalid: ((String) -> Void)? = nil,
                           completion: @escaping (_ValidateResult) -> Void) {
        let event = eventType.rawValue
        let tag = "[Validate] [\(event)]"
        Utils.trace("\(tag) 开始校验订单")
        
        var unfinishTrans: [SKPaymentTransaction] = []
        var foundIds: Set<String> = []
        typealias IDs = (pID: String, tranID: String, originTranID: String)
        typealias Pair = (match: [IDs], nonMatch: [IDs])
        var purchases: Pair = ([], [])
        var subscribes: Pair = ([], [])
        
        for t in trans {
            let id = t.payment.productIdentifier
            guard allProductIDs.contains(id) else {
                finishTransaction(t)
                continue
            }
            guard !foundIds.contains(id) else {
                finishTransaction(t)
                continue
            }
            foundIds.insert(id)
            guard let pid = P(rawValue: id) else {
                finishTransaction(t)
                continue
            }
            let username = t.payment.applicationUsername ?? ""
            let originTranID = t.original?.transactionIdentifier ?? t.transactionIdentifier ?? ""
            let ids: IDs = (id, username, originTranID)
            if pid.isPurchase {
                if (username.isEmpty) || (username.isNumbers && username.count == 30) {
                    unfinishTrans.append(t)
                    purchases.match.append(ids)
                } else {
                    finishTransaction(t)
                    purchases.nonMatch.append(ids)
                }
            } else {
                if username.isEmpty {
                    unfinishTrans.append(t)
                    subscribes.match.append(ids)
                } else {
                    finishTransaction(t)
                    subscribes.nonMatch.append(ids)
                }
            }
        }
        let matchPurchases = purchases.match
        if !matchPurchases.isEmpty {
            let log = matchPurchases.map { "\($0.0)#\($0.1)" }.joined(separator: ", ")
            Utils.trace("\(tag) 有效的购买型商品信息 \(log)")
        }
        if !purchases.nonMatch.isEmpty {
            let log = purchases.nonMatch.map { "\($0.0)#\($0.1)" }.joined(separator: ", ")
            Utils.trace("\(tag) 无效的购买型商品信息 \(log)")
            Tiger.begin4("iap_receipt_miss").table("purchase").object(log).location(event).upload()
        }
        
        let matchSubscribes = subscribes.match
        if !matchSubscribes.isEmpty {
            let log = matchSubscribes.map(\.0).joined(separator: ", ")
            Utils.trace("\(tag) 有效的订阅型商品信息 \(log)")
        }
        if !subscribes.nonMatch.isEmpty {
            let log = subscribes.nonMatch.map { "\($0.0)#\($0.1)" }.joined(separator: ", ")
            Utils.trace("\(tag) 无效的订阅型商品信息 \(log)")
            Tiger.begin4("iap_receipt_miss").table("subscription").object(log).location(event).upload()
        }
        
        let needRefresh: Bool
        if let _ = appleValidator.localReceiptData {
            switch eventType {
            case .local, .restore:
                if let item = subscriptionItem {
                    let day3: Double = 3 * 24 * 60 * 60
                    needRefresh = Date().timeIntervalSince1970 - item.requestDate.timeIntervalSince1970 > day3
                    if needRefresh {
                        Utils.trace("\(tag) [RefreshReceipt] 距上次请求收据超过3天，强制刷新收据")
                    }
                } else {
                    Utils.trace("\(tag) [RefreshReceipt] 无本地订阅记录，强制刷新收据")
                    needRefresh = true
                }
            case .pending, .purchase: needRefresh = false
            }
        } else {
            Utils.trace("\(tag) [RefreshReceipt] 没有本地收据，强制刷新收据")
            needRefresh = true
        }
        
        appleValidator.validate(forceRefresh: needRefresh) { data in
            
            for (productID, tranID, originTranID) in matchPurchases + matchSubscribes {
                let record = ReceiptRecord<P>(productID, data, tranID: tranID, originTranID: originTranID)
                self.receiptManager.append(record)
            }
        } completion: { validResult in
            switch validResult {
            case let .success(info):
                for t in unfinishTrans {
                    self.finishTransaction(t)
                }
                var subscribeIDs = Set(matchSubscribes.map(\.0))
                if let item = self.subscriptionItem {
                    subscribeIDs.insert(item.productId)
                }
                let purchaseIDs = Set(matchPurchases.map(\.0))
                let res = Receipts.verifyMixed(purchaseIDs, subscribeIDs, in: info)
                // 缓存待生效的续订信息
                if let renewInfos = info["pending_renewal_info"] as? [ReceiptInfo] {
                    self.cachedPendingRenewInfo = renewInfos.filter { renewInfo in
                        if let status = renewInfo["auto_renew_status"] as? String, status == "1" {
                            return true
                        }
                        return false
                    }.first
                }else {
                    self.cachedPendingRenewInfo = nil
                }
                switch res {
                case let .purchased(normal, expires, purchases):
                    if !normal.isEmpty {
                        Utils.trace("\(tag) 校验订单成功的订阅型商品有\(normal.map(\.productId))")
                    }
                    if !expires.isEmpty {
                        Utils.trace("\(tag) 校验订单过期的商品有\(expires.map(\.subscriptionInfo.0))")
                    }
                    if !purchases.isEmpty {
                        Utils.trace("\(tag) 校验订单成功的购买型商品有\(purchases.map(\.productId))")
                    }
                    if let item = normal.first {
                        self.cachedSubsciptionItem = item
                    } else if let item = expires.first { /// 过期
                        self.cachedSubsciptionItem = nil
                    }
                    completion(.success(normal, expires, purchases))

                case .notPurchased:
                    Utils.trace("\(tag) 没有校验通过的订单")
                    completion(.failed(Utils.unknown("receipt invalid")))
                }
            case .noReceiptData:
                Utils.trace("\(tag) Waring 没有收据数据无法验证上报收据")
                completion(.request(Tiger.urlError("no receipt data")))
            case let .failed(error):
                Utils.trace("\(tag) 校验订单出错\(error)")
                completion(.request(error))
            }
        }
    }
}

// MARK: - Other
extension SwiftyIAP {
    private func _isSubscribed(loged: Bool = false) -> Bool {
        guard let item = subscriptionItem else {
            if loged { Utils.trace("无本地缓存订阅订单，订阅状态false") }
            return false
        }
        let info = item.subscriptionInfo
        if loged { Utils.trace("本地缓存订阅订单\(info.0)") }
        return info.1
    }
    private func _isTrialPeriod(loged: Bool = false) -> Bool {
        if exitsNoTrialAutoRenew {
            if loged { Utils.trace("存在待生效的非试用商品，试用状态 false") }
            return false
        }
        guard let item = subscriptionItem else {
            if loged { Utils.trace("无本地缓存订阅订单，试用状态false") }
            return false
        }
        return item.isTrialPeriod
    }
    
    // 是否存在待生效的非试用续订订阅
    private var exitsNoTrialAutoRenew: Bool {
        if let pendingRenewInfo = pendingRenewInfo, // 存在待生效的续订信息
           let autoRenewId = pendingRenewInfo["auto_renew_product_id"] as? String, // 待生效续订商品 id 不为空
           let currentId = pendingRenewInfo["product_id"] as? String, // 当前生效的订阅商品 id 不为空
           let P = P(rawValue: autoRenewId), // 待续订的商品有效
           autoRenewId != currentId, // 待生效续订商品 id 与当前生效的订阅商品 id 不一致
           !P.isTrial // 待生效续订商品不是试用商品
        {
            return true
        }
        return false
    }
    
    private var cachedSubsciptionItem: ReceiptItem? {
        get {
            guard let data = UserDefaults.standard.object(forKey: "cachedSubsciptionItem") as? Data else { return nil }
            return try? JSONDecoder().decode(ReceiptItem.self, from: data)
        }
        set {
            let oldInfo = subscriptionItem?.subscriptionInfo
            if let info = oldInfo?.0, newValue == nil {
                Utils.trace("Warning 即将清空本地缓存订阅订单\(info)")
            }
            subscriptionItem = newValue
            
            let old = oldInfo?.1 ?? false
            
            let key = "cachedSubsciptionItem"
            let def = UserDefaults.standard
            guard let item = newValue else {
                def.removeObject(forKey: key)
                if old == true {
                    postNotification(named: Self.subscriptionStateDidChangeNotification)
                }
                return
            }
            let newInfo = item.subscriptionInfo
            if old != newInfo.1 {
                postNotification(named: Self.subscriptionStateDidChangeNotification)
            }
            Utils.trace("缓存新的订阅订单\(newInfo.0)")
            if let data = try? JSONEncoder().encode(item) {
                def.set(data, forKey: key)
            }
        }
    }
    
    // 待生效的续订信息
    private var cachedPendingRenewInfoKey: String { "pendingRenewInfoKey" }
    private var cachedPendingRenewInfo: ReceiptInfo? {
        get {
            UserDefaults.standard.dictionary(forKey: cachedPendingRenewInfoKey) as? ReceiptInfo
        }
        set {
            pendingRenewInfo = newValue
            UserDefaults.standard.set(newValue, forKey: cachedPendingRenewInfoKey)
            UserDefaults.standard.synchronize()
        }
    }
    
    private func finishTransaction(_ transaction: SKPaymentTransaction) {
        paymentController.finishTransaction(transaction)
    }
    private var localReceiptData: Data? {
        appleValidator.localReceiptData
    }
}

// MARK: - Notifications
extension SwiftyIAP {
    /// 订阅状态发生改变时发出的通知
    public static var subscriptionStateDidChangeNotification: Notification.Name {
        .init("SwiftyIAP.subscriptionStateDidChangeNotification")
    }
    /// 交易支付队列监听到自动续费订单且验证成功发出的通知
    public static var didRenewBackgroundNotification: Notification.Name {
        .init("SwiftyIAP.didRenewBackgroundNotification")
    }
    /// 交易支付队列监听到购买型订单且验证成功发出的通知
    public static var didResumePurchaseNotification: Notification.Name {
        .init("SwiftyIAP.didResumePurchaseNotification")
    }
    
    func postNotification(named: Notification.Name, userInfo: [String: Any]? = nil) {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: named, object: self, userInfo: userInfo)
        }
    }
}

// MARK: - Extensions

fileprivate extension String {
    var isNumbers: Bool {
        return rangeOfCharacter(from: .decimalDigits.inverted, options: .literal, range: nil) == nil
    }
}
