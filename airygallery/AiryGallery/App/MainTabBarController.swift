//
//  MainTabBarController.swift
//  AiryGallery
//
//  底部悬浮 Tab（Figma nav bar）：Sky / Yearbook / Clean。
//  一级页前置常显；二级页沉到导航容器下面，被页面盖住。
//  侧滑返回时不把真底栏提前露出来，而是把快照钉在正在滑入的一级页上，
//  手势完成后再换成可点击的真底栏；取消则快照消失，底栏继续藏在下面。
//

import UIKit
import SnapKit
import SwifterKnife

final class MainTabBarController: UITabBarController {

    private let customBar = AGCustomTabBar()
    /// push / pop 动画进行中。这段时间不能改层级，否则侧滑一动手势底栏就会整条露出来。
    private var isTransitioning = false
    /// 钉在一级页上、跟着页面一起位移的底栏快照
    private var tabSnapshot: UIView?

    override var selectedIndex: Int {
        didSet {
            customBar.selectItem(at: selectedIndex, animated: false)
            if !isTransitioning { syncTabBarPresentation() }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        suppressSystemTabBar()
        setupViewControllers()
        setupCustomBar()
        // 设计稿当前停在清理页
        selectedIndex = IssuedManager.shared.subModel.cleantab == 0 ? 0 : 2
        customBar.selectItem(at: selectedIndex, animated: false)
        syncTabBarPresentation()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidEnterMainPage),
            name: .didEnterMainPage,
            object: nil
        )
        
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        suppressSystemTabBar()
        // 系统 Tab 藏掉后，页面有时仍停在底栏上方。铺满之后，蒙层上半段才能透出内容。
        if !isTransitioning, let page = selectedViewController?.view, page.frame != view.bounds {
            page.frame = view.bounds
        }
        // 转场中不改层级，避免侧滑被 layout 打断后底栏提前出现
        if !isTransitioning {
            syncTabBarPresentation()
        }
    }

    private func suppressSystemTabBar() {
        tabBar.isHidden = true
        tabBar.alpha = 0
        tabBar.isTranslucent = true
        tabBar.isUserInteractionEnabled = false
    }

    private func setupViewControllers() {
        let sky = NavigationController(rootViewController: SkyHomeController())
        let yearbook = NavigationController(rootViewController: YearbookController())
        let clean = NavigationController(rootViewController: CleanHomeController())
        for nav in [sky, yearbook, clean] {
            nav.setNavigationBarHidden(true, animated: false)
            // 底栏显隐由转场代理决定，不能在 willShow 里按栈深度直接显示
            nav.delegate = self
        }
        viewControllers = [sky, yearbook, clean]
    }

    private func setupCustomBar() {
        customBar.onSelect = { [weak self] index in
            guard let self else { return }
            // 点的是当前页不算切换。启动时的默认页也不走这里。
            if index != self.selectedIndex, let page = Statistics.HomePage(rawValue: index + 1) {
                Statistics.trackHomeTab(page)
            }
            self.selectedIndex = index
        }
        // 始终留在层级里。二级页靠沉到底下来藏住，这样侧滑时还能截到快照。
        view.addSubview(customBar)
        customBar.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
        }
    }

    /// 按当前选中导航栈同步底栏层级，并给一级页留出底部空隙。
    private func syncTabBarPresentation() {
        guard let nav = selectedViewController as? UINavigationController else { return }
        applyRootTabInset(in: nav)
        updateTabBarZOrder(showInFront: nav.viewControllers.count <= 1)
    }

    /// 一级页预留底栏高度。关掉隐式动画，避免 inset 跟着侧滑一起把首页往上收。
    private func applyRootTabInset(in nav: UINavigationController) {
        UIView.performWithoutAnimation {
            let inset = customBar.contentInset(forBottomSafeArea: view.safeAreaInsets.bottom)
            guard let root = nav.viewControllers.first else { return }
            var didChange = false
            if root.additionalSafeAreaInsets.bottom != inset {
                root.additionalSafeAreaInsets.bottom = inset
                didChange = true
            }
            for vc in nav.viewControllers.dropFirst() where vc.additionalSafeAreaInsets.bottom != 0 {
                vc.additionalSafeAreaInsets.bottom = 0
                didChange = true
            }
            if didChange {
                root.view.layoutIfNeeded()
            }
        }
    }

    /// 一级页：底栏置顶可点。二级页：沉到导航下面，被全屏页面盖住，而不是直接隐藏。
    private func updateTabBarZOrder(showInFront: Bool) {
        customBar.isHidden = false
        customBar.isUserInteractionEnabled = showInFront
        if showInFront {
            view.bringSubviewToFront(customBar)
        } else {
            view.sendSubviewToBack(customBar)
        }
    }

    /// 把底栏截图钉在 host 底部，跟着 host 做 push / pop 位移。
    /// pop 回一级时真底栏在导航下层，需要 afterScreenUpdates 才能截到；
    /// 从一级 push 出去时必须传 false，否则截图会把底栏拉到最前闪一帧。
    private func pinTabBarSnapshot(to host: UIViewController, afterScreenUpdates: Bool) {
        removeTabBarSnapshot()
        customBar.layoutIfNeeded()
        guard let snap = customBar.snapshotView(afterScreenUpdates: afterScreenUpdates) else { return }
        let height = max(customBar.bounds.height, AGCustomTabBar.barHeight.fit)
        snap.frame = CGRect(x: 0,
                             y: host.view.bounds.height - height,
                             width: host.view.bounds.width,
                             height: height)
        snap.autoresizingMask = [.flexibleWidth, .flexibleTopMargin]
        snap.isUserInteractionEnabled = false
        host.view.addSubview(snap)
        tabSnapshot = snap
    }

    private func removeTabBarSnapshot() {
        tabSnapshot?.removeFromSuperview()
        tabSnapshot = nil
    }
}

