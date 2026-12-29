//
//  PaymentQueueController.swift
//  SwiftyIAP
//
//  Created by 李阳 on 2024/4/30.
//

import StoreKit
import SwiftyNetwork


final class PurchaseParam {
    let product: SKProduct
    var transaction: SKPaymentTransaction?
    var sheetAppearTimes = -1
    
    fileprivate(set) var phaseClosure: PurchasePhaseClosure?
    let completion: (_PurchaseResult) -> Void
    
    init(_ product: SKProduct,
         _ phaseClosure: PurchasePhaseClosure? = nil,
         _ completion: @escaping (_PurchaseResult) -> Void) {
        self.product = product
        self.phaseClosure = phaseClosure
        self.completion = completion
    }
    var productID: String { product.productIdentifier }
}

enum _PurchaseResult {
    case success(_ tran: SKPaymentTransaction)
    case failure(_ tran: SKPaymentTransaction, _ error: SKError)
}
typealias _RestoreResult = Swift.Result<[SKPaymentTransaction], SKError>


protocol PaymentQueueControllerDelegate: AnyObject {
    func handleTransations(_ transations: [SKPaymentTransaction], fromPaymentQueue queue: SKPaymentQueue)
}

final class PaymentQueueController: NSObject {
    
    @objc private func onAppWillResignActive() {
        guard let param = purchasingParam else { return }
        param.sheetAppearTimes += 1
        guard let closure = param.phaseClosure,
              let trans = param.transaction else { return } 
        closure(.willPresentSheet(param.sheetAppearTimes, (trans, param.product)))
    }
    @objc private func onAppdidBecomeActive() {
        guard let param = purchasingParam,
              let closure = param.phaseClosure,
              let trans = param.transaction else { return }
        closure(.didDismissSheet(param.sheetAppearTimes, (trans, param.product)))
    }
    
    private var paymentQueue: SKPaymentQueue { .default() }
    override init() {
        super.init()
        paymentQueue.add(self)
        NotificationCenter.default.addObserver(self, selector: #selector(onAppWillResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(onAppdidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
    }
    deinit { paymentQueue.remove(self) }
    weak var delegate: PaymentQueueControllerDelegate?
    
    private weak var purchasingParam: PurchaseParam?
    private var purchaseParams: [PurchaseParam] = []
    func purchase(_ product: SKProduct,
                  config: PaymentConfigClosure,
                  phaseClosure: PurchasePhaseClosure? = nil,
                  completion: @escaping (_PurchaseResult) -> Void) {
        
        let param = PurchaseParam(product, phaseClosure, completion)
        let skPayment = SKMutablePayment(product: product)
        skPayment.simulatesAskToBuyInSandbox = false
        skPayment.quantity = 1
        config(skPayment, product)
        paymentQueue.add(skPayment)
        purchaseParams.append(param)
    }
    
    private var restoreCompletion: ((_RestoreResult) -> Void)?
    private var restoreDetails: [SKPaymentTransaction] = []
    func restore(_ applicationUsename: String?,
                 completion: @escaping (_RestoreResult) -> Void) {
        guard restoreCompletion == nil else {
            Utils.trace("Warning. alread exists restore operation, ignore this call")
            return
        }
        paymentQueue.restoreCompletedTransactions(withApplicationUsername: applicationUsename)
        restoreCompletion = completion
    }
    
    func finishTransaction(_ transaction: SKPaymentTransaction) {
        paymentQueue.finishTransaction(transaction)
    }
}
extension PaymentQueueController: SKPaymentTransactionObserver {
    func paymentQueue(_ queue: SKPaymentQueue, updatedTransactions transactions: [SKPaymentTransaction]) {
        
        /// purchase
        var unhandledTransactions = transactions.filter { trans in
            let transId = trans.payment.productIdentifier
            let transState = trans.transactionState
            guard let index = purchaseParams.firstIndex(where: {
                $0.productID == transId
            }) else {
                return transState != .purchasing
            }
            
            let param = purchaseParams[index]
            switch trans.transactionState {
            case .purchasing:
                purchasingParam = param
                param.transaction = trans
                param.phaseClosure?(.purchasing((trans, param.product)))
                return false
            case .purchased:
                param.phaseClosure?(.purchased((trans, param.product)))
                param.completion(.success(trans))
            case .restored:
                Utils.trace("Warning Unexpected restored transaction for payment \(transId)")
                param.phaseClosure?(.purchased((trans, param.product)))
                param.completion(.success(trans))
            case .failed:
                let error = Utils.cast(trans.error)
                param.phaseClosure?(.failed(error, (trans, param.product)))
                queue.finishTransaction(trans)
                param.completion(.failure(trans, error))
            case .deferred:
                let error = Utils.unknown("transaction state is defered")
                param.phaseClosure?(.failed(error, (trans, param.product)))
                queue.finishTransaction(trans)
                param.completion(.failure(trans, error))
            @unknown default: break
            }
            param.phaseClosure = nil
            purchaseParams.remove(at: index)

            return false
        }
        
        /// retore
        if let _ = restoreCompletion {
            unhandledTransactions = unhandledTransactions.filter { trans in
                guard trans.transactionState == .restored else {
                    return true
                }
                restoreDetails.append(trans)
//
                return false
            }
        }
        
        /// complete
        guard !unhandledTransactions.isEmpty else { return }
        delegate?.handleTransations(unhandledTransactions, fromPaymentQueue: queue)
//        for trans in unhandledTransactions {
//            queue.finishTransaction(trans)
//        }
    }
    
    func paymentQueueRestoreCompletedTransactionsFinished(_ queue: SKPaymentQueue) {
        guard let closure = restoreCompletion else {
            Utils.trace("Restore callback alread called")
            return
        }
        closure(.success(restoreDetails))
        restoreDetails = []
        restoreCompletion = nil
    }
    func paymentQueue(_ queue: SKPaymentQueue, restoreCompletedTransactionsFailedWithError error: Error) {
        guard let closure = restoreCompletion else {
            Utils.trace("Restore callback alread called")
            return
        }
        closure(.failure(Utils.cast(error)))
        for trans in restoreDetails {
            queue.finishTransaction(trans)
        }
        restoreDetails = []
        restoreCompletion = nil
    }
}
