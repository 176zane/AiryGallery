//
//  SceneDelegate.swift
//  AiryGallery
//
//  iOS 27 起必须走场景生命周期，否则用新 SDK 编出来的 App 启动就崩。
//  窗口在这里创建，才能跟着 iPhone Duo 的折叠换尺寸。
//  买量、统计、相册预热仍留在 AppDelegate，那些是进程级的，不跟某一个窗口走。
//

import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    /// 和 AppDelegate.window 是同一个实例。HUD 仍从 AppDelegate 拿窗口。
    var window: UIWindow?

    func scene(_ scene: UIScene,
               willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else {
            print("[Scene] 连上的不是窗口场景，启动页没有挂上")
            return
        }
        guard let appDelegate = UIApplication.shared.delegate as? AppDelegate else {
            print("[Scene] AppDelegate 不存在，窗口无法交给启动流程")
            return
        }
        appDelegate.connect(windowScene: windowScene)
        window = appDelegate.window
    }
}
