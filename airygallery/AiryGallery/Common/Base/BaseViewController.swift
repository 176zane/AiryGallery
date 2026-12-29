//
//  BaseViewController.swift
//  Aipics
//
//  Created by 李阳 on 2022/11/08.
//

import UIKit
import SwifterKnife
import SnapKit
import YYKit


class AIViewController: UIViewController {
    var containsBackground: Bool { false }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .bg
        if containsBackground {
            UIImageView.bg.do {
                view.addSubview($0)
                $0.snp.makeConstraints { make in
                    make.edges.equalToSuperview()
                }
            }
        }
        setupViews()
    }
    func setupViews() {}

}

enum BarButtonItem {
    case lightClose(_ target: UIViewController)
    case close(_ target: UIViewController)
    case lightBack(_ target: UIViewController)
    case darkBack(_ target: UIViewController)
    case image(_ image: UIImage?,
               _ target: UIViewController,
               _ selector: Selector)
    case title(_ text: String,
               _ target: UIViewController,
               _ selector: Selector)
    
    var button: UIButton {
        switch self {
        case .lightClose(let vc):
            return create(.lightClose?.byTintColor(.white), vc, #selector(UIViewController.closeBarButtonItemClicked))
        case .close(let vc):
            return create(.darkClose, vc, #selector(UIViewController.closeBarButtonItemClicked))
        case .darkBack(let vc):
            return create(.darkBack, vc, #selector(UIViewController.backBarButtonItemClicked))
        case .lightBack(let vc):
            return create(.lightBack, vc, #selector(UIViewController.backBarButtonItemClicked))
        case let .image(image, vc, selector):
            return create(image, vc, selector)
        case let .title(text, vc, selector):
            let btn = UIButton()
            btn.backgroundColor = .mainTxtColor
            btn.titleLabel?.font = .regular16
            btn.setTitle(text, for: .normal)
            btn.setTitleColor(.white, for: .normal)
            btn.layer.masksToBounds = true
            btn.layer.cornerRadius = 8
            btn.addTarget(vc, action: selector, for: .touchUpInside)
            return btn
        }
    }
    
    func create(_ image: UIImage?, _ target: UIViewController, _ selector: Selector) -> UIButton {
        let btn = UIButton()
        btn.setImage(image, for: .normal)
        btn.addTarget(target, action: selector, for: .touchUpInside)
        return btn
    }
    var isTitle: Bool {
        if case .title = self { return true }
        return false
    }
}
class BaseViewController: AIViewController {
    
    private(set) var leftBarButton: UIControl?
    private(set) var rightBarButton: UIControl?
    private(set) var navbar: UIView!
    var needCreateNavBar: Bool { false }
    override func viewDidLoad() {
        super.viewDidLoad()

        // Do any additional setup after loading the view.
        setup()
        setupNavigationBar()
    }
    
    func setup() { }
    
    var leftNavItem: BarButtonItem? {
        if navigationController?.viewControllers.count ?? 0 > 1 {
            return .darkBack(self)
        }
        return nil
    }
    var rightNavItem: BarButtonItem? { return nil }
    var navTitle: String? { nil }
    var navTitleFont: UIFont? { nil }
    var navTitleColor: UIColor? { nil }
    
    /// 子类需要在扩展中重写此方法,故加了dynamic关键字
    @objc dynamic func setupNavigationBar() {
        navbar = !needCreateNavBar ? view! : UIView().then {
            $0.backgroundColor = self.view.backgroundColor
            self.view.addSubview($0)
            $0.snp.makeConstraints { make in
                make.leading.trailing.top.equalToSuperview()
                make.height.equalTo(Screen.navbarH)
            }
        }
        let navbarCenterY = Screen.navbarCenterY
        if let left = leftNavItem {
            leftBarButton = left.button.then {
                view.addSubview($0)
                $0.snp.makeConstraints { make in
                    make.centerY.equalTo(navbarCenterY)
                    make.leading.equalTo(h12)
                }
            }
        }
        if let right = rightNavItem {
            rightBarButton = right.button.then {
                view.addSubview($0)
                $0.snp.makeConstraints { make in
                    make.centerY.equalTo(navbarCenterY)
                    make.trailing.equalTo(-h12)
                }
            }
        }
        if let title = navTitle {
            UILabel().do {
                $0.font = .bold18
                view.addSubview($0)
                if let font = navTitleFont {
                    $0.font = font
                }
                if let titleColor = navTitleColor {
                    $0.textColor = titleColor
                }else {
                    $0.textColor = .mainGray
                }
                $0.text = title
                $0.snp.makeConstraints { make in
                    make.centerY.equalTo(navbarCenterY)
                    make.centerX.equalToSuperview()
                }
            }
        }
    }
}
