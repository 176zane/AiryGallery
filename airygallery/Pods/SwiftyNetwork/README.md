# SwiftyNetwork

AT工作室网络请求库

## Usage

声明一个网络请求接口符合`ServiceType`协议，即可调用此协议扩展的`request`方法实现网络请求，`ServiceType`协议定义如下
```Swift
public protocol AppIDProvider {
    /// appID，用于设置请求头X-Source
    var appID: String { get }
}
public extension AppIDProvider {
    var appID: String { Tiger.appID }
}
public protocol ServiceType: AppIDProvider {
    /// 请求域名，必须实现
    var domain: String { get }
    /// 请求路径，必须实现
    var path: String { get }
    /// 请求方法，默认post
    var method: HTTPMethod { get }
    /// 请求超时时间
    var timeoutInterval: TimeInterval? { get }
    /// 控制日志输出的组成选项，
    var logOptions: LogOptions { get }
    /// 日志标签
    var tag: String? { get }
    
    /// 填充请求头
    func fillHeader(_ header: inout Header, toBeSigned string: () -> String)
    /// 请求参数参数
    var query: [String: Any]? { get }
    
    /// 公共请求参数，比如设置device
    var commonParamter: [String: Any] { get }
    /// 单独的请求参数
    var paramter: [String: Any]? { get }
    
    /// 加密请求请求数据
    func encryptBodyData(_ data: Data) throws -> Data?
    /// 解密响应数据
    func decryptResponseData(_ data: Data) throws -> Data?
    /// 处理响应数据，默认返回.success(object)
    func preprocessResponseObject(_ object: [String: Any], _ handled: inout Bool) -> Result<[String: Any], ServiceInternalError>
} 

public extension ServiceType {
    var method: HTTPMethod { .post }
    var timeoutInterval: TimeInterval? { nil }
    
    var logOptions: LogOptions { .all }
    var tag: String? { nil }
    
    func fillHeader(_ header: inout Header, toBeSigned string: () -> String) {}
    var query: [String: Any]? { nil }
    
    var commonParamter: [String: Any] { [:] }
    var paramter: [String: Any]? { nil }
    
    func encryptBodyData(_ data: Data) throws -> Data? { data }
    func decryptResponseData(_ data: Data) throws -> Data? { data }
    func preprocessResponseObject(_ object: [String: Any], _ handled: inout Bool) -> Result<[String: Any], ServiceInternalError> {
        .success(object)
    }
}

extension ServiceType { 
    @discardableResult
    public func request(params: [String: Any]? = nil,
                        timeout: TimeInterval? = nil,
                        completion: @escaping (Response) -> Void) -> Cancellable {
        return Provider.request(self,
                                params: params,
                                timeout: timeout,
                                completion: completion)
    }
}
```

网络请求由`Provider`实现，返回的`Cancellable`实例便于取消该网络请求。
`Provider`可统一配置请求超时时间，优先级顺序 `request方法timeout参数 > ServiceType协议实现的timeoutInterval > Provider的timeoutInterval属性`
`request方法params参数，ServiceType协议的paramter参数和commonParamter参数共同合并成为最终的请求参数`

`Response`定义如下
```Swift
public struct Response {
    public let request: URLRequest?
    public let result: Result<[String: Any], GomoError>
    /// 请求耗时
    public let duration: TimeInterval
    public let response: HTTPURLResponse?
}
```

下面以支付网关生成预订单接口为例掩饰如何使用

```Swift
enum PaygateServer: ServiceType {
    case preorder
    
    var domain: String {
        "http://paygateway.stage.gomo.com"
    }
    
    var path: String {
        "/api/v2/ios/preorder"
    }
    
    var query: [String : Any]? {
        ["client_id": clientID,
         "timestamp": Device.timestamp]
    }
    func fillHeader(_ header: inout Header, toBeSigned string: () -> String) {
        header[.xSignature] = HMAC.sign(message: string, with: "45EvPNpXljNBbfCSbFGkIRzoFgO0nR2S")
        header[.xCrypto] = "des"
        header[.xAccountId] = clientID
    }
    var paramter: [String : Any]? {
        ["tran_purpose": "VCOIN_RECHARGE",
         "amount": 1,
         "product_id": "aipics_50credits_normal_test",
         "body": "VCOIN_RECHARGE"]
    }
    var commonParamter: [String : Any] {
        ["device": Device.paygateway()]
    }
    
    func encryptBodyData(_ data: Data) throws -> Data? {
        data.encrypt(keyData: des.base64EncodedData)
    }
    func decryptResponseData(_ data: Data) throws -> Data? {
        data.decrypt(keyData: des.base64EncodedData)
    }
    /*
     {"error_result":{"error_code":"SUCCESS","error_msg":"SUCCESS"},"tran_id":"122024050714174601006896210085","pay_method":"IN_APP_PRODUCT_PURCHASE","partner":{}}
     */
    func preprocessResponseObject(_ object: [String : Any], _ handled: inout Bool) -> Result<[String : Any], ServiceInternalError> {
        guard let result = object["error_result"] as? [String: Any],
              let code = (result["error_code"] as? String)?.lowercased() else {
            return .failure(.init(code: "Invalid format", message: "invalid response format"))
        }
        if code == "success" {
            handled = true
            var json = object
            json.removeValue(forKey: "error_result")
            return .success(json)
        }
        let msg = (result["error_msg"] as? String) ?? code
        return .failure(.init(code: code, message: msg))
    }
    
    private var clientID: String {
        "face_test"
    }
    private var des: String {
        "ipJ7PoDQuYwqCePH".paddingTo4
    }
}
```
Swift的枚举特别适合用来实现`ServiceType`协议，每个`case`代表一个接口，更多示例请参看`SwiftyNetwork-Example`工程`Services`目录 
`Crypto`定义了常用的加解密方法
`Devcies`定义了常用的`devices`参数

## Dependency
依赖`SwiftyTiger` 

用来获取uuid，appID，及Alamofire

## Installation

### CocoaPods
    
前期该库可能还不太稳定，更新较频繁，建议如下方式安装
    
```ruby
pod 'SwiftyNetwork', :git => 'https://github.com/ATiOSGroup/SwiftyNetwork.git', :branch => 'main'
```
待稳定后`pod 'SwiftyNetwork'`

## Author

liyang, 18616562401@163.com

## License

SwiftyNetwork is available under the MIT license. See the LICENSE file for more info.