// MARK: - 导航转场
// MARK: - 进入主页后评分引导
extension MainTabBarController {
    /// 收到 `didEnterMainPage` 通知后延迟 3 秒尝试弹出评分引导；
    /// `RatingManager.show` 内部会自行校验频次/开关等限制条件，不满足时静默跳过。
    @objc private func handleDidEnterMainPage() {
     
        DispatchQueue.main.after(3.0) { [weak self] in
            guard self != nil else { return }
            RatingManager.show(from: .cleanupSubClose)
        }
    }
}
extension MainTabBarController: UINavigationControllerDelegate {

    func navigationController(_ navigationController: UINavigationController,
                              willShow viewController: UIViewController,
                              animated: Bool) {
        applyRootTabInset(in: navigationController)
        // willShow 时栈已经是目标栈：只剩一个控制器表示正在回到一级页
        let showingRoot = navigationController.viewControllers.count <= 1

        guard animated, let coordinator = navigationController.transitionCoordinator else {
            isTransitioning = false
            removeTabBarSnapshot()
            updateTabBarZOrder(showInFront: showingRoot)
            return
        }

        isTransitioning = true

        if showingRoot {
            // 侧滑或按钮返回一级：快照跟着一级页从左侧进来，真底栏继续沉在下面
            if let root = coordinator.viewController(forKey: .to) {
                pinTabBarSnapshot(to: root, afterScreenUpdates: true)
            }
            updateTabBarZOrder(showInFront: false)
        } else if let from = coordinator.viewController(forKey: .from),
                  from === navigationController.viewControllers.first {
            // 从一级推进二级：先在底栏还在最前时截图，再沉下去，避免中间空一帧
            pinTabBarSnapshot(to: from, afterScreenUpdates: false)
            updateTabBarZOrder(showInFront: false)
        } else {
            // 二级页之间跳转，两端都没有底栏
            updateTabBarZOrder(showInFront: false)
        }

        coordinator.animate(alongsideTransition: nil) { [weak self] context in
            guard let self else { return }
            self.removeTabBarSnapshot()
            self.isTransitioning = false
            // 侧滑取消时栈仍停在二级，不能把底栏提前放出来
            let showInFront = context.isCancelled
                ? navigationController.viewControllers.count <= 1
                : showingRoot
            self.applyRootTabInset(in: navigationController)
            self.updateTabBarZOrder(showInFront: showInFront)
        }
    }

    func navigationController(_ navigationController: UINavigationController,
                              didShow viewController: UIViewController,
                              animated: Bool) {
        // 转场回调没走到时兜底恢复；正常完成时由上面的 completion 负责
        if !isTransitioning {
            removeTabBarSnapshot()
            applyRootTabInset(in: navigationController)
            updateTabBarZOrder(showInFront: navigationController.viewControllers.count <= 1)
        }
        navigationController.interactivePopGestureRecognizer?.isEnabled = true
    }
}

// MARK: - 悬浮底栏

final class AGCustomTabBar: UIView {

    var onSelect: ((Int) -> Void)?

    /// 底栏总高度，固定，不再叠加 Home Indicator
    static let barHeight: CGFloat = 114
    /// 胶囊顶边距
    private let pillTop: CGFloat = 18
    private let pillHeight: CGFloat = 72
    /// 三个 tab 在胶囊内的左右留白。高亮按这个内容区居中，而不是按整条胶囊三等分。
    private let itemInset: CGFloat = 16
    private let highlightWidth: CGFloat = 130

    /// 一级页额外底部留白。只留到胶囊上沿；胶囊上方的渐变是透明的，页面要从这里透出来。
    func contentInset(forBottomSafeArea bottom: CGFloat) -> CGFloat {
        let covered = Self.barHeight.fit - pillTop.fit
        return max(0, covered - bottom)
    }

    private let maskImage = UIImageView(image: UIImage(named: "mask_nav"))
    private let pill = UIView()
    private let highlight = UIImageView(image: UIImage(named: "bg_nav_hightlight"))
    private var buttons: [TabButton] = []
    private var heightConstraint: Constraint?
    private var currentIndex = -1

