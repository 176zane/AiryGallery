# SwiftyIAP

AT工作室订阅应用内购买库

## Usage

定义商品ID，遵守`ProductIDRepresentable`协议，生成`SwiftyIAP<P: ProductIDRepresentable>`实例对象即可
```Swift
import SwiftyIAP

enum ProductID: String, CaseIterable, ProductIDRepresentable {
    var isTrial: Bool {
        switch self {
        case .weeklyTrial, .monthlyTrial: return true
        default: return false
        }
    }
    // 周无试用
    case weekly = "com.as.face.test.weekly"
    // 周有试用
    case weeklyTrial = "com.as.face.test.weekly.1"
    // 月无试用
    case monthly = "com.as.face.test.monthly"
    // 月有试用
    case monthlyTrial = "com.as.face.test.monthly.1"
    
    // 非消耗型 永久型
    case lifetime = "aipics_lifetime_pro_test2"
    // 非消耗型 永久型
    case natureLifetime = "aipics_lifetime_29.99_test"
    
    // 消耗型
    case credits50 = "aipics_50credits_normal_test"
    case credits100 = "aipics_100credits_normal_test"
    case credits50Pro = "aipics_50credits_pro_test"
    case credits100Pro = "aipics_100credits_pro_test"
     
    var productType: ProductType {
        switch self {
        case .weekly, .weeklyTrial, .monthly, .monthlyTrial:
            return .subscription
        case .lifetime, .natureLifetime:
            return .nonConsume
        case .credits50, .credits100, .credits50Pro, .credits100Pro:
            return .consume
        }
    }
}
// com.as.face.test包名时
let IAP = SwiftyIAP<ProductID>(itunesConfig: .development,
                               ipayConfig: .development,
                               paygatewayConfig: .development)
```

`ProductIDRepresentable`定义
```Swift

/// 商品类型
public enum ProductType {
    /// 消耗型
    case consume
    /// 非消耗型
    case nonConsume
    /// 订阅-自动续期型
    case subscription
}

public protocol ProductIDRepresentable: Hashable, RawRepresentable, CaseIterable where RawValue == String, AllCases == [Self] {
    
    var productType: ProductType { get }
    
    /// 是否是试用，这个是上传统计所要求实现的
    var isTrial: Bool { get }
}
```
Swift的枚举很适合用来实现此协议。

### 初始化
```Swift
/// 初始化
/// - Parameters:
///   - itunesConfig: 苹果校验配置
///   - ipayConfig: 订阅服务接口配置
///   - paygatewayConfig: 支付网关接口配置
public init(itunesConfig: iTunesConfig,
            ipayConfig: IPayliteConfig,
            paygatewayConfig: PaygatewayConfig) 
```
初始化成功后，在有网时，内部会自动获取所有商品，校验本地订单，上传收据

### 获取商品
```Swift
/// 获取商品信息
/// - Parameters:
///   - productIds: 要获取商品的商品id
///   - callback: 获取完成的回调
public func retrieveProducts(_ productIds: [P] = P.allCases, callback: @escaping (QueryProductsResult, Double) -> Void) 
public typealias QueryProductsResult = Result<(products: [String: SKProduct], invalidProductIDs: [String]), SKError>

callback回调参数
$0包含获取到的商品字典和无效的商品ID及错误SKError，$1表示耗时
```

