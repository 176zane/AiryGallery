//
//  Model.swift
//  SwiftyTiger
//
//  Created by liyang on 2024/4/7.
//

import Foundation
import UIKit

/// https://wiki.3g.net.cn/pages/viewpage.action?pageId=25200387#tiger-协议-1.基础数据（相当于gomo统计SDK-19协议）

extension Tiger {
    enum PN: Int, CustomStringConvertible {
        case one = 1, two, three, four, five, six, ten = 10
        
        var gomoNo: Int {
            switch self {
            case .one: return 19
            case .two: return 45
            case .three: return 105
            case .four: return 101
            case .five: return 59
            case .six: return 104
            case .ten: return 29
            }
        }
        var name: String {
            switch self {
            case .one: return "基础数据"
            case .two: return "推广数据"
            case .three: return "广告行为"
            case .four: return "用户行为"
            case .five: return "用户支付订阅"
            case .six: return "用户AB服务"
            case .ten: return "gopush推送协议"
            }
        }
        
        var description: String {
            return "\(rawValue).\(name)\(gomoNo)协议"
        }
    }
}

public class BaseModel {
    /// 日志序列
    let pn: Tiger.PN
    /// 客户端日志打印时间；格式：2018-02-26 12:00:02；默认转换成中国时区
    let ct: String = Tiger.chineseDateTime
    /// AppID
    let pi: String = Tiger.appID
    /// 用户唯一标识 UUID
    let ui: String = Tiger.uuid
    /// SIM卡里的国家代码，无SIM卡时，取手机系统语言里面的国家代码，CN（全部小写）
    let sm: String = Tiger.countryCode ?? ""
    
    fileprivate var internal_opcode: String? { nil }
    init(pn: Tiger.PN) {
        self.pn = pn
    }
}
public class BasicModel: BaseModel {
    /// IDFA（苹果广告ID，保持原生态，无特殊格式要求）
    let ai: String = Tiger.idfa
    
    private var at: String = Tiger.subAid
    /// at上传abtest的id，没有可以传1
    public var abtestID: String {
        get { at }
        set { at = newValue }
    }
    
    /// 产品发行版本号
    let vc: String = Tiger.appBuild
    /// 产品发行版本名
    let vn: String = Tiger.appVersion
    
    private var ch: Int = 1
    /// ch渠道 默认1
    public var channel: Int {
        get { ch }
        set { ch = newValue }
    }
}
 


/// 1. 基础数据（相当于gomo统计SDK-19协议）
public final class TigerModel1: BasicModel {
    /// 用户手机操作系统的版本信息，如android-2.3.7
    let os: String = "iOS" + UIDevice.current.systemVersion
    /// 用户手机ROM信息；此信息应是ROM的详细信息，如MIUI.2.8.24
    let rm: String = "iOS"
    /// 用户手机型号#手机品牌，如GT-I9000#samsung（避免使用中文）
    let md: String = Tiger.deviceName
    /// 1：手机；2：平板
    let mp: Int = UIDevice.current.model == "iPad" ? 2 : 1
    /// 语言代码，2位小写，采用ISO 639-1标准，例如：en
    let la: String = Tiger.lowISO639LanguageCode
    
    private var uo: Int = 0
    /// uo累计用户打开次数（数据上传的时候统计汇总，即上一次上传时间到当前上传时间的打开次数和，上传后客户端清0重新计算
    public var openCount: Int {
        get { uo }
        set { uo = newValue }
    }
    private var re: String?
    /// re注册id（社交产品使用，没有留空即可）
    public var registerID: String? {
        get { re }
        set { re = newValue }
    }
    
    private var se: String?
    public enum Sex: String {
        case man = "0"
        case woman = "1"
        case unknown = "2"
    }
    /// se性别（社交产品使用，没有留空即可，0-男，1-女，2-第三性别）
    public var sex: Sex? {
        get { se.flatMap(Sex.init) }
        set { se = newValue?.rawValue }
    }
    public var te: String?
    /// te用户使用时长
    public var useInterval: String? {
        get { te }
        set { te = newValue }
    }
    /// te用户使用时长
    public var intUseInterval: Int? {
        get { se.flatMap(Int.init) }
        set { te = newValue.flatMap(String.init) }
    }
    /// te用户使用时长
    public var floatUseInterval: TimeInterval? {
        get { se.flatMap(TimeInterval.init) }
        set {
            guard let val = newValue else { se = nil; return }
            se = "\(Int(round(val)))"
        }
    }
    
    convenience init() {
        self.init(pn: .one)
    }
}

/// 2. 推广数据（相当于gomo统计SDK-45协议）
public final class TigerModel2: BasicModel {
    private var af: String = ""
    /// af AF明细 传appsflyer返回的map原始数据
    public var afData: String {
        get { af }
        set { af = newValue }
    }
    
    private var aa: String = ""
    /// aa AF Agency 传agency数据
    public var afAgency: String {
        get { aa }
        set { aa = newValue }
    }
    
    private var ga: String = ""
    /// ga GA参数部分链接，即从“utm_source=”开始到结束部分的链接
    public var gaLink: String {
        get { ga }
        set { ga = newValue }
    }
    
    private var re: String = ""
    /// re Referrer 传原始的referrer
    public var referrer: String {
        get { re }
        set { re = newValue }
    }
    
    convenience init() {
        self.init(pn: .two)
    }
}


