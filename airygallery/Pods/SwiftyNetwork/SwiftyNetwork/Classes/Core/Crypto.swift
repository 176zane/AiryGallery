//
//  Crypto.swift
//  SwiftyNetwork
//
//  Created by liyang on 2023/11/21.
//

import Foundation
import CommonCrypto


public struct HMAC {
    
    // MARK: - Types
    public enum Algorithm {
        case sha1
        case md5
        case sha256
        case sha384
        case sha512
        case sha224
        
        var algorithm: CCHmacAlgorithm {
            switch self {
            case .md5: return CCHmacAlgorithm(kCCHmacAlgMD5)
            case .sha1: return CCHmacAlgorithm(kCCHmacAlgSHA1)
            case .sha224: return CCHmacAlgorithm(kCCHmacAlgSHA224)
            case .sha256: return CCHmacAlgorithm(kCCHmacAlgSHA256)
            case .sha384: return CCHmacAlgorithm(kCCHmacAlgSHA384)
            case .sha512: return CCHmacAlgorithm(kCCHmacAlgSHA512)
            }
        }
        
        var digestLength: Int {
            switch self {
            case .md5: return Int(CC_MD5_DIGEST_LENGTH)
            case .sha1: return Int(CC_SHA1_DIGEST_LENGTH)
            case .sha224: return Int(CC_SHA224_DIGEST_LENGTH)
            case .sha256: return Int(CC_SHA256_DIGEST_LENGTH)
            case .sha384: return Int(CC_SHA384_DIGEST_LENGTH)
            case .sha512: return Int(CC_SHA512_DIGEST_LENGTH)
            }
        }
    }
    
    // MARK: - Signing
    
    static func sign(data: Data, algorithm: Algorithm = .sha256, key: Data) -> Data {
        var signature = [UInt8](repeating: 0, count: algorithm.digestLength)
        
        data.withUnsafeBytes { dataBytes in
            key.withUnsafeBytes { keyBytes in
                CCHmac(algorithm.algorithm, keyBytes.baseAddress, key.count, dataBytes.baseAddress, data.count, &signature)
            }
        }
        
        return Data(bytes: signature, count: algorithm.digestLength)
    }
    
    static func sign(message: String, algorithm: Algorithm = .sha256, key: String) -> Data? {
        guard let messageData = message.utf8Data,
              let keyData = key.utf8Data
        else { return nil }
        
        return sign(data: messageData, algorithm: algorithm, key: keyData)
    }
    
    public static func sign(message: () -> String, with key: String, algorithm: Algorithm = .sha256) -> String? {
        sign(message: message(), algorithm: algorithm, key: key)?.safeBase64EncodedString
    }
}

extension String {
    public var base64EncodedData: Data? {
        Data(base64Encoded: self)
    }
    public var utf8Data: Data? {
        data(using: .utf8)
    }
}

public enum Crypto {
    public static func md5(data: Data) -> String {
        let hash = data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> [UInt8] in
            var hash = [UInt8](repeating: 0, count: Int(CC_MD5_DIGEST_LENGTH))
            CC_MD5(bytes.baseAddress, CC_LONG(data.count), &hash)
            return hash
        }
        return hash.map { String(format: "%02x", $0) }.joined()
    }
    
    public enum Error: Swift.Error {
        /// 解密出错
        case decrypt
        /// 加密出错
        case encrypt
    }
    
    public enum Algorithm {
        case AES,AES128,DES,DES3,CAST,RC2,RC4,Blowfish
        var rawValue: CCAlgorithm {
            let result: Int
            switch self {
            case .AES: result = kCCAlgorithmAES
            case .AES128: result = kCCAlgorithmAES128
            case .DES: result = kCCAlgorithmDES
            case .DES3: result = kCCAlgorithm3DES
            case .CAST: result = kCCAlgorithmCAST
            case .RC2: result = kCCAlgorithmRC2
            case .RC4: result = kCCAlgorithmRC4
            case .Blowfish: result = kCCAlgorithmBlowfish
            }
            return CCAlgorithm(result)
        }
        var keySize: Int {
            switch self {
            case .AES: return kCCKeySizeAES128
            case .AES128: return kCCKeySizeAES256
            case .DES: return kCCKeySizeDES
            case .DES3: return kCCKeySize3DES
            case .CAST: return kCCKeySizeMaxCAST
            case .RC2: return kCCKeySizeMaxRC2
            case .RC4: return kCCKeySizeMaxRC4
            case .Blowfish: return kCCKeySizeMaxBlowfish
            }
        }
        
        var blockSize: Int {
            switch self {
            case .AES: return kCCKeySizeAES128
            case .AES128: return kCCBlockSizeAES128
            case .DES: return kCCBlockSizeDES
            case .DES3: return kCCBlockSize3DES
            case .CAST: return kCCBlockSizeCAST
            case .RC2: return kCCBlockSizeRC2
            case .RC4: return kCCBlockSizeRC2
            case .Blowfish: return kCCBlockSizeBlowfish
            }
        }
    }
    enum Operation {
        case encrypt, decrypt
        var rawValue: CCOperation {
            let result: Int
            switch self {
            case .encrypt: result = kCCEncrypt
            case .decrypt: result = kCCDecrypt
            }
            return CCOperation(result)
        }
    }
    
    fileprivate static func crypt(data: Data,
                                  algorithm: Algorithm = .DES,
                                  operation: Operation,
                                  keyData: Data?) -> Data? {
        guard let keyData = keyData else { return nil }
        let cryptSize = data.count + algorithm.blockSize
        var crpytData = [UInt8](repeating: 0, count: cryptSize)
        var actualOutSize: Int = 0
        let status = keyData.withUnsafeBytes { keyBytes in
            return data.withUnsafeBytes { dataBytes in
                let ecbMode = CCOptions(kCCOptionECBMode + kCCOptionPKCS7Padding)
                return CCCrypt(operation.rawValue,
                               algorithm.rawValue,
                               ecbMode,
                               keyBytes.baseAddress,
                               algorithm.keySize, nil,
                               dataBytes.baseAddress,
                               dataBytes.count,
                               &crpytData,
                               cryptSize,
                               &actualOutSize)
            }
        }
        // kCCKeySizeError -4310
        if status == kCCSuccess {
            return Data(bytes: crpytData, count: actualOutSize)
        }
        return nil
    }
}


