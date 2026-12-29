//
//  VrfService.swift
//  SwiftyNetwork-Example
//
//  Created by 李阳 on 2024/4/12.
//

import Foundation
import SwiftyNetwork
import SwiftyTiger
import SwifterKnife
/*
 https://wiki.3g.net.cn/pages/viewpage.action?pageId=35325635#id-买量识别-API接口-3、事件上报（ISO1818005）
 
 
 https://wiki.3g.net.cn/pages/viewpage.action?pageId=126124171
 */
class ServiceBase: ServiceType {
    var domain: String
    var path: String
    var prodKey: String
    var accessKey: String
    var desKey: String
    
    var tag: String? = "[Issued]"
    
    init(domain: String, path: String, prodKey: String, accessKey: String, desKey: String) {
        self.domain = domain
        self.path = path
        self.prodKey = prodKey
        self.accessKey = accessKey
        self.desKey = desKey.paddingTo4
    }
    
    var query: [String : Any]? {
        ["requesttime": Device.timestamp]
    }
    
    var bodyParam: [String: Any] = [:]
    var extendedParam: [String : Any] {
        [:]
    }
    var paramter: [String : Any]? {
        let param: [String: Any] = ["prodKey": prodKey, "phead": vrfDevices]
        return param + bodyParam + extendedParam
    }
    func fillHeader(_ header: inout Header, toBeSigned string: () -> String) {
        header[.xCrypto] = "des"
        header[.xSignature] = HMAC.sign(message: string, with: accessKey)
    }
    
    func encryptBodyData(_ data: Data) throws -> Data? {
        guard let res = data.encrypt(keyData: desKey.utf8Data)?.base64EncodedString(options: .lineLength64Characters).utf8Data else {
            throw Crypto.Error.encrypt
        }
        return res
    }
    
    func decryptResponseData(_ data: Data) throws -> Data? {
        guard let str = String(data: data, encoding: .utf8) else {
            throw Crypto.Error.decrypt
        }
        guard let plan = str.safeBase64DecodedData?.decrypt(keyData: desKey.utf8Data) else {
            throw Crypto.Error.decrypt
        }
        return plan
    }
}



// MARK: - Vrf
class VrfService: ServiceBase {
    
    /// https://wiki.3g.net.cn/pages/viewpage.action?pageId=35325635#id-%E4%B9%B0%E9%87%8F%E8%AF%86%E5%88%AB-API%E6%8E%A5%E5%8F%A3-1%E3%80%81%E4%B9%B0%E9%87%8F%E6%9D%A5%E6%BA%90%E8%AF%86%E5%88%AB%EF%BC%88ISO1818002%EF%BC%89
    /// 通过geoip服务（https://geoip6.gomo.com/）获取ipv6地址，使用返回内容的query字段
    var geoip6: String? = nil
    /// 获取本机的ipv6地址，如：240e:338:7215:9ff0:7a60:5bff:fee2:996d
    var inet6: String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>? = nil

        if getifaddrs(&ifaddr) == 0 {
            var ptr = ifaddr
            while ptr != nil {
                defer { ptr = ptr!.pointee.ifa_next }

                let interface = ptr!.pointee

                // 检查接口是否为 ipv6
                let addrFamily = interface.ifa_addr.pointee.sa_family
                if addrFamily == UInt8(AF_INET6) {

                    // 获取接口名称
                    let name = String(cString: interface.ifa_name)
                    print("Interface name: \(name)")

                    // 排除回环地址
                    if name == "lo0" || name == "utun" {
                        continue
                    }

                    // 转换IPv6地址
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    let saLen = socklen_t(interface.ifa_addr.pointee.sa_len)
                    if getnameinfo(interface.ifa_addr, saLen, &hostname, socklen_t(hostname.count), nil, socklen_t(0), NI_NUMERICHOST) == 0 {
                        address = String(cString: hostname)
                        break
                    }
                }
            }
            freeifaddrs(ifaddr)
        }
        //"inet6":"fe80::1cdd:e06d:4dd2:df69%pdp_ip0"  去除%及之后的部分
        if let a = address {
            let parts = a.components(separatedBy: "%")
            let result = parts[0]
            return result
        }
        return address
    }
    
    override var extendedParam: [String : Any] {
        var param: [String: Any] = [:]
        if let geoip6 = geoip6, !geoip6.isEmpty {
            param["geoip6"] = geoip6
        } else {
            return param
        }
        //
        if let inet6 = inet6, !inet6.isEmpty {
            param["inet6"] = inet6
        }
        return param
    }
    
    func preprocessResponseObject(_ object: [String : Any], _ handled: inout Bool) -> Result<[String : Any], ServiceInternalError> {
        let json = JSON(object)
        let status = json["status"].intValue
        guard status == 1 else {
            return .failure(.init(code: json["code"].int ?? status, message: json["msg"].string ?? "unknown"))
        }
        return .success(object.filter(keys: "status", "msg", "code"))
    }
}