### 购买商品
```swift
/// 购买商品
/// - Parameters:
///   - productID: 商品ID
///   - onGotProduct: 获取到对应商品时调用
///   - config: 即将发起购买时调用，用来配置SKMutablePayment的其他属性
///   - phaseClosure: 购买阶段发生变化时调用
///   - completion: 购买完成时调用
public func purchase(_ productID: P,
                     onGotProduct: ((SKProduct) -> Void)? = nil,
                     config: PaymentConfigClosure? = nil,
                     phaseClosure: PurchasePhaseDetailClosure? = nil,
                     completion: @escaping PurchaseCompletionDetailClosure)

/// 购买阶段闭包定义
public typealias PurchasePhaseDetailClosure = (_ phase: PurchasePhase, _ cost: Double) -> Void
public typealias PurchaseInfo = (transaction: SKPaymentTransaction, product: SKProduct)
public enum PurchasePhase: CustomStringConvertible {
    /// 获取到预支付订单接口生成的交易订单号
    case generateTranID(_ tranID: String, _ product: SKProduct)
    /// 交易状态变为purchasing
    case purchasing(_ info: PurchaseInfo)
    /// 弹出系统弹窗,可能有多次，index表示弹出次数
    case willPresentSheet(_ index: Int, _ info: PurchaseInfo)
    /// 关闭系统弹窗,可能有多次，index表示弹出次数
    case didDismissSheet(_ index: Int, _ info: PurchaseInfo)
    /// 交易状态变为purchased
    case purchased(_ info: PurchaseInfo)
    /// 购买失败
    case failed(_ error: SKError, _ info: PurchaseInfo)
}

/// 购买完成闭包定义
public typealias PurchaseCompletionDetailClosure = (_ result: PurchaseResult,
                                                    _ cost: Double) -> Void
public enum PurchaseResult {
    /// 商品id无效
    case invalidProductID(_ id: String)
    /// 获取商品时出错
    case retriveProduct(_ error: SKError)
    /// 可能是生成预支付订单接口出错
    case request(_ error: Swift.Error, _ product: SKProduct)
    /// 购买成功
    case purchased(_ item: ReceiptItem, _ info: PurchaseInfo)
    /// 过期
    case expired(_ item: ReceiptItem, _ info: PurchaseInfo)
    /// 取消购买
    case cancelled(_ info: PurchaseInfo)
    // 苹果验证出错
    case verify(_ error: Swift.Error, _ info: PurchaseInfo)
    /// storekit内部错误
    case failed(_ error: SKError, _ info: PurchaseInfo)
}
```

### 恢复购买
```swift
/// 恢复购买
/// - Parameters:
///   - applicationUsename: applicationUsename
///   - completion: 恢复购买完成的回调
public func restore(_ applicationUsename: String = "",
                    completion: @escaping (RestoreResult, Double) -> Void)
                    
public enum RestoreResult { 
    /// 恢复购买成功
    /// - Parameters:
    ///   - normal: 恢复购买成功的订阅类商品
    ///   - expires: 过期订阅类商品
    ///   - purchases: 恢复购买成功的购买(即消耗及非消耗)型商品
    case restored(_ normal: [ReceiptItem],
                  _ expires: [ReceiptItem],
                  _ purchases: [ReceiptItem])
    case nothingToRestore
    // 可能是生成预支付订单接口出错/或者苹果验证出错
    case request(_ error: Swift.Error)
    case failed(_ error: SKError)
}
```

### 其他
```swift
/// 清除订阅信息
public func clear() 
/// 是否订阅
public var isSubscribed: Bool 

/// 订阅状态发生改变时发出的通知
public var subscriptionStateDidChangeNotification: Notification.Name 
/// 交易支付队列监听到自动续费订单且验证成功发出的通知
public var didRenewBackgroundNotification: Notification.Name 
/// 交易支付队列监听到购买型订单且验证成功发出的通知
public var didResumePurchaseNotification: Notification.Name

```

## Dependency

依赖下述库
```ruby
s.dependency 'SwiftyNetwork' # 订阅服务接口/支付网关接口
s.dependency 'SwiftyTiger' # 上传统计/追加网络可用任务
```

## Installation

### CocoaPods
    
前期该库可能还不太稳定，更新较频繁，建议如下方式安装
    
```ruby
pod 'SwiftyIAP', :git => 'https://github.com/ATiOSGroup/SwiftyIAP.git', :branch => 'main'
```
待稳定后`pod 'SwiftyIAP'`

## Author

liyang, 18616562401@163.com

## License

SwiftyIAP is available under the MIT license. See the LICENSE file for more info.