extension Data {
    
    public func encrypt(algorithm: Crypto.Algorithm = .DES,
                        keyData: Data?) -> Data? {
        Crypto.crypt(data: self, algorithm: algorithm, operation: .encrypt, keyData: keyData)
    }
    public func decrypt(algorithm: Crypto.Algorithm = .DES,
                        keyData: Data?) -> Data? {
        Crypto.crypt(data: self, algorithm: algorithm, operation: .decrypt, keyData: keyData)
    }
    
    public var safeBase64EncodedString: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
    
    public var safeBase64DecodedData: Data {
        base64EncodedString().safeBase64DecodedData ?? self
    }
}

extension String {
    
    public func safeBase64DecodedData(padded: Bool) -> Data? {
        var str = replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
//        switch str.count % 4 {
//        case 1:
//            str.insert("=", at: str.endIndex)
//        case 3:
//            str.insert(contentsOf: "===", at: str.endIndex)
//        case 0:
//            str.insert(contentsOf: "==", at: str.endIndex)
//        default: break
//        }
        if padded {
            let map: [Int: Int] = [0: 2, 1: 1, 3: 3]
            str.insert(contentsOf: String(repeating: "=", count: map[str.count % 4] ?? 0), at: str.endIndex)
        }
        guard let data = str.utf8Data else {
            return nil
        }
        return Data(base64Encoded: data, options: .ignoreUnknownCharacters)
    }
    public var safeBase64DecodedData: Data? {
        safeBase64DecodedData(padded: true)
    }
    
    public var paddingTo4: String {
        let left = 4 - (count % 4)
        if left == 4 { return self }
        return self + String(repeating: "0", count: left)
    }
    
    /// 解码 URL 安全的 Base64 字符串
    /// URL 安全的 Base64 编码中，"+" 被替换为 "-"，"/" 被替换为 "_"，且移除了末尾的 "="
    public func urlSafeBase64DecodedStr() -> String? {
        // 1. 替换回标准 Base64 中的特殊字符
        var base64 = self
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        
        // 2. 添加回填充字符 "="
        // Base64 字符串长度应该是 4 的倍数，不足时用 "=" 填充
        switch base64.count % 4 {
        case 0:
            // 已经是 4 的倍数，不需要填充
            break
        case 1:
            // 不合法的 Base64 编码
            return nil
        case 2:
            // 添加两个 "=" 作为填充
            base64 += "=="
        case 3:
            // 添加一个 "=" 作为填充
            base64 += "="
        default:
            // 不会到达这里
            break
        }
        return base64
    }
    
    public func urlSafeBase64Decoded() -> Data? {
        guard let base64Str = urlSafeBase64DecodedStr() else { return nil }
        // 3. 使用标准 Base64 解码
        return Data(base64Encoded: base64Str)
    }
}


