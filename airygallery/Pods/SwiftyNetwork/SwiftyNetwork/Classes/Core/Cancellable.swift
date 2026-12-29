//
//  Cancellable.swift
//  SwiftyNetwork
//
//  Created by liyang on 2023/11/24.
//

import Foundation
import Alamofire

public protocol Cancellable {
    
    /// A Boolean value stating whether a request is cancelled.
    var isCancelled: Bool { get }
    
    /// Cancels the represented request.
    func cancel()
}

final class CancellableToken: Cancellable {
    weak var request: Request?
    
    private(set) var isCancelled = false
    
    private var lock: DispatchSemaphore = DispatchSemaphore(value: 1)
    
    func cancel() {
        _ = lock.wait(timeout: DispatchTime.distantFuture)
        defer { lock.signal() }
        guard !isCancelled else { return }
        isCancelled = true
        request?.cancel()
    }
    
    init(request: Request) {
        self.request = request
    }
}
