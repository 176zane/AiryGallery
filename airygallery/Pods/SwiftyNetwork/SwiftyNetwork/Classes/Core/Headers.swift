//
//  Headers.swift
//  SwiftyNetwork
//
//  Created by liyang on 2023/11/24.
//

import Foundation


public struct Header {
    public init() {}
    
    public struct Field: RawRepresentable {
        public let rawValue: String
        public init(rawValue: String) {
            self.rawValue = rawValue
        }
    }
    
    public subscript(_ field: Field) -> String? {
        get { fields[field.rawValue] }
        set {
            fields[field.rawValue] = newValue
        }
    }
    
    @discardableResult
    public mutating func authorization(username: String, password: String) -> Bool {
        if let token = "\(username):\(password)".utf8Data?.safeBase64EncodedString {
            self[.authorization] = "Basic \(token)"
            return true
        }
        return false
    }
    
    public private(set) var fields: [String: String] = [:]
}

public extension Header.Field {
    static var accept: Self { .init(rawValue: "Accept") }
    static var acceptCharset: Self { .init(rawValue: "Accept-Charset") }
    static var acceptLanguage: Self { .init(rawValue: "Accept-Language") }
    static var acceptEncoding: Self { .init(rawValue: "Accept-Encoding") }
    static var authorization: Self { .init(rawValue: "Authorization") }
    static var contentType: Self { .init(rawValue: "Content-Type") }
    static var xSignature: Self { .init(rawValue: "X-Signature") }
    static var serverEncrypt: Self { .init(rawValue: "Server-Encrypt") }
    static var xCrypto: Self { .init(rawValue: "X-Crypto") }
    static var xAuthToken: Self { .init(rawValue: "X-Auth-Token") }
    static var xAccountId: Self { .init(rawValue: "X-Account-Id") }
    static var xSource: Self { .init(rawValue: "X-Source") }
    static var xVector: Self { .init(rawValue: "X-Vector") }
}