extension Data {
    // DES/CBC/PKCS7Padding 加密
    public func encryptDESCBC(key: Data, iv: Data) -> Data? {
        // 确保密钥和IV长度符合DES要求
        guard key.count == kCCKeySizeDES && iv.count == kCCBlockSizeDES else {
            return nil
        }
        
        // 分配内存空间，DES加密后的数据块可能会比原始数据大
        let bufferSize = self.count + kCCBlockSizeDES
        var buffer = Data(count: bufferSize)
        
        var bytesEncrypted = 0
        
        // 执行加密操作
        let status = buffer.withUnsafeMutableBytes { bufferBytes in
            self.withUnsafeBytes { dataBytes in
                key.withUnsafeBytes { keyBytes in
                    iv.withUnsafeBytes { ivBytes in
                        CCCrypt(
                            CCOperation(kCCEncrypt),           // 加密操作
                            CCAlgorithm(kCCAlgorithmDES),      // DES算法
                            CCOptions(kCCOptionPKCS7Padding),  // PKCS7填充 + CBC模式
                            keyBytes.baseAddress,              // 密钥
                            key.count,                         // 密钥长度
                            ivBytes.baseAddress,               // 初始化向量
                            dataBytes.baseAddress,             // 输入数据
                            self.count,                        // 输入数据长度
                            bufferBytes.baseAddress,           // 输出缓冲区
                            bufferSize,                        // 输出缓冲区大小
                            &bytesEncrypted                    // 实际加密的字节数
                        )
                    }
                }
            }
        }
        
        // 检查加密是否成功
        guard status == kCCSuccess else {
            return nil
        }
        
        // 截取实际加密的数据
        return buffer.prefix(bytesEncrypted)
    }
    
    // DES/CBC/PKCS7Padding 解密
    public func decryptDESCBC(key: Data, iv: Data) -> Data? {
        // 确保密钥和IV长度符合DES要求
        guard key.count == kCCKeySizeDES && iv.count == kCCBlockSizeDES else {
            return nil
        }
        
        // 分配内存空间，解密后的数据块通常小于或等于加密数据
        let bufferSize = self.count + kCCBlockSizeDES
        var buffer = Data(count: bufferSize)
        
        var bytesDecrypted = 0
        
        // 执行解密操作
        let status = buffer.withUnsafeMutableBytes { bufferBytes in
            self.withUnsafeBytes { dataBytes in
                key.withUnsafeBytes { keyBytes in
                    iv.withUnsafeBytes { ivBytes in
                        CCCrypt(
                            CCOperation(kCCDecrypt),           // 解密操作
                            CCAlgorithm(kCCAlgorithmDES),      // DES算法
                            CCOptions(kCCOptionPKCS7Padding),  // PKCS7填充 + CBC模式
                            keyBytes.baseAddress,              // 密钥
                            key.count,                         // 密钥长度
                            ivBytes.baseAddress,               // 初始化向量
                            dataBytes.baseAddress,             // 输入数据
                            self.count,                        // 输入数据长度
                            bufferBytes.baseAddress,           // 输出缓冲区
                            bufferSize,                        // 输出缓冲区大小
                            &bytesDecrypted                    // 实际解密的字节数
                        )
                    }
                }
            }
        }
        
        // 检查解密是否成功
        guard status == kCCSuccess else {
            return nil
        }
        
        // 截取实际解密的数据
        return buffer.prefix(bytesDecrypted)
    }
}

// 便利的String扩展，方便使用
extension String {
    // 将字符串加密 - 使用DES/CBC/PKCS7Padding
    public func encryptDESCBC(key: String, iv: String) -> String? {
        guard let data = self.data(using: .utf8),
              let keyData = key.data(using: .utf8),
              let ivData = iv.data(using: .utf8) else {
            return nil
        }
        
        // 确保密钥和IV长度正确
        let paddedKeyData = keyData.count < kCCKeySizeDES ?
            keyData.padding(toLength: kCCKeySizeDES, withPad: 0) :
            keyData.prefix(kCCKeySizeDES)
        
        let paddedIVData = ivData.count < kCCBlockSizeDES ?
            ivData.padding(toLength: kCCBlockSizeDES, withPad: 0) :
            ivData.prefix(kCCBlockSizeDES)
        
        guard let encryptedData = data.encryptDESCBC(key: paddedKeyData, iv: paddedIVData) else {
            return nil
        }
        
        return encryptedData.safeBase64EncodedString
    }
    
    // 将加密后的Base64字符串解密 - 使用DES/CBC/PKCS7Padding
    public func decryptDESCBCToData(key: String, iv: String) -> Data? {
        guard let data = Data(base64Encoded: self),
              let keyData = key.data(using: .utf8),
              let ivData = iv.data(using: .utf8) else {
            return nil
        }
        
        // 确保密钥和IV长度正确
        let paddedKeyData = keyData.count < kCCKeySizeDES ?
            keyData.padding(toLength: kCCKeySizeDES, withPad: 0) :
            keyData.prefix(kCCKeySizeDES)
        
        let paddedIVData = ivData.count < kCCBlockSizeDES ?
            ivData.padding(toLength: kCCBlockSizeDES, withPad: 0) :
            ivData.prefix(kCCBlockSizeDES)
        
        guard let decryptedData = data.decryptDESCBC(key: paddedKeyData, iv: paddedIVData) else {
            return nil
        }
        return decryptedData
    }
    
    public func decryptDESCBC(key: String, iv: String) -> String? {
        guard let decryptedData = decryptDESCBCToData(key: key, iv: iv) else {
            return nil
        }
        
        return String(data: decryptedData, encoding: .unicode)
    }
}

// 数据填充扩展
extension Data {
    func padding(toLength length: Int, withPad pad: UInt8) -> Data {
        var result = self
        while result.count < length {
            result.append(pad)
        }
        return result
    }
}

