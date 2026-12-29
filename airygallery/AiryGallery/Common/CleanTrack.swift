//
//  CleanTrack.swift
//  AiryGallery
//
//  清理流程埋点，操作码对齐产品文档「行为统计」。
//  分类入口按文档：1 重复、2 相似、3 截图、4 模糊、5 大视频。
//  分析耗时不在这张表里，仍用原来的 t000 事件，入口编号跟上面同一套。
//

import Foundation
import SwiftyTiger

enum CleanTrack {

    /// 清理分类入口。编号是文档里的入口，不是 CleanKind 的声明顺序。
    enum CleanEntrance: Int {
        case duplicate = 1
        case similar = 2
        case screenshot = 3
        case blurry = 4
        case largeVideo = 5

        init(category: CleanKind) {
            switch category {
            case .duplicate: self = .duplicate
            case .similar: self = .similar
            case .screenshot: self = .screenshot
            case .blurry: self = .blurry
            case .largeVideo: self = .largeVideo
            }
        }
    }

    /// 清理首页展示：f000_clean_home_show
    static func trackAIScanHomeView() {
        Tiger.begin4("f000_clean_home_show").upload()
    }

    /// 从进入清理页到全部分析结束的秒数。文档没有这条，保留给排查扫描耗时。
    static func trackAIScanTimeTotal(seconds: Int) {
        Tiger.begin4("t000_aiscan_scan_time_total")
            .object("\(max(0, seconds))")
            .upload()
    }

    /// 从进入清理页到某一个分类分析结束的秒数。文档没有这条。
    static func trackAIScanTime(seconds: Int, entrance: CleanEntrance) {
        Tiger.begin4("t000_aiscan_scan_time")
            .object("\(max(0, seconds))")
            .entrance("\(entrance.rawValue)")
            .upload()
    }

    /// 清理首页点击模块：c000_clean_home_click
    static func trackAIScanHomeClick(entrance: CleanEntrance) {
        Tiger.begin4("c000_clean_home_click").entrance("\(entrance.rawValue)").upload()
    }

    /// 清理二级页展示：f000_clean_page_show
    static func trackAIScanPageView(entrance: CleanEntrance) {
        Tiger.begin4("f000_clean_page_show").entrance("\(entrance.rawValue)").upload()
    }

    /// 清理二级页点击清理按钮：c000_clean_page_delete
    static func trackAIScanPageDetect(entrance: CleanEntrance) {
        Tiger.begin4("c000_clean_page_delete").entrance("\(entrance.rawValue)").upload()
    }

    /// 清理确认弹窗展示：f000_clean_confirm
    static func trackAIScanConfirmShow(entrance: CleanEntrance?) {
        guard let entrance else { return }
        Tiger.begin4("f000_clean_confirm").entrance("\(entrance.rawValue)").upload()
    }

    /// 清理确认弹窗点击确认：c000_clean_confirm
    static func trackAIScanConfirmClick(entrance: CleanEntrance?) {
        guard let entrance else { return }
        Tiger.begin4("c000_clean_confirm").entrance("\(entrance.rawValue)").upload()
    }

    /// 清理中动画展示：f000_clean_loading
    static func trackAIScanLoading(entrance: CleanEntrance?) {
        guard let entrance else { return }
        Tiger.begin4("f000_clean_loading").entrance("\(entrance.rawValue)").upload()
    }

    /// 清理完成页展示：f000_clean_finish
    static func trackAIScanFinish(entrance: CleanEntrance?) {
        guard let entrance else { return }
        Tiger.begin4("f000_clean_finish").entrance("\(entrance.rawValue)").upload()
    }
}
