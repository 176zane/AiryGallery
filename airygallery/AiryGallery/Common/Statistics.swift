//
//  Statistics.swift
//  TidyAlbums
//
//  Created by lizilai on 2025/4/21.
//

import Foundation
import SwiftyTiger
import SwiftyIssued
import SwiftyIAP
internal import StoreKit
import SwifterKnife

enum Statistics {
    
    enum Operation {
        case a000(_ code: String)
        case f000(_ code: String)
        case c000(_ code: String)
        case t000(_ code: String)
    }
    enum HomeEntrance: Int {
        /// 1-食物页
        case food = 1
        /// 2-清理页
        case cleanup = 2
        /// 3-设置页
        case settings = 3
    }

    /// Tab 点击：`c000_home_tab`，table = 1-food / 2-aiscan / 3-setting
    enum HomeTab: Int {
        case food = 1
        case aiscan = 2
        case setting = 3
    }
    
    /// 清理分类入口：1-相似 2-重复 3-模糊 4-大视频 5-截图
    enum CleanupEntrance: Int {
        case similar = 1
        case duplicate = 2
        case blurry = 3
        case largeVideo = 4
        case screenshot = 5

        init(category: CleanKind) {
            self = CleanupEntrance(rawValue: category.rawValue + 1) ?? .similar
        }
    }

    /// 食物详情入口：1-日历 2-收藏 3-其他
    enum FoodDetailEntrance: Int {
        case calendar = 1
        case favorites = 2
        case other = 3
    }

    /// 食物详情操作：1-删除 2-收藏 3-分享
    enum FoodDetailAction: Int {
        case delete = 1
        case favorite = 2
        case share = 3
    }

    /// 发现卡类型：1-month's bites 2-peak day
    enum FoodCardType: Int {
        case monthBites = 1
        case peakDay = 2
    }

    /// 首页展示：`f000_home_view`，entrance = 1/2/3
    static func trackHomeShow(entrance: HomeEntrance) {
        opcode(.f000("home_view")).entrance("\(entrance.rawValue)").upload4()
    }

    /// 底部 Tab 点击
    static func trackHomeTab(_ tab: HomeTab) {
        opcode(.c000("home_tab")).table("\(tab.rawValue)").upload4()
    }

    // MARK: - 清理

    static func trackAIScanHomeView() {
        opcode(.f000("aiscan_home_view")).upload4()
    }

    /// 整体分析总耗时（秒）：进入清理页 → 全部分析结束
    static func trackAIScanTimeTotal(seconds: Int) {
        opcode(.t000("aiscan_scan_time_total"))
            .object("\(max(0, seconds))")
            .upload4()
    }

    /// 各入口分析耗时（秒）：进入清理页 → 该入口分析结束；entrance 1–5
    static func trackAIScanTime(seconds: Int, entrance: CleanupEntrance) {
        opcode(.t000("aiscan_scan_time"))
            .object("\(max(0, seconds))")
            .entrance("\(entrance.rawValue)")
            .upload4()
    }

    static func trackAIScanHomeClick(entrance: CleanupEntrance) {
        opcode(.c000("aiscan_home_click")).entrance("\(entrance.rawValue)").upload4()
    }

    static func trackAIScanPageView(entrance: CleanupEntrance) {
        opcode(.f000("aiscan_page_view")).entrance("\(entrance.rawValue)").upload4()
    }

    static func trackAIScanPageDetect(entrance: CleanupEntrance) {
        opcode(.c000("aiscan_page_detect")).entrance("\(entrance.rawValue)").upload4()
    }

    static func trackAIScanConfirmShow(entrance: CleanupEntrance) {
        opcode(.f000("aiscan_confirm")).entrance("\(entrance.rawValue)").upload4()
    }

    static func trackAIScanConfirmClick(entrance: CleanupEntrance) {
        opcode(.c000("aiscan_confirm")).entrance("\(entrance.rawValue)").upload4()
    }

    static func trackAIScanLoading(entrance: CleanupEntrance) {
        opcode(.f000("aiscan_loading")).entrance("\(entrance.rawValue)").upload4()
    }

    static func trackAIScanFinish(entrance: CleanupEntrance) {
        opcode(.f000("aiscan_finish")).entrance("\(entrance.rawValue)").upload4()
    }

    // MARK: - 食物

    static func trackFoodShow() {
        opcode(.f000("food_show")).upload4()
    }

    static func trackFoodLoadingShow() {
        opcode(.f000("food_loading_show")).upload4()
    }

    static func trackFoodCalendarClick() {
        opcode(.c000("food_calendar_click")).upload4()
    }

    static func trackFoodMonthSwitch() {
        opcode(.c000("food_month_switch")).upload4()
    }

    static func trackFoodShareClick() {
        opcode(.c000("food_share_click")).upload4()
    }

