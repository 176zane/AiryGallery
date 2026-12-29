//
//  AppDelegate.swift
//  AiryGallery
//
//  Created by ybw on 2026/10/9.
//

import UIKit
import SwifterKnife
import SwiftyTiger
import SwiftyIssued

@main
class AppDelegate: UIResponder, UIApplicationDelegate {


    /// 主 window，启动后承载 `MainTabBarController`
    var window: UIWindow?
    
    static var shared: AppDelegate? {
        UIApplication.shared.delegate as? AppDelegate
    }
    var launchingVC: LaunchingVC? = nil
    
    // 标记是否已切换到 tabbar 页
    var didEnterMain = false
    /// 是否已经执行过一次主流程(限制多次买量带来的多次回调)
    private var isMainProgressDone = false
    
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Figma 设计稿基准宽 402，与 .fit 适配对齐
        UIDesignReference.stander = .iPhone12
        setupWindow()
        setupLaunchingVC()
        appConfig()

        // 启动下发
        Issued.setup(self, isDev: App.isDevelopment, timeoutInterval: 30, launchOptions: launchOptions, firebaseService: FirebaseSDKService())
        //
        let tb = App.isFirstLaunch ? "1" : "0"
        Statistics.opcode(.t000("app_launch_time")).entrance("start").table(tb).upload4()
        
        // 已授权时注册 PhotoKit 变更监听；预热 Cleanup 分析器以挂上变更重扫
        PhotoLibraryPermission.startMonitoringIfAuthorized()
        // 预热清理分析器，让相册变更监听挂上后可以重扫
        _ = CleanScanEngine.shared
        return true
    }

    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey : Any] = [:]) -> Bool {
        Issued.BDAAnylyseDeeplinkClickid(with: url)
        return true
    }
    
    func applicationDidEnterBackground(_ application: UIApplication) {
        Statistics.opcode("t000_app_quit").upload4()
    }
    
    func applicationWillTerminate(_ application: UIApplication) {
        Statistics.opcode("t000_app_quit").upload4()
    }
    
    func applicationDidBecomeActive(_ application: UIApplication) {
        NotificationCenter.default.post(name: .appDidBecomeActive, object: nil)
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        NotificationCenter.default.post(name: .appWillEnterForeground, object: nil)
    }
    
}

// MARK: - Window

extension AppDelegate {
    private func setupWindow() {
        window = UIWindow()
        window?.backgroundColor = .white
        window?.frame = UIScreen.main.bounds
        window?.makeKeyAndVisible()
    }
    
    private func setupLaunchingVC() {
        let vc = LaunchingVC()
        vc.stageCallBack = { [weak self] force in
            guard let weakSelf = self else { return true }
            return weakSelf.firstLaunchEnter(force: force)
        }
        window?.rootViewController = vc
        launchingVC = vc
    }
    
    /**
     * 播动画（约20s）分4段，每次分段结束判断是否进入下一流程
     *
     * @param force 动画已经播放结束，需要强制进入下一流程
     *
     * @return 是否成功进入下一流程
     */
    private func firstLaunchEnter(force: Bool) -> Bool {
        if (force) {
            _firstLaunchEnter()
            return true
        }
        guard isMainProgressDone else { return false }
        _firstLaunchEnter()
        return true
    }
    
    private func _firstLaunchEnter() {
        // 已订阅 直接进入首页
        if IAP.isPurchased {
            enterMainPage()
            return;
        }
        showSubPage(scene: .firstLaunch)
    }
    
    /**
     * 次启进入主界面
     */
    private func secondLaunchEnter() {
        guard  let launchingVC = window?.rootViewController as? LaunchingVC else { return }
        guard !launchingVC.isNoNetwork else { return }
        
        // 已订阅 直接进入首页
        if IAP.isPurchased {
            enterMainPage()
            return;
        }
        
        // 统计
        showSubPage(scene: .secondLaunch)
    }
    
    private func showSubPage(scene: SubscribeScene) {
        guard SubManager.canOpen(scene) else {
            enterMainPage()
            return
        }
        SubManager.show(from: scene) { [weak self] _ in
            self?.enterMainPage()
        }
    }
    private func enterMainPage() {
        guard !didEnterMain else { return }
        didEnterMain = true
        let tabbarVC = MainTabBarController()
        window?.rootViewController = tabbarVC
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            NotificationCenter.default.post(name: .didEnterMainPage, object: nil)
            App.isFirstLaunch = false

        }
        
    }
}
// MARK: - 全局通知

extension Notification.Name {
    /// 应用激活（含首次启动与从后台恢复）
    static let appDidBecomeActive = Notification.Name("appDidBecomeActive")
    /// 应用即将进入前台
    static let appWillEnterForeground = Notification.Name("appWillEnterForeground")
    /// 完成启动/引导并进入主页（用于评分弹窗等延后触发）
    static let didEnterMainPage = Notification.Name("didEnterMainPage")
}

extension AppDelegate {
    private func appConfig() {
        Console.logEnable = App.logEnable
        Tiger.logWay = App.logEnable ? .oslog : nil
        // 清除 SwifterKnife Lan 旧缓存，避免首次误判为 en 后永久锁死
        UserDefaults.standard.removeObject(forKey: "CurrentLanguageCodeKey")
    }
    
}
extension AppDelegate: IssuedDelegate {
    func tigerConfigFor(_ issued: Issued) -> Tiger.Config {
        return .target
    }
    
    func requestUMPAlert(_ complete: ((Bool, Bool) -> ())?) {
        // 不弹 UMP 弹窗
        complete?(true, false)
    }
    
