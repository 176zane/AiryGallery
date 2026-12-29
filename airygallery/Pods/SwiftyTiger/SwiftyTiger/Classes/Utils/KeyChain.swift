//
//  KeyChain.swift
//  SwiftyTrace
//
//  Created by liyang on 2023/12/12.
//

import Foundation
import Security

public struct KeyChain {
    public enum Error: Swift.Error {
        case operationNotImplemented
        case invalidParameters
        case userCanceled
        case itemNotAvailable
        case authFailed
        case duplicateItem
        case itemNotFound
        case interactionNotAllowed
        case decodeFailed
    }
     
    fileprivate struct Key {
        public let value: String
        public init(_ value: CFString) {
            self.value = value as String
        }
    }
    fileprivate subscript(_ key: Key) -> Any? {
        get { fields[key.value] }
        set {
            fields[key.value] = newValue
        }
    }
    fileprivate var cf: CFDictionary {
        fields as CFDictionary
    }
    fileprivate  private(set) var fields: [String: Any] = [:]
    fileprivate init() {
        self[.kclass] = kSecClassGenericPassword
    }
    public init(service: String) {
        self[.kclass] = kSecClassGenericPassword
        self[.service] = service
    }
    fileprivate func query(for account: String) -> KeyChain {
        var query = self
        query[.account] = account
        return query
    }
}

public extension KeyChain {
    func password(for account: String) throws -> String? {
        let data = try data(for: account)
        return data.flatMap { String(data: $0, encoding: .utf8) }
    }
    func data(for account: String) throws -> Data? {
        guard !account.isEmpty else { return nil }
        var query = query(for: account)
        query[.returnData] = kCFBooleanTrue
        query[.matchLimit] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query.cf, &result)
        if status == errSecItemNotFound { return nil }
        try isSuccess(status)
        return result as? Data
    }
    
    func deletePassword(for account: String) throws {
        guard !account.isEmpty else { return }
        var query = query(for: account)
        let status = SecItemDelete(query.cf)
        if status == errSecItemNotFound { return }
        try isSuccess(status)
    }
    func deleteAllPasswords() throws {
        let status = SecItemDelete(cf)
        if status == errSecItemNotFound { return }
        try isSuccess(status)
    }
    
    func setPassword(_ password: String, for account: String) throws {
        try setData(Data(password.utf8), for: account)
    }
    func setData(_ data: Data, for account: String) throws {
        guard !account.isEmpty else { return }
        var query = query(for: account)
        query[.valueData] = data
        let status = SecItemAdd(query.cf, nil)
        if status == errSecDuplicateItem {
            query[.valueData] = nil
            var updateAttr = KeyChain()
            updateAttr[.valueData] = data
            try isSuccess(SecItemUpdate(query.cf, updateAttr.cf))
        } else {
            try isSuccess(status)
        }
    }
    
    func hasPassword(for account: String) throws -> Bool {
        guard !account.isEmpty else { return false }
        var query = query(for: account)
        let status = SecItemCopyMatching(query.cf, nil)
        if status == errSecItemNotFound { return false }
        try isSuccess(status)
        return true
    }
    
    func accounts() throws -> [String] {
        var query = self
        query[.returnAttributes] = kCFBooleanTrue
        query[.matchLimit] = kSecMatchLimitAll
        var result: AnyObject?
        let status = SecItemCopyMatching(query.cf, &result)
        if status == errSecItemNotFound {
            return []
        }
        try isSuccess(status)
        guard let items = result as? [[String: Any]] else { return [] }
        return items.compactMap {
            $0[kSecAttrAccount as String] as? String
        }
    }
}
extension KeyChain {
    private func isSuccess(_ status: OSStatus) throws {
        if let err = KeyChain.Error(status: status) {
            throw err
        }
    }
}
 
extension KeyChain.Error: RawRepresentable, CustomDebugStringConvertible { 
    public init?(status: OSStatus) {
        switch status {
        case errSecUnimplemented: self = .operationNotImplemented
        case errSecParam: self = .invalidParameters
        case errSecUserCanceled: self = .userCanceled
        case errSecNotAvailable: self = .itemNotAvailable
        case errSecAuthFailed: self = .authFailed
        case errSecDuplicateItem: self = .duplicateItem
        case errSecItemNotFound: self = .itemNotFound
        case errSecInteractionNotAllowed: self = .interactionNotAllowed
        case errSecDecode: self = .decodeFailed
        default: return nil
        }
    }
    public var status: OSStatus {
        switch self {
        case .operationNotImplemented: return errSecUnimplemented
        case .invalidParameters: return errSecParam
        case .userCanceled: return errSecUserCanceled
        case .itemNotAvailable: return errSecNotAvailable
        case .authFailed: return errSecAuthFailed
        case .duplicateItem: return errSecDuplicateItem
        case .itemNotFound: return errSecItemNotFound
        case .interactionNotAllowed: return errSecInteractionNotAllowed
        case .decodeFailed: return errSecDecode
        }
    }
    
    public init?(rawValue: OSStatus) {
        self.init(status: rawValue)
    }
    public var rawValue: OSStatus {
        status
    }
    
    public var debugDescription: String {
        switch self {
        case .operationNotImplemented:
            return "errSecUnimplemented: A function or operation is not implemented."
        case .invalidParameters:
            return "errSecParam: One or more parameters passed to the function are not valid."
        case .userCanceled:
            return "errSecUserCanceled: User canceled the operation."
        case .itemNotAvailable:
            return "errSecNotAvailable: No trust results are available."
        case .authFailed:
            return "errSecAuthFailed: Authorization and/or authentication failed."
        case .duplicateItem:
            return "errSecDuplicateItem: The item already exists."
        case .itemNotFound:
            return "errSecItemNotFound: The item cannot be found."
        case .interactionNotAllowed:
            return "errSecInteractionNotAllowed: Interaction with the Security Server is not allowed."
        case .decodeFailed:
            return "errSecDecode: Unable to decode the provided data."
        }
    }
}

extension KeyChain.Key {
    static var kclass: Self { .init(kSecClass) }
    static var service: Self { .init(kSecAttrService) }
    static var account: Self { .init(kSecAttrAccount) }
    static var matchLimit: Self { .init(kSecMatchLimit) }
    static var returnData: Self { .init(kSecReturnData) }
    static var valueData: Self { .init(kSecValueData) }
    static var returnAttributes: Self { .init(kSecReturnAttributes) }
}
