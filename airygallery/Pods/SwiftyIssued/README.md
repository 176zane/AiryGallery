# SwiftyIssued

AT工作室下发库

## Usage

声明`AppDelegate`遵守`IssuedDelegate`协议，并在`application(_:didFinishLaunchingWithOptions:)`方法中调用`Issued.setup(...)`启动下发。`firebaseService` 为必传参数，由宿主项目实现 `FirebaseSDKServiceProtocol` 并注入（Example 工程可参考 `FirebaseSDKService.swift`）。宿主项目需自行引入 Firebase 依赖（Core / RemoteConfig / Analytics / Crashlytics）。

```Swift
extension AppDelegate: UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Override point for customization after application launch.
        
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = UINavigationController(rootViewController: ViewController())
        window.makeKeyAndVisible()
        self.window = window 
        launchIssued(launchOptions: launchOptions)
        return true
    }
}
import SwiftyTiger
import SwiftyIssued
extension AppDelegate {
    private func launchIssued(launchOptions: [UIApplication.LaunchOptionsKey: Any]?) {
        Issued.setup(self, isDev: true, timeoutInterval: 30, launchOptions: launchOptions, firebaseService: FirebaseSDKService())
    }
}
extension AppDelegate: IssuedDelegate {
    /// Tiger统计配置
    func tigerConfigFor(_ issued: Issued) -> Tiger.Config {
        .development
    }
    /// 配置买量方案
    func buyChannelSourceForIssued(_ issued: Issued) -> [BuyChannelSource] {
        if Tiger.isChinese { // 国内 AF+自研
            return [.AF(.development), .Self(.development)]
        } else { // 国外 AF+IP
            return [.AF(.development), .IP(.development)]
        }
    }
    /// 配置下发key及采用的下发方式
    func remoteConnfigForIssued(_ issued: SwiftyIssued.Issued, campaign: String, config: SwiftyIssued.RemoteConfig) {
        if Tiger.isChinese {
            config.sub("artplay_sub_1001_common", "artplay_sub_1001_common").ad("artplay_ad_1003", "artplay_ad_1004").useSelf(.development)// 使用自研服务器下发
        } else {
            config.sub("cfg_aipics_sub_buy", "cfg_aipics_sub_nature")
                .ad("cfg_aipics_ad_buy", "cfg_aipics_ad_nature")
                .useFirebase()// 使用firebase下发
        }
    }
    /// 获取到下发数据
    func issuedProcessDidFinish(_ data: IssuedData,
                                isTimeout: Bool,
                                isFirst: Bool) {
        guard isFirst else { return }
        /// 进入主界面
        Tiger.isFirstLaunch = false
        let tabVC = UITabBarController()
        window?.rootViewController = tabVC
    }
}
```

`IssuedDelegate`协议定义如下
```Swift
public protocol IssuedDelegate: AnyObject {
    /// 配置Tiger统计，必须实现
    func tigerConfigFor(_ issued: Issued) -> Tiger.Config
    
    /// ATT授权结束回调
    /// - Parameters:
    ///   - status: ATT权限状态
    ///   - isFirst: 是否是第一次请求ATT
    func didRequestTrackingAuthorizationStatus(_ status: ATT.AuthorizationStatus, isFirst: Bool)
    
    /// 网络可用发生变化时回调
    /// - Parameter isReachable: 网络是否可用
    func networkReachabilityStatusDidChange(_ isReachable: Bool)
    
    /// 首次网络可用时回调，并控制何时启动买量下发
    /// - Parameter launchIssue: 做完一些事情后调用此参数启动买量下发
    func onNetworkFirstReachable(_ launchIssue: @escaping () -> Void)
    
    /// 启动买量识别的同时是否启动firebase下发, 默认不启动
    func shouldFetchFirbaseConfigWhenLaunchIssue() -> Bool
    
    /// 需要支持的买量类型
    /// 优先级按照顺序依次递减，必须实现
    func buyChannelSourceForIssued(_ issued: Issued) -> [BuyChannelSource]
    
    /// 控制是否允许拿下发数据
    /// - Parameter isPaid: 是否是买量用户
    func shouldFetchRemoteConfig(_ isPaid: Bool) -> Bool
    
    /// 配置下发key，下发方式(使用firebase下发/自研服务器下发)等，必须实现
    func remoteConnfigForIssued(_ issued: Issued, campaign: String, config: RemoteConfig)
    
    /// 除非需要设定19协议的其他业务字段，否则不需要实现该方法
    ///
    /// - warning: 请不要调用model.upload()方法
    func willUpload19Statistis(_ model: Chain<TigerModel1>)
    
    /// 下发结束时调用
    /// - Parameters:
    ///   - data: 下发数据
    ///   - isTimeout: 是否是超时进入
    ///   - isFirst: 是否是首次回调此方法，方便判断是否进入主流程
    ///   必须实现
    func issuedProcessDidFinish(_ data: IssuedData, isTimeout: Bool, isFirst: Bool)
}
```
在调用`Issued.clear()`后可再次调用`Issued.start()`再此启动买量下发，不用卸载安装

还可通过`SwiftyIssued/IAP`方式安装子库，声明订阅配置模型遵守`IssuedPurchasableUnit`协议，在发起应用内购买及购买完成时内部会处理上传59协议及(AF,Firebase,自研)打点事件


主要流程
1. 配置Tiger库
2. 请求ATT权限
3. 监听网络状态
4. 根据买量识别方案开始识别买量身份
5. 根据下发配置获取远程下发配置并解析缓存

## Dependency

依赖下述库
```ruby
# json数据解析
ss.dependency 'SwifterKnife'
# 上传统计
ss.dependency 'SwiftyTiger'
# 自研买量识别及自研下发接口
ss.dependency 'SwiftyNetwork'

# AF买量识别
ss.dependency 'AppsFlyerFramework', '6.13.0'
  
# Firebase
ss.dependency 'Firebase/Core', '8.14.0'
# 数据下发
ss.dependency 'Firebase/RemoteConfig', '8.14.0'
# App分析
ss.dependency 'FirebaseAnalytics', '8.14.0'
# 崩溃统计
ss.dependency 'FirebaseCrashlytics','8.14.0'
```

## Installation

### CocoaPods
    
前期该库可能还不太稳定，更新较频繁，建议如下方式安装
    
```ruby
pod 'SwiftyIssued', :git => 'https://github.com/ATiOSGroup/SwiftyIssued.git', :branch => 'main'
```
待稳定后`pod 'SwiftyIssued'`

## Author

liyang, 18616562401@163.com

## License

SwiftyIssued is available under the MIT license. See the LICENSE file for more info.
