# SwiftyTiger
AT工作室Tiger统计上传库

## Usage

### 上传Tiger统计

#### Wiki: [Tiger统计协议文档](https://wiki.3g.net.cn/pages/viewpage.action?pageId=25200387#tiger-协议-1.基础数据（相当于gomo统计SDK-19协议）)


1. 初始化
```Swift
let config = Config(appID: "xxx",
                  desKey: "xxx",
                  serverURL: "http://xxx")
Tiger.setup(with: config)

// com.as.face.test包名时可直接
Tiger.setup(with: .development)
``` 

2. 日志输出
```swift
public enum LogWay {
    /// 12:01:11.607 [Tiger] this is a print log
    /// 在Xocde控制台能完全展示，Console不展示
    case print
    /// 2024-04-23 12:01:11.614397+0800 SwiftyTiger-Example[45735:1853775] [Tiger] this is a nslog log
    /// 过长时Xcode控制台和Console应用展示不完整
    case nslog
    /// 2024-04-23 12:01:11.615147+0800 SwiftyTiger-Example[45735:1853775] [Tiger] this is a oslog log
    /// 过长时(比nslog长)Xcode控制台和Console应用展示不完整，有macos版本限制
    case oslog
}
public static var logWay: LogWay? = .print

Tiger.log("this is a log")
```
默认输出方式为print，可设置为nslog，oslog，nil(表示关闭日志输出)，对依赖`SwiftyTiger`的库也有效

3. 上传统计
```swift
/// 1.基础数据（相当于gomo统计SDK-19协议）
Tiger.begin1().sex(.man).useInterval("80").upload()

/// 2.推广数据（相当于gomo统计SDK-45协议）
Tiger.begin2("af").afAgency("aa").gaLink("ga").referrer("re").upload()

/// 3.广告行为数据（相当于gomo统计SDK-105协议）
Tiger.begin3("se").unitID("ap").upload()

/// 4.用户行为协议（相当于gomo统计SDK-101协议）
Tiger.begin4("f000_app_launch").entrance("et101").table("save101").upload()

/// 5.用户支付订阅协议（相当于gomo统计SDK-59协议）
Tiger.begin5("f000_pay_success").entrance("et59").orderType("od").upload()

/// 6.用户AB服务协议（相当于gomo统计SDK-104协议）
Tiger.begin6("a000_home_page").entrance("et104").table("save104").upload()

/// 10. gopush推送协议（相当于gomo统计SDK-29协议）
Tiger.begin10("token").upload()
```
形式`Tiger.beginX("property0")...upload()`，
`X`表示协议序号，
`...`表示可配置的字段，不限调用顺序；具体参考协议文档或者`Model.swift`文件相应的`TigerModelX`模型定义

4. 上传统计后的日志
```
2024-05-20 11:20:42.209221+0800 SwiftyTiger-Example[52365:1680978] [Tiger] 统计4.用户行为101协议 f000_app_launch body:{"ai":"9C7AC5E2-41EB-40F0-8FB2-B781AD579C8C","at":"999999","ch":1,"ct":"2024-05-20 11:20:39","et":"et101","op":"f000_app_launch","pi":"1456725818","pn":4,"sm":"cn","sr":"1","tb":"save101","ui":"11FF74E3-C870-47FA-8559-B79DD7984657","vc":"1","vn":"1.0"} 上传成功-{"sc":"SUCCESS"}
```

**注意点**
应用程序声明周期内 必须调用一次`Tiger.startListenIfNeeded()`监听网络后才会上传统计


**Example**
```swift
extension AppDelegate: UIApplicationDelegate { 
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        ATT.requestAuthorization { status, isFirst in }
        
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = UINavigationController(rootViewController: ViewController())
        window.makeKeyAndVisible()
        self.window = window
        
        Tiger.logWay = .nslog
        Tiger.setup(with: .development)
        Tiger.startListenIfNeeded()
    }
}
```

### 工具功能

因为我们工作室基本所有应用及其他私有库都需要上传统计，所以一些便捷的功能放在此库中较为合适，提供不限于下述功能:

