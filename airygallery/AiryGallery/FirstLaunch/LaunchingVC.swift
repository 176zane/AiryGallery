//
//  LaunchingVC.swift
//  AiStylist
//
//  Created by xuqisheng on 2025/5/28.
//

import UIKit
import Lottie
import SwifterKnife
import SnapKit
import SwiftyTiger

class LaunchingVC: UIViewController {
    
    static var launchVideoDuration: TimeInterval = 20.0
    
    /// 首起流程，引导视频播放间隔回调
    /// 启动后开始身份识别获取配置，延时5s后启动拉广告（当前有下发就用下发，没有就用本地配置）
    /// 启动开始播动画（约20s）分4段，每次分段结束判断是否走后续流程判断
    /// 判断配置是否获取成功，广告任务结束（加载结束或者加载失败）
    /// 仅当配置获取成功且广告加载任务结束时，不再播放下段直接进入后续流程，否则播放下段动画
    /// 后续流程：如果有广告展示，展示广告，关闭广告后进入订阅流程，无广告展示，直接进入订阅流程
    var stageCallBack: ((Bool) -> Bool)?
    
    // 是否处于无网络状态
    private(set) var isNoNetwork: Bool = false
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        view.backgroundColor = .bg
        
        loadingView = LaunchLoadingView().then {
            view.addSubview($0)
            $0.snp.makeConstraints { make in
                make.edges.equalToSuperview()
            }
        }
        
        firstLaunchVideoView = LocalPlayerView(filename: "firstLaunchVideo").then {
            $0.loop = false
            $0.isMuted = true
            $0.isHidden = true
            $0.backgroundColor = .white
            view.addSubview($0)
            $0.snp.makeConstraints { make in
                make.edges.equalToSuperview()
            }
        }
        
        firstLaunchLottieView = LottieAnimationView(lottie: .firstLaunch).then {
            $0.isHidden = true
            $0.loopMode = .playOnce
            view.addSubview($0)
            $0.snp.makeConstraints { make in
                make.edges.equalTo(firstLaunchVideoView)
            }
        }
        
        
        // noNetWorkView
        noNetWorkView = NoNetworkView().then {
            view.addSubview($0)
            $0.isHidden = true
            $0.onOpenSettings = { [weak self] in
                self?.openSystemSettings()
            }
            $0.snp.makeConstraints { make in
                make.edges.equalToSuperview()
            }
        }
    }
    
    func networkReachable(_ reachable: Bool) {
        noNetWorkView.isHidden = reachable
        isNoNetwork = !reachable
        // 引导动画加在这层下面。断网时把这页挪到最前，避免按钮被挡住。
        if !reachable {
            view.bringSubviewToFront(noNetWorkView)
        }
    }

    /// 打开系统设置里本 App 的页面。iOS 不允许直接跳到无线局域网开关。
    /// 网络恢复后仍由原来的可达性通知把这页收掉，继续启动。
    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString),
              UIApplication.shared.canOpenURL(url) else {
            print("[Launch] 无法打开系统设置")
            return
        }
        UIApplication.shared.open(url, options: [:]) { opened in
            if !opened {
                print("[Launch] 系统设置没有打开")
            }
        }
    }
    
    
    
    func playFirstLaunchVideo() {
        firstLaunchVideoView.isHidden = false
        firstLaunchLottieView.isHidden = false
        firstLaunchVideoView.play()
        firstLaunchLottieView.play()
        // 访问首启动画
        Statistics.opcode(.f000("first_launch")).upload4()
        startTimer()
    }
    
    private func stopPlayFirstLaunchVideo() {
        firstLaunchVideoView.pause()
        firstLaunchLottieView.stop()
        firstLaunchVideoView.isHidden = true
        firstLaunchLottieView.isHidden = true
    }
    
    
    private func startTimer() {
        let callbackTimeNodes = [3.0, 8.0, 10.8, 14.7, Self.launchVideoDuration]
        let objs = ["Start_animation_3s", "Start_animation_8s", "Start_animation_10.8s", "Start_animation_15s", "Start_animation_20s"]
       
        zip(callbackTimeNodes, objs).forEach {
            let delay = $0.0
            let op = "f000_\($0.1)"
            let playEnd = (delay == callbackTimeNodes.last!)
            DispatchQueue.main.after(delay) { [weak self] in
                guard let weakSelf = self else { return }
                guard !weakSelf.didFinishedGuide else { return }
                let needStop = (weakSelf.stageCallBack?(playEnd)) ?? false
                
                Statistics.opcode(op).upload4()
                
                if needStop {
                    weakSelf.didFinishedGuide = true
                    weakSelf.stopPlayFirstLaunchVideo()
                }
            }
        }
    }
    
    private var loadingView: LaunchLoadingView!
    private var noNetWorkView: NoNetworkView!
    /// 首启引导动画&视频
    private var firstLaunchVideoView: LocalPlayerView!
    private var firstLaunchLottieView: LottieAnimationView!
    private var didFinishedGuide: Bool = false
}

class LaunchLoadingView: BaseView {
    // MARK: - Properties
    private var backgroundIv: UIImageView!
    private var appIconImageView: UIImageView!
    private var appNameLabel: UILabel!
    private var descriptionLabel: UILabel!
    private var animationView: LottieAnimationView!
    
    // MARK: - Setup
    override func setup() {
        backgroundColor = .white
        // 添加背景
        setupBackgroundIv()
        
     
        // 加载动画
        setupAnimationView()
    }
    
    private func setupBackgroundIv() {
        backgroundColor = .white
        backgroundIv = UIImageView()
        backgroundIv.image = UIImage(named: "luanch")
        backgroundIv.contentMode = .scaleAspectFill
        addSubview(backgroundIv)

        backgroundIv.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
        }
    }
    

    


    
    private func setupAnimationView() {
        animationView = LottieAnimationView(lottie: .gcdloading)
        animationView.loopMode = .loop
        addSubview(animationView)
        animationView.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            //make.centerY.equalToSuperview()
            make.bottom.equalTo(-(Screen.safeAreaB + 50.fit))
            make.size.equalTo(CGSize(width: 100.fit, height: 100.fit))
        }
        animationView.play()
    }
}

