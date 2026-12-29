//
//  SkyKind.swift
//  AiryGallery
//
//  天空页六类。顺序和设计稿一致：日出日落、多云、夜空、晴空、彩虹、其他。
//

import UIKit
import SwifterKnife

enum SkyKind: Int, CaseIterable {
    case riseSet
    case cloudy
    case night
    case clear
    case rainbow
    case others

    var title: String {
        switch self {
        case .riseSet: return "Rise/Set".aglocal
        case .cloudy: return "Cloudy".aglocal
        case .night: return "Night Sky".aglocal
        case .clear: return "Clear Sky".aglocal
        case .rainbow: return "Rainbow".aglocal
        case .others: return "Others".aglocal
        }
    }

    var iconName: String {
        switch self {
        case .riseSet: return "ic_sky_rise"
        case .cloudy: return "ic_sky_cloudy"
        case .night: return "ic_sky_night"
        case .clear: return "ic_sky_clear"
        case .rainbow: return "ic_sky_rainbow"
        case .others: return "ic_sky_others"
        }
    }

    /// 卡片版式。宽卡横排 3 张；多云/夜空四宫格；彩虹/其他并排 2 张。
    var style: SkyCardStyle {
        switch self {
        case .riseSet, .clear: return .wide
        case .cloudy, .night: return .quad
        case .rainbow, .others: return .pair
        }
    }

    var previewLimit: Int {
        switch style {
        case .wide: return 3
        case .quad: return 4
        case .pair: return 2
        }
    }
}

enum SkyCardStyle {
    case wide
    case quad
    case pair
}