1. 提供网络监听
    ```swift
    Tiger.startListenIfNeeded()
    // 该方法返回bool值，true表示第一次监听网络，false表示已监听过网络
    // 网络可用状态发生变化后会发出 Tiger.networkReachableDidChangeNotification 通知
    ```
2. 判断当前网络是否可用
    ```swift
    Tiger.isNetworkReachable
    ```
3. ATT权限请求
    在开始上传统计前，最好已经请求过ATT权限。`SwiftyIssued`内部会请求ATT，如没使用该库则需手动请求一次
    ```swift
    ATT.requestAuthorization { status, isFirst in }
    ```

4. 一些属性
   ```swift
   Tiger.isFirstLaunch // 是否是首次启动，在合适时机(比如进入主页)，请主动设置此值为false
   
   Tiger.uuid // 用户唯一标识，同ui参数
   Tiger.clearUUID // 清空用户唯一标识
   Tiger.idfa // 苹果广告ID，同ai参数
   Tiger.clearUUID // 清空苹果广告ID
   
   Tiger.subAid /// 订阅aid
   Tiger.adAid/// 广告aid
   
   Tiger.isChinese // 是否是国区
   Tiger.languageCode
   Tiger.appVersion
   Tiger.appBuild
   ```
5. 一些方法
    ```swift
    Tiger.json(from: "") 
    Tiger.json(from: Data()) //转json
    
    Tiger.jsonData(of: dict/array)// 转json Data
    Tiger.jsonString(of dict/array) // 转json字符串
    
    Tiger.keyValues(of: model) // 利用 Mirror 获取模型所有的键值对
    
    Tiger.clear() // 清除uuid，idfa，首次启动标识
    Tiger.clearAll() // 清除keychain所有存储，首次启动标识
    ``` 
6. **KeyChain**
    
    内置了以appID为service的KeyChanin实例对象`Tiger.keychain`，`uuid, idfa`都是使用keychain存储，项目中不用再引入其他keychain存储库
    ```swift
    /// 增
    Tiger.keychain.setPassword(uuid, for: account)
    /// 删
    Tiger.keychain.deletePassword(for: account) 
    /// 改
    Tiger.keychain.setPassword(uuid, for: account)
    /// 查
    Tiger.keychain.password(for: account)
    ```
    
7. **Database数据库**

    内置线程完全的数据库工具类`Database`，继承`DBRecord`即可使用少量的数据语句实现模型的增删改查。
    `JobHandleable`协议搭配`Worker<J: JobHandleable>`即可轻松实现 把任务写入本地，后台线程不断的取出任务，执行任务，根据执行结果删除/重试任务 这一通用的任务处理模式，`SwiftyTiger/SwiftyIssued/SwiftyIAP`内部均有使用， 可参考相关源码的实现。开发者们不用再引入类似FMDabase这样的第三方库了

8. **KVStore**

    使用SQL存储简单的键值对数据，为减轻`UserDefault`而设计，使用更简单，线程安全。主要API
    ```Swift
    @discardableResult
    public static func removeAll() -> Bool 
    @discardableResult
    public static func remove(key: String) -> Bool 
    @discardableResult
    public static func remove(keys: [String]) -> Bool 
    /// 存储/获取遵守Codable的数据
    public static subscript<T: Codable>(key: String) -> T? { get set }
    // 存储json数据 [Any]/[String: Any]
    public static subscript<T>(json key: String) -> T? { get set }
    ```


## Dependency
依赖`Alamofire`


## Installation
    
### CocoaPods
    
前期该库可能还不太稳定，更新较频繁，建议如下方式安装
    
```ruby
pod 'SwiftyTiger', :git => 'https://github.com/ATiOSGroup/SwiftyTiger.git', :branch => 'main'
```
待稳定后`pod 'SwiftyTiger'`
    
## Author

liyang, 18616562401@163.com

## License

SwiftyTiger is available under the MIT license. See the LICENSE file for more info.