    /// ATT授权结束回调
    /// - Parameters:
    ///   - status: ATT权限状态
    ///   - isFirst: 是否是第一次请求ATT
    func didRequestTrackingAuthorizationStatus(_ status: ATT.AuthorizationStatus, isFirst: Bool) {
       
    }
    
    /// 网络可用发生变化时回调
    /// - Parameter isReachable: 网络是否可用
    func networkReachabilityStatusDidChange(_ isReachable: Bool) {
        launchingVC?.networkReachable(isReachable)
    }
    
    
    /// 首次网络可用时回调，并控制何时启动买量下发
    /// - Parameter launchIssue: 做完一些事情后调用此参数启动买量下发
    func onNetworkFirstReachable(_ launchIssue: @escaping () -> Void) {
//        Statistics.opcode("f000_start_app").upload4()
        // 提前申请阿里云临时凭证
//        AliyunBucket.requestConfig()
        launchIssue();
        if App.isFirstLaunch {
//            DispatchQueue.main.after(0.1) { [weak self] in
                launchingVC?.playFirstLaunchVideo()
//            }
        }
    }
    
    /// 需要支持的买量类型
    /// 优先级按照顺序依次递减，必须实现
    func buyChannelSourceForIssued(_ issued: Issued) -> [BuyChannelSource] {
        return [.AF(.target), .IP(.target)]
    }
    
    /// 控制是否允许拿下发数据
    /// - Parameter isPaid: 是否是买量用户
    func shouldFetchRemoteConfig(_ isPaid: Bool) -> Bool {
        true
    }

    /// 配置下发key，下发方式(使用firebase下发/自研服务器下发)等，必须实现
    func remoteConnfigForIssued(_ issued: Issued, campaign: String, config: RemoteConfig) {
        let subPaidKey = "airy_dy_buy"
        let subNormalKey = "airy_dy_nat"
        let ratePaidKey = "airy_pf_buy"
  
        // 不推国内，无需自研下发配置
        let _ = config.sub(subPaidKey, subNormalKey)
            .rating(ratePaidKey, "")//.autoWay(App.isDevelopment ? .development : .distributed)
    }
    
    
    /// 下发结束时调用
    /// - Parameters:
    ///   - data: 下发数据
    ///   - isTimeout: 是否是超时进入
    ///   - isFirst: 是否是首次回调此方法，方便判断是否进入主流程
    ///   必须实现
    func issuedProcessDidFinish(_ data: IssuedData, isTimeout: Bool, isFirst: Bool) {
        IssuedManager.shared.update(data)
        // 广告比买量快的场合
        // 限制执行一次 + 广告逻辑完成后
        guard !isMainProgressDone else {
            return
        }
        isMainProgressDone = true
        
        if !App.isFirstLaunch {
            // 非首启，直接走非首启进入订阅页和主页流程
            // 首启在播放首启动画和视频过程中，每隔一段时间判断 isMainProgressDone 的状态，只有当 isMainProgressDone 为 true 时，才进行首启进入订阅页和主页的流程
            secondLaunchEnter()
        }
    }
    
    func shouldFetchSelfConfigWhenLaunchIssue() -> Bool {
        return true
    }

    func shouldFetchFirbaseConfigWhenLaunchIssue() -> Bool {
        return true
    }
    
    func recognizeRequestTimeOut() -> RecognizeRequestTimeOut? {
        .timeOut13s
    }
}

protocol Choosable {
    static var development: Self { get }
    static var distributed: Self { get }
}
extension Choosable {
    static var target: Self {
        return App.isDevelopment ? .development : .distributed
    }
}


// MARK: - 统计配置
extension Tiger.Config: Choosable {
    public static var distributed: Self {
        .init(appID: App.disAppID,
              desKey: "TK59Z18Y",
              serverURL: "http://s.airygallery.com/e/airygallery/d734b2051994490eac62be5c5cbbeb48/")
    }
}

// MARK: - 买量识别配置
// AF
extension AFDevKey: Choosable {
    static var distributed: AFDevKey {
        .init(rawValue: "fumwJzNhLZWyAuBbqBerQe")
    }
}


// 自研买量识别 & IP买量识别 通用配置
extension ServiceConfig {
    static func dis(_ domain: String) -> Self {
        .init(domain: domain,
              prodKey: "W6NKMFOR9TUFPABIEZCR2A0S",
              accessKey: "EN4ZR7904JL0TRNSVJMM4Z7D")
    }
}

// 自研买量识别配置
extension VrfServiceConfig: Choosable {
    static var distributed: Self {
        let distribute = Self.dis("https://vrf.airygallery.com")
        let dis = distribute as VrfServiceConfig
        dis.enableIPv6 = true
        dis.geoipAPIURL = "https://geoip.airygallery.com/"
        return distribute
    }
}

// IP买量识别配置
extension ElephantServiceConfig: Choosable  {
    static var distributed: Self {
//        return .dis("http://elephant-api.litegalleryapp.com")
        return .dis("http://elephant-api.airygallery.com")
    }
}


/// 不推国内，无需自研下发配置
// MARK: - 自研下发配置
//fileprivate extension RemoteConfig.SelfParam {
//    static var distributed: Self {
//        .init(domain: "https://atcf.usdget.com",
//              apiKey: "vgufxAJqGushKiNolcbIhrMYr",
//              signatureKey: "ZGFTazHFCrPEAJjSBzuMbkzVkwvLOnJc")
//    }
//}
