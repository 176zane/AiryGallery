//
//  ProductsInfoController.swift
//  SwiftyIAP
//
//  Created by 李阳 on 2024/4/28.
//

import StoreKit


final class ProductsInfoController {
    final class QueryRequest: NSObject, SKProductsRequestDelegate {
        var callback: ((QueryProductsResult) -> Void)?
        deinit {
            //            print("QueryRequest deinit")
        }
        func request(productIds: Set<String>, callback: @escaping (QueryProductsResult) -> Void) {
            self.callback = callback
            
            let request = SKProductsRequest(productIdentifiers: productIds)
            request.delegate = self
            request.start()
        }
        // MARK: SKProductsRequestDelegate
        func productsRequest(_ request: SKProductsRequest, didReceive response: SKProductsResponse) {
            let invalidProductIDs = response.invalidProductIdentifiers
            
            let info: [String: SKProduct] = .init(response.products.map { ($0.productIdentifier, $0) }) { $1 }
            let closure = self.callback
            self.callback = nil
            DispatchQueue.main.async {
                closure?(.success((info, invalidProductIDs)))
            }
        }
        func request(_ request: SKRequest, didFailWithError error: Error) {
            let closure = self.callback
            self.callback = nil
            DispatchQueue.main.async {
                closure?(.failure(Utils.cast(error)))
            }
        }
    }
    private(set) var products: [String: SKProduct] = [:]
    private var invalidProductIDs: Set<String> = []
    
    func retrieveProducts(_ productIds: Set<String>, callback: @escaping (QueryProductsResult) -> Void) {
        let pair = extra(productIds)
        let queries = pair.1
        if queries.isEmpty {
            callback(.success(pair.0))
            return
        }
        let request = QueryRequest()
        request.request(productIds: queries) { [weak self] result in
            guard let this = self else { return }
            let _ = request // 只是为了强引用
            
            switch result {
            case .failure(let error):
                callback(.failure(error))
            case let .success((dict, invalidIds)):
                for (k, v) in dict {
                    this.products[k] = v
                }
                for id in invalidIds {
                    this.invalidProductIDs.insert(id)
                }
                callback(.success(this.extra(productIds).0))
            }
        }
    }
    
    private func extra(_ productIds: Set<String>) -> (([String: SKProduct], [String]), Set<String>) {
        var existsProducts: [String: SKProduct] = [:]
        var invalidIds: [String] = []
        var needQuery: Set<String> = []
        for id in productIds {
            if let product = products[id] {
                existsProducts[id] = product
            } else if invalidProductIDs.contains(id) {
                invalidIds.append(id)
            } else {
                needQuery.insert(id)
            }
        }
        return ((existsProducts, invalidIds), needQuery)
    }
}
