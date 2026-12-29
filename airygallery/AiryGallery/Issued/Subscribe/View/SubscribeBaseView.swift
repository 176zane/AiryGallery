//
//  SubscribeBaseView.swift
//  VideoCutter
//
//  Created by 李阳 on 2021/8/24.
//  Copyright © 2021 gomo. All rights reserved.
//

import UIKit
import SwiftyTiger
import SwifterKnife
import SwiftyIssued
import SnapKit

class SubscribeBaseView: UIView {
    override init(frame: CGRect) {
        fatalError("init(frame:) has not been implemented")
    }
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    convenience init(cfg: SubscribeCfg) {
        self.init(cfg: cfg, frame: .zero)
    }
    init(cfg: SubscribeCfg, frame: CGRect) {
        subCfg = cfg
        super.init(frame: frame)
        setupBody()
        setup()
    }
    
    let subCfg: SubscribeCfg

    /// 试用开关、扣款时间和套餐价格用系统字体。
    /// 这些句子里混着商店返回的货币符号、本地化日期和多语言后缀，Nunito 盖不住。
    /// 字号只在这里做一次 `.fit`，调用处不要再套。
    static func planFont(size: CGFloat) -> UIFont {
        .systemFont(ofSize: size.fit, weight: .medium)
    }
    
    func reload(with cfg: SubscribeCfg) {
        
        startCountdownTimer()
        if IAP.product(for: .weekly) == nil {
            // 没有商品信息，先拉取商品信息
            Console.trace(" 未获取到商品价格 稍后展示 style\(cfg.style) 订阅页")
            HUD.Loading.showSmallWithoutTip()
            
            IAP.retrieveProducts { [weak self] result in
                HUD.Loading.dismiss()
                
                guard let self = self else { return }
                self._reload(with: cfg)
                
                if case .failure = result {
                    self.showAlert(title: "subscribe_requestProduct_fail".aglocal, subTitle: "", needDetain: false)
                    return
                }
                self.reloadProductPriceInfo()
            }
        }else {
            _reload(with: cfg)
        }
        
    }
    
    private func _reload(with cfg: SubscribeCfg) {
        if cfg.auto_sub, let id = cfg.auto_sku_list.first {
            DispatchQueue.main.async {
                self.purchase(id, auto: true)
            }
        }
        
    }
    
    func startCountdownTimer() {
        closeButton.isHidden = true
        let cfg = subCfg
        let countdown = cfg.Close_countdown
        if countdown > 0 {
            closeButton.isHidden = true
            DispatchQueue.main.after(TimeInterval(countdown)) { [weak self] in
                self?.closeButton.isHidden = false
            }
        }else {
            closeButton.isHidden = false
        }
    }
    
    func reloadProductPriceInfo() {
        
    }
    
    
    /// 订阅统计
    /// - Parameters:
    ///   - op: 操作码(见操作码对应表)
    ///   - oj: 统计对象
    ///   - tb: tab分类 不传默认订阅配置样式
    private func track(op: Statistics.Operation, oj: String = "", tb: String? = nil) {
        let mk = Issued.mediaSource ?? ""
        let cfg = subCfg
        let et = "\(cfg.scene.subEntrance)"
        Statistics.opcode(op).object(oj)
            .table(tb ?? "\(subCfg.style)")
            .remark(mk).entrance(et)
            .assocObject("\(cfg.aid)").upload4()
    }
    
    func purchase(_ productId: IAP.ProductID, auto: Bool = false) {
        let idString = productId.rawValue
        if auto {
            track(op: .f000("sub_auto"), oj: idString, tb: "")
        } else {
            // 3
            track(op: .c000("sub_button"), oj: idString)
        }
        Console.trace("SubscribeBaseView will purchase \(idString)")
        HUD.Loading.showSmallWithoutTip()
        
        let entrance = subCfg.scene.subEntrance
        
        Statistics.willPurchase(subCfg: subCfg,
                                entrance: entrance,
                                productId: productId)
        DispatchQueue.main.after(2) {
            // 4
            self.track(op: .f000("sub_system"), oj: idString)
        }
        IAP.purchaseProduct(with: productId.rawValue) { result in
            HUD.Loading.dismiss()
            switch result {
            case let .purchased(item: item):
                Console.trace("purchase success \(idString)", tag: .subscribe)
                // 5
                self.track(op: .a000("sub_success"), oj: idString)
                Statistics.didPurchase(subCfg: self.subCfg,
                                       entrance: entrance,
                                       productId: productId,
                                       receipt: item)
                self.dismiss(true)
            case .cancelled:
                self.track(op: .a000("sub_fail"), oj: idString)
                Statistics.failPurchase(subCfg: self.subCfg,
                                        entrance: entrance,
                                        productId: productId)
                if auto { return }
                
                let show = self.showDetainIfNeeded()
                if !show {
                    self.closeButton.isHidden = false
                }
            default:
                self.track(op: .a000("sub_fail"), oj: idString)
                Statistics.failPurchase(subCfg: self.subCfg,
                                        entrance: entrance,
                                        productId: productId)
                self.showAlert(title: "subscribe_buy_fail".aglocal, subTitle: "")
            }
        }
    }
    