    static func trackFoodCardShow(_ type: FoodCardType) {
        opcode(.f000("food_card_show")).object("\(type.rawValue)").upload4()
    }

    static func trackFoodFavoritesClick() {
        opcode(.c000("food_favorites_click")).upload4()
    }

    static func trackFoodFavoritesShow() {
        opcode(.f000("food_favorites_show")).upload4()
    }

    static func trackFoodDetailShow(entrance: FoodDetailEntrance) {
        opcode(.f000("food_detail_show")).entrance("\(entrance.rawValue)").upload4()
    }

    static func trackFoodDetailAction(_ action: FoodDetailAction) {
        opcode(.c000("food_delete_click")).object("\(action.rawValue)").upload4()
    }

    static func trackFoodSwipePhoto() {
        opcode(.c000("food_swipe_photo")).upload4()
    }

    static func trackFoodShareSingleShow() {
        opcode(.f000("food_share_single_show")).upload4()
    }

    static func trackFoodShareSingleSave() {
        opcode(.c000("food_share_single_save")).upload4()
    }

    static func trackFoodShareCalendarShow() {
        opcode(.f000("food_share_calendar_show")).upload4()
    }

    static func trackFoodShareCalendarSave() {
        opcode(.c000("food_share_calendar_save")).upload4()
    }

    // MARK: - 设置 / 评分

    static func trackSettingsShow() {
        opcode(.f000("settings_show")).upload4()
    }

    /// 反馈页展示：f000_settings_report
    static func trackFeedbackShow() {
        opcode(.f000("settings_report")).upload4()
    }

    /// 反馈页点击提交：c000_settings_report，统计对象是用户输入的内容。
    static func trackFeedbackSubmit(_ content: String) {
        opcode(.c000("settings_report")).object(content).upload4()
    }

    /// 设置页点击评分入口：c000_rating
    static func trackSettingsRatingEntry() {
        opcode(.c000("rating")).upload4()
    }

    // MARK: - 行为统计（产品文档 tab 行为统计）

    /// 三个一级页。入口和 tab 分类都用这套：1 Sky、2 Yearbook、3 Clean。
    enum HomePage: Int {
        case sky = 1
        case yearbook = 2
        case clean = 3
    }

    /// 编辑页从哪进来。1 涂鸦、2 拼图、3 照片详情。
    enum EditEntrance: Int {
        case draw = 1
        case collage = 2
        case detail = 3
    }

    /// 天空照片详情上的四个按钮。
    enum SkyDetailAction: Int {
        case delete = 1
        case keep = 2
        case favorite = 3
        case edit = 4
    }

    /// 年鉴照片详情上的三个按钮。
    enum YearbookDetailAction: Int {
        case unfavorite = 1
        case delete = 2
        case edit = 3
    }

    /// 天象分类入口。和 SkyKind 的顺序一致，从 1 开始。
    static func skyTypeEntrance(_ kind: SkyKind) -> String {
        "\(kind.rawValue + 1)"
    }

    /// 首页展示：f000_home_show
    static func trackHomeShow(_ page: HomePage) {
        opcode(.f000("home_show")).entrance("\(page.rawValue)").upload4()
    }

    /// 点击底部 tab：c000_home_tab，tab 分类 1/2/3
    static func trackHomeTab(_ page: HomePage) {
        opcode(.c000("home_tab")).table("\(page.rawValue)").upload4()
    }

    static func trackSkyShow() {
        opcode(.f000("sky_show")).upload4()
    }

    static func trackSkyLoadingShow() {
        opcode(.f000("sky_loading_show")).upload4()
    }

    static func trackSkyYearSwitch() {
        opcode(.c000("sky_year_switch")).upload4()
    }

    /// 天空页点涂鸦或拼图卡片。详情页进来的编辑不走这一条。
    static func trackSkyEditClick(_ entrance: EditEntrance) {
        opcode(.c000("sky_edit")).entrance("\(entrance.rawValue)").upload4()
    }

    static func trackSkyEditShow(_ entrance: EditEntrance) {
        opcode(.f000("sky_edit_show")).entrance("\(entrance.rawValue)").upload4()
    }

    static func trackSkyEditSave(_ entrance: EditEntrance) {
        opcode(.f000("sky_edit_save")).entrance("\(entrance.rawValue)").upload4()
    }

    static func trackSkyEditLeaveShow(_ entrance: EditEntrance) {
        opcode(.f000("sky_edit_leave")).entrance("\(entrance.rawValue)").upload4()
    }

    static func trackSkyEditLeaveConfirm(_ entrance: EditEntrance) {
        opcode(.c000("sky_edit_leave")).entrance("\(entrance.rawValue)").upload4()
    }