/// 3. 广告行为数据（相当于gomo统计SDK-105协议）
public final class TigerModel3: BasicModel {
    private var ap: String?
    /// ap广告位id
    public var unitID: String? {
        get { ap }
        set { ap = newValue }
    }
    
    private var ad: String?
    /// ad二级广告位id
    public var secondaryUnitID: String? {
        get { ad }
        set { ad = newValue }
    }
    
    private var ac: String?
    /// ac位置id 默认为 广告位id_二级广告位id (用于后端控制系统,用来控制不同样式或者其他情 况)
    public var locationID: String? {
        get { ac }
        set { ac = newValue }
    }
    
    private var se: String?
    /// se统计事件 参考事件对应表 获取ab配置:ab_r
    public var event: String? {
        get { se }
        set { se = newValue }
    }
    
    private var sr: String = "1"
    /// sr事件结果
    public var result: String {
        get { sr }
        set { sr = newValue }
    }
    
    private var sa: Int?
    /// sa广告源(1.fb 2.admob)
    public var source: Int? {
        get { sa }
        set { sa = newValue }
    }
    
    private var pt: String?
    /// pt第三方变现广告id fbid admobid 等
    public var realizedID: String? {
        get { pt }
        set { pt = newValue }
    }
    
    fileprivate override var internal_opcode: String? { se }
    convenience init() {
        self.init(pn: .three)
        self.abtestID = Tiger.adAid
    }
}

/*
 t000 状态
 f000 展示
 c000 点击
 a000 一般是成功
 */

/// 4. 用户行为协议（相当于gomo统计SDK-101协议）
public class TigerModel4: BasicModel {
    private var op: String?
    /// op操作码(见操作码对应表)
    public var opcode: String? {
        get { op }
        set { op = newValue }
    }
    
    private var oj: String?
    /// oj统计对象
    public var object: String? {
        get { oj }
        set { oj = newValue }
    }
    
    private var ac: String?
    /// ac位置
    public var location: String? {
        get { ac }
        set { ac = newValue }
    }
    
    private var et: String?
    /// et入口
    public var entrance: String? {
        get { et }
        set { et = newValue }
    }
    
    private var sr: String = "1"
    /// sr操作结果(默认1)
    public var opResult: String {
        get { sr }
        set { sr = newValue }
    }
    
    private var tb: String?
    /// tb tab分类
    public var table: String? {
        get { tb }
        set { tb = newValue }
    }
    
    private var mk: String?
    /// mk备注
    public var remark: String? {
        get { mk }
        set { mk = newValue }
    }
    
    private var ob: String?
    /// ob关联对象
    public var assocObject: String? {
        get { ob }
        set { ob = newValue }
    }
    
    fileprivate override var internal_opcode: String? { op }
    required init() { super.init(pn: .four) }
    override init(pn: Tiger.PN) {
        super.init(pn: pn)
    }
}

/// 5. 用户支付订阅协议（相当于gomo统计SDK-59协议）
public final class TigerModel5: TigerModel4 {
    private var od: String = "2"
    /// od订单类型 1:普通购买，2:订阅
    public var orderType: String {
        get { od }
        set { od = newValue }
    }
    
    public var mk1: String?
    /// mk1备注1，预留字段1（自定义），字符长度不超过32
    public var remark1: String? {
        get { mk1 }
        set { mk1 = newValue }
    }
    public var mk2: String?
    /// mk2备注2，预留字段2（自定义），字符长度不超过32
    public var remark2: String? {
        get { mk2 }
        set { mk2 = newValue }
    }
    required init() { super.init(pn: .five) }
}

/// 6. 用户AB服务协议（相当于gomo统计SDK-104协议）
public final class TigerModel6: TigerModel4 {
    required init() { super.init(pn: .six) }
}


/// 10. gopush推送协议（相当于gomo统计SDK-29协议）
public final class TigerModel10: BaseModel {
    /// 厂商编号 1：huawei 2：xiaomi 3：vivo 4：oppo 5：iOS 6：firebase
    let fi = 5
    /// 时区信息
    let zo: String = Tiger.timeZone
    /// 语言代码，2位小写，采用ISO 639-1标准，例如：en
    let la: String = Tiger.lowISO639LanguageCode
    /// 用户手机操作系统的版本信息，如android-2.3.7
    let os: String = "iOS" + UIDevice.current.systemVersion
    /// 用户手机型号#手机品牌，如GT-I9000#samsung（避免使用中文）
    let md: String = Tiger.deviceName

    private var to: String = ""
    /// to token
    public var token: String {
        get { to }
        set { to = newValue }
    }
    
    required init() { super.init(pn: .ten) }
}

@dynamicMemberLookup
/// 用于实现链式调用
public struct Chain<Wrapper: AnyObject> {
    public let wrapper: Wrapper
    
    public init(_ wrapper: Wrapper) {
        self.wrapper = wrapper
    }
    
    public subscript<Value>(dynamicMember keyPath: ReferenceWritableKeyPath<Wrapper, Value>) -> (Value) -> Chain<Wrapper> {
        return {
            self.wrapper[keyPath: keyPath] = $0
            return self
        }
    }
}


let taskManager = Worker<Task>()
extension Chain where Wrapper: BaseModel {
    /// 开始上传
    public func upload() {
        let model = self.wrapper
        guard let text = Tiger.jsonString(of: Tiger.keyValues(of: model)), !text.isEmpty else {
            fatalError()
        }
        let task = Task(plaintext: text, pn: model.pn)
        task.opcode = model.internal_opcode
        taskManager.append(task)
    }
}
