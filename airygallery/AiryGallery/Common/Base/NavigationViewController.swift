//
//  NavigationViewController.swift
//  Toonpics
//
//  Created by 李阳 on 2022/4/28.
//

import UIKit

class NavigationController: UINavigationController {

    override func viewDidLoad() {
        super.viewDidLoad()

        setNavigationBarHidden(true, animated: false)
        
        // 全项目 push 后的页面支持左缘侧滑返回（需由本类作为手势 delegate，否则隐藏导航栏时常见失效）
        interactivePopGestureRecognizer?.delegate = self
        interactivePopGestureRecognizer?.isEnabled = true
    }
    override var childForStatusBarStyle: UIViewController? {
        topViewController
    }
    override var childForStatusBarHidden: UIViewController? {
        topViewController
    }
    
}

// MARK: - 侧滑返回

extension NavigationController: UIGestureRecognizerDelegate {
    
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === interactivePopGestureRecognizer else { return true }
        // 仅当栈里不止一个页面时才允许开始边缘返回手势
        guard viewControllers.count > 1 else { return false }
        // 编辑页有未保存内容时，侧滑也要弹出离开提醒，不能直接退回去。
        if let guardController = topViewController as? NavigationPopGuard,
           guardController.navigationShouldCancelPop() {
            return false
        }
        return true
    }
}


/// 当前页面可以拦住系统返回。返回 true 时导航不再 pop，页面自己负责提示。
protocol NavigationPopGuard: AnyObject {
    func navigationShouldCancelPop() -> Bool
}

extension UIViewController {
    @objc func backBarButtonItemClicked() {
        navigationController?.popViewController(animated: true)
    }
    @objc func closeBarButtonItemClicked() {
        dismiss(animated: true, completion: nil)
    }
}

//extension UINavigationController {
//    var imagePickVC: ImagePickerController? {
//        viewControllers.first {
//            $0.isKind(of: ImagePickerController.self)
//        } as? ImagePickerController
//    }
//}