    static func trackSkyTypeShow(_ kind: SkyKind) {
        opcode(.f000("sky_type_show")).entrance(skyTypeEntrance(kind)).upload4()
    }

    static func trackSkyTypeSwitch(_ kind: SkyKind) {
        opcode(.c000("sky_type_switch")).entrance(skyTypeEntrance(kind)).upload4()
    }

    static func trackSkyDetailShow() {
        opcode(.f000("sky_detail_show")).upload4()
    }

    static func trackSkyDetailClick(_ action: SkyDetailAction) {
        opcode(.c000("sky_detail_click")).object("\(action.rawValue)").upload4()
    }

    static func trackSkyDetailSwipe() {
        opcode(.c000("sky_detail_swipe")).upload4()
    }

    static func trackSkyCleanConfirm() {
        opcode(.c000("sky_clean_confirm")).upload4()
    }

    static func trackSkyCleanLoading() {
        opcode(.f000("sky_clean_loading")).upload4()
    }

    static func trackSkyCleanFinish() {
        opcode(.f000("sky_clean_finish")).upload4()
    }

    static func trackYearbookShow(_ kind: SkyKind) {
        opcode(.f000("yb_show")).entrance(skyTypeEntrance(kind)).upload4()
    }

    static func trackYearbookTypeSwitch(_ kind: SkyKind) {
        opcode(.c000("yb_type_switch")).entrance(skyTypeEntrance(kind)).upload4()
    }

    static func trackYearbookDetailShow() {
        opcode(.f000("yb_detail_show")).upload4()
    }

    static func trackYearbookDetailClick(_ action: YearbookDetailAction) {
        opcode(.c000("yb_detail_click")).object("\(action.rawValue)").upload4()
    }

    static func trackYearbookDetailSwipe() {
        opcode(.c000("yb_detail_swipe")).upload4()
    }

    static func trackYearbookUnfavoriteShow() {
        opcode(.f000("yb_fav_remove")).upload4()
    }

    static func trackYearbookUnfavoriteConfirm() {
        opcode(.c000("yb_fav_remove")).upload4()
    }

    static func trackRatingShow() {
        opcode(.f000("rating_show")).upload4()
    }

    /// entrance: 1-关闭 2-评分按钮；object: 星数（关闭可不传）
    static func trackRatingClick(entrance: Int, stars: Int? = nil) {
        var r = opcode(.c000("rating_click")).entrance("\(entrance)")
        if let stars {
            r = r.object("\(stars)")
        }
        r.upload4()
    }

    static func trackRatingToastShow() {
        opcode(.f000("rating_toast_show")).upload4()
    }
}


extension Statistics {
    static func willPurchase(subCfg cfg: SubscribeCfg,
                             entrance: Int,
                             productId: IAP.ProductID,
                             detain: Bool = false) {
        let proId = productId.rawValue
        guard let product = IAP.product(for: productId) else { return }
        let et = "\(entrance)"
        // af打点
        let values: [String: Any] =
            ["af_revenue": product.price,
             "af_content_type": "sub",
             "af_currency": product.priceLocale.currencyCode ?? "",
             "enter": et,
             "monetary_uni": product.localizedCurrency ?? "",
             "Product ID": proId]
        Issued.logAFEvent("af_sub_click", withValues: values)
        
        let tb = detain ? "\(cfg.detainment_style)" : "\(cfg.style)"
        let aid = Tiger.subAid
        Tiger.begin5("j007").object(proId).entrance(et).opResult("0").table(tb).remark(aid).orderType("2").upload()
    }
    
    static func failPurchase(subCfg cfg: SubscribeCfg,
                             entrance: Int,
                             productId: IAP.ProductID,
                             detain: Bool = false) {
        let proId = productId.rawValue
        let et = "\(entrance)"
        let aid = Tiger.subAid
        let tb = detain ? "\(cfg.detainment_style)" : "\(cfg.style)"
        Tiger.begin5("c000").object(proId).entrance(et).opResult("1").table(tb).remark(aid).orderType("2").upload()
    }
    