// MARK: - Elephant
class ElephantService: ServiceBase {
    func preprocessResponseObject(_ object: [String : Any], _ handled: inout Bool) -> Result<[String : Any], ServiceInternalError> {
        let json = JSON(object)
        let code = json["errorCode"].stringValue
        guard code == "0", let _ = json["data"].int else {
            return .failure(.init(code: code, message: json["message"].string ?? "unknown"))
        }
        return .success(object.filter(keys: "errorCode", "message"))
    }
}

public protocol ServiceConfigable {}
public class ServiceConfig: ServiceConfigable {
    public var domain: String
    public var prodKey: String
    public var accessKey: String
    
    var path: String { "" }
    var desKey: String { "" }

    public required init(domain: String, prodKey: String, accessKey: String) {
        self.domain = domain
        self.prodKey = prodKey
        self.accessKey = accessKey
    }
}
extension ServiceConfigable where Self: ServiceConfig {
    static func development(_ domain: String) -> Self {
        .init(domain: domain,
              prodKey: "JJTB8LCZ7H64D56DLHGCEZ9C",
              accessKey: "1Y0JKWZIPVF0TEQ0L1VN221H10WDN2HJ")
    }
}

/**
 买量识别-API服务器配置
 
 https://wiki.3g.net.cn/pages/viewpage.action?pageId=35325635#id-买量识别-API接口-3
 
 每个该子类型都相当于一个买量识别-API接口
 */
public class VrfServiceConfig: ServiceConfig {
    override var desKey: String { "5NDZOADK" }
    /// 买量互补方案启用 IPv6， 默认为NO
    public var enableIPv6: Bool = false
    /// 买量互补方案Geoip API URL
    public var geoipAPIURL: String?
    /// 通过geoip服务（https://geoip6.gomo.com/）获取ipv6地址，使用返回内容的query字段
    var geoip6: String? = nil
    
    var service: VrfService {
        let service = VrfService(domain: domain, path: path, prodKey: prodKey, accessKey: accessKey, desKey: desKey)
        service.geoip6 = geoip6
        return service
    }
}
extension ServiceConfigable where Self: VrfServiceConfig {
    public static var development: Self {
        let dev = development("https://vrf-stage.3g.cn")
        dev.enableIPv6 = true
        dev.geoipAPIURL = "https://geoip6.gomo.com/"
        return dev
    }
}

/// 自研买量来源识别接口
public final class SelfBuyChannelConfig: VrfServiceConfig {
    override var path: String { "ISO1818002" }
    
    /// 事件上报接口
    var eventUploadService: VrfService {
        let vrf = VrfService(domain: domain, path: "ISO1818005", prodKey: prodKey, accessKey: accessKey, desKey: desKey)
        vrf.tag = "[LogEvent]"
        return vrf
    }
}


/**
 elephant-API服务器配置
 
 https://wiki.3g.net.cn/pages/viewpage.action?pageId=126124171
 
 每个该子类型都相当于一个elephant-API接口
 */
public class ElephantServiceConfig: ServiceConfig {
    override var desKey: String { "5NDZOELE" }
    
    var service: ElephantService {
        .init(domain: domain, path: path, prodKey: prodKey, accessKey: accessKey, desKey: desKey)
    }
}
extension ServiceConfigable where Self: ElephantServiceConfig {
    public static var development: Self {
        development("http://elephant-api.newpopjoint.com")
    }
}
/// IP库 用户类型获取
public final class IPBuyChannelConfig: ElephantServiceConfig {
    override var path: String { "ISO1819001" }
}
