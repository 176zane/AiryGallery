//
//  Link.swift
//  litegallery
//
//  外部法务链接（隐私政策 / 服务条款）定义与打开方法。
//

import UIKit
import SwifterKnife

enum Link: CaseIterable {
    case privacy
    case terms

    /// 目标网页地址
    var urlString: String {
        switch self {
        case .privacy:
            return "https://resource.airygallery.com/airygallery/privacy.html"
        case .terms:
            return "https://resource.airygallery.com/airygallery/user.html"
        }
    }

    /// 展示标题
    var title: String {
        switch self {
        case .privacy: return "Privacy Policy".aglocal
        case .terms: return "Terms of Service".aglocal
        }
    }

    /// 图标资源名
    var iconName: String {
        switch self {
        case .privacy: return "ic_overview_privacy"
        case .terms: return "ic_overview_terms"
        }
    }

    /// 用系统浏览器打开链接
    func open() {
        guard let url = URL(string: urlString) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }
}