    static func didPurchase(subCfg cfg: SubscribeCfg,
                            entrance: Int,
                            productId: IAP.ProductID,
                            receipt: ReceiptItem,
                            detain: Bool = false) {
        let proId = productId.rawValue
        guard let product = IAP.product(for: productId) else {
            fatalError()
        }
        let et = "\(entrance)"
        let aid = Tiger.subAid
        let otId = receipt.originalTransactionId
        let tb = detain ? "\(cfg.detainment_style)" : "\(cfg.style)"
        Tiger.begin5("j007").object(proId).location(otId).entrance(et).opResult("1").table(tb).remark(aid).assocObject(IAP.ob(for: productId)).orderType("2").upload()
        let currencyCode = product.currencyCode ?? ""
        let localizedCurrency = product.localizedCurrency ?? ""
        // af打点
        let values: [String: Any] =
            ["af_revenue": product.price,
             "af_content_type": "sub",
             "af_content_id": otId,
             "af_currency": currencyCode,
             "enter": et,
             "monetary_uni": localizedCurrency,
             "Product ID": proId]
        Issued.logAFEvent("af_purchase", withValues: values)
         
        let name = productId.isTrial ? "af_purchase_free" : "af_purchase_nofree"
        Issued.logAFEvent(name, withValues: values)
        //abc三个点，0s上传abc，15s后传bc，30s后传c
        if !productId.isTrial {
            var names = ["af_purchase_nofree_2", "af_purchase_nofree_3"]
            logEvents(names: names, values: values)
            DispatchQueue.main.after(15) {
                logEvents(names: names, values: values)
                names.removeFirst()
                DispatchQueue.main.after(15) {
                    logEvents(names: names, values: values)
                }
            }
        }
        
        if Issued.canUploadSelfEvent {
            let pruchase_ms = Int(receipt.purchaseDate.timeIntervalSince1970 * 1000)
            let price = Int(round(product.price.floatValue * 100))
            // 自研买量打点事件
            let events1: [String: Any] =
                ["type": "newSubscribe",
                 "eventTime": "\(pruchase_ms)",
                 "attribute1": receipt.originalTransactionId,
                 "attribute2": receipt.transactionId,
                 "attribute3": proId,
                 "attribute4": "\(price)",
                 "attribute5": currencyCode]
            Issued.logSelfEvent("subscribe", withValues: events1)
            
            let events2: [String: Any] =
                ["type": "subscribe",
                 "eventTime": "\(pruchase_ms)",
                 "attribute1": receipt.originalTransactionId,
                 "attribute2": receipt.transactionId,
                 "attribute3": proId]
            Issued.logSelfEvent("subscribe", withValues: events2)
        }
    }
    
    static func logEvents(names: [String], values: [String : Any]) {
        for name in names {
            Issued.logAFEvent(name, withValues: values)
        }
    }
}

extension Statistics {
    final class Record {
        private var op: String = ""
        /// 操作码
        func opcode(_ op: Statistics.Operation) -> Record {
            self.op = op.identifier
            return self
        }
        func opcode(_ op: String) -> Record {
            self.op = op
            return self
        }
        
        private var oj: String?
        /// 统计对象
        func object(_ oj: String?) -> Record {
            self.oj = oj
            return self
        }
        
        private var ac: String?
        /// 位置
        func location(_ ac: String?) -> Record {
            self.ac = ac;
            return self
        }
        
        private var et: String?
        /// 入口
        func entrance(_ et: String?) -> Record {
            self.et = et
            return self
        }
        
        // 不传默认是1
        private var sr: String = "1"
        /// 操作结果
        func opResult(_ sr: String) -> Record {
            self.sr = sr
            return self
        }
        
        private var tb: String?
        /// tab分类
        func table(_ tb: String?) -> Record {
            self.tb = tb
            return self
        }
        
        private var mk: String?
        /// 备注
        func remark(_ mk: String?) -> Record {
            self.mk = mk
            return self
        }
        
        private var ob: String?
        /// 关联对象
        func assocObject(_ ob: String?) -> Record {
            self.ob = ob
            return self
        }
        
        // 一般是2
        private var od: String?
        /// 订单类型
        @discardableResult
        func orderType(_ od: String?) -> Record {
            self.od = od
            return self
        }
        
        private init() {  }
        fileprivate init(op: Statistics.Operation) {
            self.op = op.identifier
        }
        fileprivate init(op: String) {
            self.op = op
        }
        
        func upload4() {
            Tiger.begin4(op).object(oj).location(ac).entrance(et).opResult(sr).table(tb).remark(mk).assocObject(ob).upload()
        }
        
        func upload5() {
            if sr.isEmpty { sr = "1" }
            if (od?.isEmpty ?? true) { od = "2" }
            Tiger.begin5(op).object(oj).location(ac).entrance(et).opResult(sr).table(tb).remark(mk).assocObject(ob).orderType(od ?? "2").upload()
        }
    }
    
    static func opcode(_ op: Statistics.Operation) -> Record {
        .init(op: op)
    }
    static func opcode(_ op: String) -> Record {
        .init(op: op)
    }
}

extension Statistics.Operation {
    var identifier: String {
        switch self {
        case let .a000(code):
            return code.isEmpty ? "a000" : "a000_\(code)"
        case let .f000(code):
            return code.isEmpty ? "f000" : "f000_\(code)"
        case let .c000(code):
            return code.isEmpty ? "c000" : "c000_\(code)"
        case let .t000(code):
            return code.isEmpty ? "t000" : "t000_\(code)"
        }
    }
}
