//
//  Utils.swift
//  SwiftyIssued
//
//  Created by 李阳 on 2024/4/17.
//

import Foundation
import SwiftyTiger
import SwiftyNetwork 

extension GomoError {
    var stringCode: String {
        switch self {
        case .af(let aFError):
            return "af_error"
        case .ret1(let code, let msg):
            return "\(code)"
        case .ret2(let code, let msg):
            return code
        }
    }
}

extension Double: ATExtended {}
public extension ATExtension where ExtendedType == Double {
    var cost: CFTimeInterval {
        CACurrentMediaTime() - type
    }
    
}
public extension Double {
    var sec: String {
        "\(Int(Darwin.round(self)))"
    }
    var msec: String {
        "\(Int(Darwin.round(self * 1000)))"
    }
}

extension Bool: ATExtended {}
public extension ATExtension where ExtendedType == Bool {
    var oj: String {
        type ? "1" : "0"
    }
}

import SwifterKnife
public enum Utils {
    static func log(_ content: @autoclosure () -> String) {
        guard let f = Tiger.logWay?.Func else { return }
        f("\(content())")
    }
    public static func trace(_ content: @autoclosure () -> String) {
        log("[Issued] \(content())")
    }
    public static func logEvent(_ content: @autoclosure () -> String) {
        log("[LogEvent] \(content())")
    }
    
    static var hasRequestNetwork: Bool {
        get {
            KVStore["Issued_hasRequestNetwork"] ?? false
        }
        set {
            KVStore["Issued_hasRequestNetwork"] = newValue
        }
    }
    
    
    static func isGASource(_ source: String) -> Bool {
        source.inArray(["bytedance_int",
                        "bytedanceglobal_int",
                        "unityads_int",
                        "applovin_int",
                        "chartboosts2s_int",
                        "ironsource_int",
                        "adcolony_int",
                        "tapjoy_int",
                        "mi",
                        "qutoutiao_int",
                        "sinaweibo_int",
                        "haha1-oaid-mate30",
                        "haha1-oaid-mate20",
                        "tencent_int",
                        "baidusearch_int",
                        "kuaishou_int",
                        "snapchat_int",
                        "appia_int",
                        "baiduxinxiliu_int"])
    }
}