    func restorePurchase() {
        // 7
        track(op: .c000("sub_restore"), tb: "")
        HUD.Loading.showSmallWithoutTip()
        
        
        IAP.restorePurchases { result in
            HUD.Loading.dismiss()
            
            switch result {
            case .purchased:
                self.dismiss(true)
            case .expired:
                self.showAlert(title: "subscribe_restore_fail".aglocal, subTitle: "")
            default:
                self.showAlert(title: "subscribe_restore_fail".aglocal, subTitle: "")
            }
        }
    }
    
    
    func showAlert(title: String, subTitle: String, needDetain: Bool = true) {
        let alertController = UIAlertController(title: title, message: subTitle, preferredStyle: .alert)
        let okAction = UIAlertAction(title: "common_ok".aglocal, style: .default) { [weak self] _ in
            SubManager.window.rootViewController = nil
            if needDetain {
                self?.showDetainIfNeeded()
            }
        }
        alertController.addAction(okAction)
        
        // 创建一个临时的 UIWindow 来展示 alert
        let rootVC = UIViewController()
        rootVC.view.backgroundColor = .clear
        SubManager.window.rootViewController = rootVC
        // 延迟一下确保 window 已经完全显示
        DispatchQueue.main.async {
            rootVC.present(alertController, animated: false)
        }
    }
    
    private var isDetainPresented = false
    @discardableResult
    private func showDetainIfNeeded() -> Bool {
        if isDetainPresented { return false }
        let flag = DetainManager.show(with: subCfg, on: self) { [unowned self] purchased in
            if purchased {
                self.dismiss(true)
            }else {
                self.dismiss(false)
            }
        }
        isDetainPresented = flag
        return flag
    }
    
    @objc func closeButtonDidClick() {
        // 6
        track(op: .c000("sub_shut"), oj: "1")
        if isDetainPresented {
            dismiss(false)
            return
        }
        showDetainIfNeeded()
        if !isDetainPresented {
            dismiss(false)
        } 
    }
    
    func dismiss(_ purchased: Bool) {
        removeFromSuperview()
        dismissClosure?(purchased)
        dismissClosure = nil
    }
    func show(on view: UIView,
              dismiss: ((Bool) -> Void)? = nil) {
        reload(with: subCfg)
        reloadProductPriceInfo()
        frame = view.bounds
        view.addSubview(self)
        dismissClosure = dismiss
        
        // 2
        track(op: .f000("sub_show"))
        let oj = subCfg.sku_list.map(\.rawValue).joined(separator: "#")
        let et = "\(subCfg.scene.subEntrance)"
        let aid = "\(subCfg.aid)"
        Tiger.begin5("f000")
            .object(oj)
            .entrance("\(et)")
            .table("\(subCfg.style)")
            .remark(aid).upload()
    } 
    deinit {
        Console.log("\(type(of: self)) deinit")
    } 
     
    var purchaseId: IAP.ProductID? {
        nil
    }
    
    private var dismissClosure: ((Bool) -> Void)?
    var closeButton: UIButton!
    private(set) unowned var scrollView: UIScrollView!
    private(set) unowned var contentView: UIView!
}

extension SubscribeBaseView {
    @objc func restorePurchaseButtonDidClick() {
        restorePurchase()
    }
    @objc func startPurchase() {
        guard let id = purchaseId else { return }
        purchase(id)
    }
    @objc func showTerm() {
        Link.terms.open()
    }
    @objc func showPrivacy() {
        Link.privacy.open()
    }
}

extension SubscribeBaseView {
    @objc func setup() {
        closeButton = UIButton().then {
            $0.setImage(UIImage(named: "ic_sub_close"), for: .normal)
            $0.addTarget(self, action: #selector(closeButtonDidClick), for: .touchUpInside)
            addSubview($0)
            $0.snp.makeConstraints { make in
                make.leading.equalTo(18.fit)
                make.centerY.equalTo(Screen.safeAreaT + 22.fit)
                make.width.height.equalTo(26.fit)
            }
        } 
    }
    
    @objc func setupBody() {
        backgroundColor = .white
        scrollView = UIScrollView().then { s in
            s.showsVerticalScrollIndicator = false
            s.showsHorizontalScrollIndicator = false
            s.contentInsetAdjustmentBehavior = .never
            s.bounces = false
            addSubview(s)
            s.snp.makeConstraints { make in
                make.edges.equalToSuperview()
            }
        }
        contentView = UIView().then {
            scrollView.addSubview($0)
            $0.snp.makeConstraints { make in
                make.edges.equalTo(scrollView)
                make.width.equalToSuperview()
            }
        }
    }
}