    override init(frame: CGRect) {
        super.init(frame: frame)
        // 底栏本身不铺实色。透明处要透出页面，只有 mask_nav 从透明渐变到颜色。
        backgroundColor = .clear
        isOpaque = false

        maskImage.contentMode = .scaleToFill
        maskImage.backgroundColor = .clear
        maskImage.isOpaque = false
        pill.backgroundColor = UIColor.white.withAlphaComponent(0.8)
        pill.layer.cornerRadius = 36.fit
        pill.layer.borderWidth = 1
        pill.layer.borderColor = UIColor.white.cgColor
        pill.layer.shadowColor = UIColor(hex: 0x7F9FBF).cgColor
        pill.layer.shadowOpacity = 0.14
        pill.layer.shadowRadius = 12.fit
        pill.layer.shadowOffset = CGSize(width: 0, height: 7.fit)

        highlight.contentMode = .scaleToFill
        highlight.backgroundColor = .clear
        highlight.isOpaque = false

        addSubviews(maskImage, pill)
        pill.addSubview(highlight)

        let specs: [(String, String, String)] = [
            ("Sky".aglocal, "ic_tab_sky", "ic_tab_sky_active"),
            ("Yearbook".aglocal, "ic_tab_yearbook", "ic_tab_yearbook_active"),
            ("Clean".aglocal, "ic_tab_clean", "ic_tab_clean_active")
        ]
        for (index, spec) in specs.enumerated() {
            let button = TabButton(title: spec.0, icon: spec.1, activeIcon: spec.2)
            button.tag = index
            button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            buttons.append(button)
            pill.addSubview(button)
        }

        maskImage.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        pill.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(32.fit)
            make.trailing.equalToSuperview().offset(-32.fit)
            make.top.equalToSuperview().offset(pillTop.fit)
            make.height.equalTo(pillHeight.fit)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 胶囊以上是透明渐变，点击要落到下面的页面上。
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        pill.point(inside: convert(point, to: pill), with: event)
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        guard superview != nil, heightConstraint == nil else { return }
        snp.makeConstraints { make in
            heightConstraint = make.height.equalTo(Self.barHeight.fit).constraint
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !buttons.isEmpty, pill.bounds.width > 0 else { return }
        for index in buttons.indices {
            buttons[index].frame = itemFrame(at: index)
        }
        if currentIndex >= 0 {
            placeHighlight(at: currentIndex, animated: false)
        }
    }

    /// 胶囊左右各留 16，中间三等分。这样两侧 tab 的中心和高亮图一致。
    private func itemFrame(at index: Int) -> CGRect {
        let count = CGFloat(buttons.count)
        let inset = itemInset.fit
        let width = max(0, (pill.bounds.width - inset * 2) / count)
        return CGRect(x: inset + width * CGFloat(index),
                      y: 0,
                      width: width,
                      height: pill.bounds.height)
    }

    func selectItem(at index: Int, animated: Bool) {
        guard index >= 0, index < buttons.count, index != currentIndex else { return }
        currentIndex = index
        for (i, button) in buttons.enumerated() {
            button.applySelected(i == index)
        }
        placeHighlight(at: index, animated: animated)
    }

    private func placeHighlight(at index: Int, animated: Bool) {
        guard pill.bounds.width > 0, buttons.indices.contains(index) else { return }
        let item = itemFrame(at: index)
        let width = highlightWidth.fit
        let height = pill.bounds.height
        // 以 tab 中心对齐。两侧不能再夹回胶囊内部，否则高亮会偏离图标。
        let frame = CGRect(x: item.midX - width / 2,
                           y: item.midY - height / 2,
                           width: width,
                           height: height)
        let apply = { self.highlight.frame = frame }
        if animated {
            UIView.animate(withDuration: 0.25, delay: 0, options: .curveEaseInOut, animations: apply)
        } else {
            apply()
        }
    }

    @objc private func tapped(_ sender: UIButton) {
        selectItem(at: sender.tag, animated: true)
        onSelect?(sender.tag)
    }
}

private final class TabButton: UIButton {

    private let normalIcon: String
    private let activeIcon: String
    private let caption = UILabel()

    init(title: String, icon: String, activeIcon: String) {
        self.normalIcon = icon
        self.activeIcon = activeIcon
        super.init(frame: .zero)
        setImage(UIImage(named: icon), for: .normal)
        imageView?.contentMode = .scaleAspectFit
        caption.text = title
        caption.font = Theme.Font.medium(12)
        caption.textColor = Theme.Color.textSecondary
        caption.textAlignment = .center
        caption.isUserInteractionEnabled = false
        addSubview(caption)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func applySelected(_ selected: Bool) {
        setImage(UIImage(named: selected ? activeIcon : normalIcon), for: .normal)
        caption.font = selected ? Theme.Font.bold(12) : Theme.Font.medium(12)
        caption.textColor = selected ? .white : Theme.Color.textSecondary
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let iconSide = 30.fit
        imageView?.frame = CGRect(
            x: (bounds.width - iconSide) / 2,
            y: 10.fit,
            width: iconSide,
            height: iconSide)
        caption.frame = CGRect(x: 2.fit, y: 40.fit, width: bounds.width - 4.fit, height: 20.fit)
    }
}
