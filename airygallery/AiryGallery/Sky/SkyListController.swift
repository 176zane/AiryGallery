//
//  SkyListController.swift
//  AiryGallery
//
//  天空二级页（对齐 Figma 840:8918 / 840:8640）。
//  顶栏选中的分类就是首页点进来的那张卡片。照片按月份收起，默认展开最近的一个月。
//  月份列表是可复用的 collection view：一个月一个 section，白卡片是 section 背景。
//  照片很多时只建屏幕上的格子。体积先显示「—」，后台算完再补上。
//

import UIKit
import Photos
import CoreLocation
import SnapKit
import SwifterKnife

/// 天空二级页的地点。坐标 key 固定用小数点，城市名从 placemark 里按优先级挑。
private enum SkyPlace {

    struct City {
        let text: String
        /// locality 才是城市。其它字段是退路，日志里要写出来。
        let source: String
    }

    /// 两位小数的坐标。约 1 公里内的照片共用一次反编码。
    static func key(for location: CLLocation) -> String {
        let latitude = (location.coordinate.latitude * 100).rounded() / 100
        let longitude = (location.coordinate.longitude * 100).rounded() / 100
        // 不用当前地区。de/fr/es/pt/ru/it 会把 31.23 格式化成 31,23，后面按逗号一拆就坏了。
        return String(
            format: "%.2f,%.2f",
            locale: Locale(identifier: "en_US_POSIX"),
            latitude,
            longitude
        )
    }

    static func location(from key: String) -> CLLocation? {
        let parts = key.split(separator: ",")
        guard parts.count == 2,
              let latitude = Double(parts[0]),
              let longitude = Double(parts[1]),
              (-90...90).contains(latitude),
              (-180...180).contains(longitude) else { return nil }
        return CLLocation(latitude: latitude, longitude: longitude)
    }

    /// 很多坐标没有 locality。区、省、兴趣点、水域、国家依次往下，避免整天空白。
    static func city(from placemark: CLPlacemark) -> City? {
        let fields: [(String, String?)] = [
            ("locality", placemark.locality),
            ("subLocality", placemark.subLocality),
            ("subAdministrativeArea", placemark.subAdministrativeArea),
            ("administrativeArea", placemark.administrativeArea),
            ("areasOfInterest", placemark.areasOfInterest?.first),
            ("name", placemark.name),
            ("inlandWater", placemark.inlandWater),
            ("ocean", placemark.ocean),
            ("country", placemark.country),
        ]
        for (source, raw) in fields {
            let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !text.isEmpty { return City(text: text, source: source) }
        }
        return nil
    }

    static func dump(_ placemark: CLPlacemark) -> String {
        let fields: [(String, String?)] = [
            ("locality", placemark.locality),
            ("subLocality", placemark.subLocality),
            ("subAdministrativeArea", placemark.subAdministrativeArea),
            ("administrativeArea", placemark.administrativeArea),
            ("name", placemark.name),
            ("country", placemark.country),
            ("ocean", placemark.ocean),
            ("inlandWater", placemark.inlandWater),
        ]
        return fields.map { "\($0.0)=\($0.1 ?? "nil")" }.joined(separator: ", ")
    }

    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        var text = "\(ns.domain) \(ns.code) \(ns.localizedDescription)"
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            text += "，底层 \(underlying.domain) \(underlying.code) \(underlying.localizedDescription)"
        }
        return text
    }

    static func isCancelled(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == kCLErrorDomain && ns.code == CLError.Code.geocodeCanceled.rawValue
    }

    /// 网络失败和半截结果再试一次。没有结果的坐标再试也不会有。
    static func shouldRetry(_ error: Error) -> Bool {
        let ns = error as NSError
        guard ns.domain == kCLErrorDomain else { return true }
        switch CLError.Code(rawValue: ns.code) {
        case .network, .geocodeFoundPartialResult:
            return true
        default:
            return false
        }
    }
}

final class SkyListController: UIViewController {

    fileprivate struct PhotoItem {
        let identifier: String
        /// 后台查好的 PHAsset。格子直接拿它取缩略图，主线程不用再逐张查相册。
        let asset: PHAsset
        let date: Date
        let isFavorite: Bool
        let isVideo: Bool
        /// 经纬度粗粒度 key，同一地点的照片共用一次反地理编码。
        let placeKey: String?
    }

    private struct DaySection {
        let id: String
        let date: Date
        let dateText: String
        var placeKey: String?
        var items: [PhotoItem]
    }

    private struct MonthSection {
        let id: String
        let title: String
        var days: [DaySection]
    }

    /// 一个月份 section 里的一格。顺序就是 collection view 的 item 顺序。
    private enum MonthRow {
        case header
        case day(Int)
        case photo(day: Int, item: Int)
    }

    private let kinds = SkyKind.allCases
    private var selectedKind: SkyKind
    /// 这页上次按哪一年画过。只用来判断要不要重刷，当前年始终读扫描引擎。
    private var displayedYear: Int?
    private var months: [MonthSection] = []
    /// 和 months 一一对应。收起的月份只有一个 header。
    private var monthRows: [[MonthRow]] = []
    /// 展开的月份。默认只展开最新的一个月。
    private var expandedMonthIDs = Set<String>()
    private var placeNames: [String: String] = [:]
    /// 单张体积。没算出来的不在表里，月份标题显示「—」。
    private var byteSizes: [String: Int64] = [:]
    /// 后台补体积的任务。重新加载时取消，避免旧结果写进新列表。
    private var byteJob: SkyByteJob?
    private var loadToken = 0
    private let geocoder = CLGeocoder()
    /// 查到的城市按坐标留下。换分类、展开别的月份、下次启动都直接用，不再打苹果的限额。
    private static let placeCacheDefaultsKey = "airy.sky.placeCache"
    private static var placeCache: [String: String] = {
        UserDefaults.standard.dictionary(forKey: placeCacheDefaultsKey) as? [String: String] ?? [:]
    }()
    /// 确定没有地名的坐标。本次启动不再问，避免空转。
    private static var placeGaveUp: Set<String> = []
    /// 只让最新一轮排队。扫描连续刷新时，旧的一轮自己停，不会叠成一串同时请求。
    private var geocodeGeneration = 0
    private var geocodeRetries: [String: Int] = [:]
    /// 还没发出的坐标。只放当前展开的月份，收起的月份不进这里。
    private var placeQueue: [String] = []
    /// 已经有一轮在排队或在等间隔。展开别的月份只往队列里加，不另开一轮。
    private var placePumpActive = false

    private let yearLabel = UILabel()
    private let dayValue = UILabel()
    private let placeValue = UILabel()
    private let photoValue = UILabel()
    private let videoValue = UILabel()
    private var filters: UICollectionView!
    private var monthList: UICollectionView!
    private let emptyLabel = UILabel()
    private var didScrollFilter = false

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MM.dd"
        return formatter
    }()

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.setLocalizedDateFormatFromTemplate("MMMM")
        return formatter
    }()

    init(kind: SkyKind) {
        self.selectedKind = kind
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupBackground()
        setupHeader()
        setupFilters()
        setupSummary()
        setupMonths()
        NotificationCenter.default.addObserver(
            self, selector: #selector(onScanUpdate),
            name: .skyScanDidUpdate, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        // 离开期间年鉴可能换过当前年。同一年不重刷，避免从照片详情返回时列表跳回顶部。
        let current = SkyScanEngine.shared.year
        applyYearTitle()
        guard displayedYear != current else { return }
        displayedYear = current
        reload()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Statistics.trackSkyTypeShow(selectedKind)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !didScrollFilter, filters.bounds.width > 1,
              let index = kinds.firstIndex(of: selectedKind) else { return }
        didScrollFilter = true
        filters.scrollToItem(at: IndexPath(item: index, section: 0), at: .centeredHorizontally, animated: false)
    }

    deinit {
        geocoder.cancelGeocode()
        byteJob?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    private func setupBackground() {
        view.backgroundColor = Theme.Color.background
        let background = UIImageView(image: UIImage(named: "bg_clean"))
        background.contentMode = .scaleAspectFill
        background.clipsToBounds = true
        view.addSubview(background)
        background.snp.makeConstraints { $0.edges.equalToSuperview() }
    }

    private func setupHeader() {
        let back = UIButton.secondaryBack(target: self, action: #selector(goBack))

        let title = UILabel()
        title.text = "Sky Clean".aglocal
        title.font = Theme.Font.bold(28)
        title.textColor = Theme.Color.textPrimary
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        yearLabel.font = Theme.Font.bold(12)
        yearLabel.textColor = Theme.Color.textPrimary
        let chevron = UIImageView(image: UIImage(named: "ic_year_select"))
        chevron.contentMode = .scaleAspectFit
        let yearButton = UIControl()
        yearButton.addSubviews(yearLabel, chevron)
        yearButton.addTarget(self, action: #selector(showYearPicker), for: .touchUpInside)
        yearButton.accessibilityLabel = "Year".aglocal
        yearLabel.snp.makeConstraints { make in
            make.leading.centerY.equalToSuperview()
        }
        chevron.snp.makeConstraints { make in
            make.leading.equalTo(yearLabel.snp.trailing).offset(4.fit)
            make.trailing.centerY.equalToSuperview()
            make.size.equalTo(14.fit)
        }
        applyYearTitle()

        view.addSubviews(back, title, yearButton)
        back.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.top.equalTo(view.safeAreaLayoutGuide)
            make.size.equalTo(44.fit)
        }
        title.snp.makeConstraints { make in
            make.leading.equalTo(back.snp.trailing).offset(8.fit)
            make.centerY.equalTo(back)
        }
        yearButton.snp.makeConstraints { make in
            make.leading.equalTo(title.snp.trailing).offset(8.fit)
            make.centerY.equalTo(back)
            make.trailing.lessThanOrEqualToSuperview().offset(-24.fit)
            make.height.equalTo(32.fit)
        }
    }

    private func setupFilters() {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 12.fit
        layout.itemSize = CGSize(width: 106.fit, height: 36.fit)
        let collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        collection.clipsToBounds = false
        collection.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 24.fit)
        collection.dataSource = self
        collection.delegate = self
        collection.register(SkyCleanFilterCell.self, forCellWithReuseIdentifier: SkyCleanFilterCell.reuseID)
        filters = collection
        view.addSubview(collection)
        collection.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview()
            make.top.equalTo(view.safeAreaLayoutGuide).offset((44 + 24).fit)
            make.height.equalTo(36.fit)
        }
    }

    private func setupSummary() {
        let card = makeCard()
        let days = summaryColumn(value: dayValue, caption: "Days".aglocal)
        let places = summaryColumn(value: placeValue, caption: "Places".aglocal)
        let photos = summaryColumn(value: photoValue, caption: "Photos".aglocal)
        let videos = summaryColumn(value: videoValue, caption: "Videos".aglocal)
        let row = UIStackView(arrangedSubviews: [days, places, photos, videos])
        row.axis = .horizontal
        row.distribution = .fillEqually
        card.addSubview(row)
        view.addSubview(card)
        card.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(24.fit)
            make.trailing.equalToSuperview().offset(-24.fit)
            make.top.equalTo(filters.snp.bottom).offset(24.fit)
            make.height.equalTo(84.fit)
        }
        row.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(UIEdgeInsets(top: 16.fit, left: 12.fit, bottom: 16.fit, right: 12.fit))
        }
        applySummary(days: 0, places: 0, photos: 0, videos: 0)
    }

    private func setupMonths() {
        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        configuration.interSectionSpacing = MonthMetrics.cardSpacing
        let layout = UICollectionViewCompositionalLayout(sectionProvider: { [weak self] index, environment in
            self?.makeMonthSection(at: index, environment: environment)
        }, configuration: configuration)
        layout.register(SkyMonthCardBackground.self, forDecorationViewOfKind: SkyMonthCardBackground.kind)

        let collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.alwaysBounceVertical = true
        collection.showsVerticalScrollIndicator = false
        collection.contentInset.bottom = 24.fit
        collection.dataSource = self
        collection.delegate = self
        collection.register(SkyMonthHeaderCell.self, forCellWithReuseIdentifier: SkyMonthHeaderCell.reuseID)
        collection.register(SkyDayHeaderCell.self, forCellWithReuseIdentifier: SkyDayHeaderCell.reuseID)
        collection.register(SkyMomentPhotoCell.self, forCellWithReuseIdentifier: SkyMomentPhotoCell.reuseID)
        monthList = collection

        emptyLabel.text = "No photos detected yet.".aglocal
        emptyLabel.font = Theme.Font.medium(14)
        emptyLabel.textColor = Theme.Color.textSecondary
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true
        view.addSubviews(collection, emptyLabel)
        // 列表铺满整宽，卡片的左右 24 由 section 留出。这样卡片阴影不会被列表边缘裁掉。
        collection.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.top.equalTo(filters.snp.bottom).offset((24 + 84 + 16).fit)
        }
        emptyLabel.snp.makeConstraints { make in
            make.centerX.equalTo(collection)
            make.top.equalTo(collection).offset(40.fit)
            make.leading.greaterThanOrEqualTo(collection).offset(24.fit)
            make.trailing.lessThanOrEqualTo(collection).offset(-24.fit)
        }
    }

    /// 月份卡片的尺寸。和改成列表之前的 stack 版本保持一致。
    private enum MonthMetrics {
        static var cardInset: CGFloat { 24.fit }
        static var cardPadding: CGFloat { 12.fit }
        static var cardSpacing: CGFloat { 20.fit }
        static var headerHeight: CGFloat { 30.fit }
        static var collapsedPadding: CGFloat { 7.fit }
        static var headerToDays: CGFloat { 16.fit }
        static var daySpacing: CGFloat { 16.fit }
        static var dayHeaderHeight: CGFloat { 24.fit }
        static var dayHeaderToGrid: CGFloat { 12.fit }
        static var gridGap: CGFloat { 8.fit }
        static var photoHeight: CGFloat { 83.fit }
    }

    /// 一个月一个 section。所有格子的位置在这里一次算好，交给自定义 group 摆放。
    private func makeMonthSection(at index: Int,
                                  environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let width = environment.container.effectiveContentSize.width
        let side = MonthMetrics.cardInset + MonthMetrics.cardPadding
        let contentWidth = max(width - side * 2, 1)
        let expanded = months.indices.contains(index) && expandedMonthIDs.contains(months[index].id)
        let rows = monthRows.indices.contains(index) ? monthRows[index] : [.header]
        let frames = monthFrames(rows: rows, contentWidth: contentWidth)
        let height = max(frames.map(\.maxY).max() ?? MonthMetrics.headerHeight, 1)

        let group = NSCollectionLayoutGroup.custom(
            layoutSize: NSCollectionLayoutSize(
                widthDimension: .absolute(contentWidth),
                heightDimension: .absolute(height))
        ) { _ in
            frames.map { NSCollectionLayoutGroupCustomItem(frame: $0) }
        }
        let section = NSCollectionLayoutSection(group: group)
        let vertical = expanded ? MonthMetrics.cardPadding : MonthMetrics.collapsedPadding
        section.contentInsets = NSDirectionalEdgeInsets(
            top: vertical, leading: side, bottom: vertical, trailing: side)
        let background = NSCollectionLayoutDecorationItem.background(elementKind: SkyMonthCardBackground.kind)
        background.contentInsets = NSDirectionalEdgeInsets(
            top: 0, leading: MonthMetrics.cardInset, bottom: 0, trailing: MonthMetrics.cardInset)
        section.decorationItems = [background]
        return section
    }

    /// 月份标题、每天的标题行、三列照片格依次往下排。
    private func monthFrames(rows: [MonthRow], contentWidth: CGFloat) -> [CGRect] {
        let gap = MonthMetrics.gridGap
        let cellWidth = max(0, floor((contentWidth - gap * 2) / 3))
        var frames: [CGRect] = []
        frames.reserveCapacity(rows.count)
        var y: CGFloat = 0
        var gridTop: CGFloat = 0
        var isFirstDay = true
        for row in rows {
            switch row {
            case .header:
                frames.append(CGRect(x: 0, y: 0, width: contentWidth, height: MonthMetrics.headerHeight))
                y = MonthMetrics.headerHeight
            case .day:
                y += isFirstDay ? MonthMetrics.headerToDays : MonthMetrics.daySpacing
                isFirstDay = false
                frames.append(CGRect(x: 0, y: y, width: contentWidth, height: MonthMetrics.dayHeaderHeight))
                y += MonthMetrics.dayHeaderHeight + MonthMetrics.dayHeaderToGrid
                gridTop = y
            case let .photo(_, item):
                let column = item % 3
                let line = item / 3
                let top = gridTop + CGFloat(line) * (MonthMetrics.photoHeight + gap)
                frames.append(CGRect(
                    x: CGFloat(column) * (cellWidth + gap),
                    y: top,
                    width: cellWidth,
                    height: MonthMetrics.photoHeight))
                y = top + MonthMetrics.photoHeight
            }
        }
        return frames
    }

    private func rebuildRows() {
        monthRows = months.map(rows(for:))
    }

    private func rows(for month: MonthSection) -> [MonthRow] {
        guard expandedMonthIDs.contains(month.id) else { return [.header] }
        var rows: [MonthRow] = [.header]
        for (dayIndex, day) in month.days.enumerated() {
            rows.append(.day(dayIndex))
            for itemIndex in day.items.indices {
                rows.append(.photo(day: dayIndex, item: itemIndex))
            }
        }
        return rows
    }

    /// 这个月每一张的体积都有了才显示总数，否则显示「—」，避免先露出一个偏小的数字。
    private func monthByteText(_ month: MonthSection) -> String {
        var total: Int64 = 0
        for day in month.days {
            for item in day.items {
                guard let bytes = byteSizes[item.identifier] else { return "—" }
                total += bytes
            }
        }
        return Formatters.displayByteSize(total)
    }

    private func applyYearTitle() {
        yearLabel.text = "in %d".aglocalFormat(with: SkyScanEngine.shared.year)
    }

    private func applySummary(days: Int, places: Int, photos: Int, videos: Int) {
        dayValue.text = "\(days)"
        placeValue.text = "\(places)"
        photoValue.text = "\(photos)"
        videoValue.text = "\(videos)"
    }

    private func reload() {
        loadToken += 1
        let token = loadToken
        // 不取消正在进行的反编码。取消会把已经发出的结果丢掉，扫描一刷新，城市就停在前几个。
        byteJob?.cancel()
        byteJob = nil
        let year = SkyScanEngine.shared.year
        let kind = selectedKind
        SkyScanEngine.shared.skyIdentifiers(year: year, kind: kind) { [weak self] ids in
            self?.buildSections(ids, token: token)
        }
    }

    /// 取这一类照片的日期、收藏，再按月、按天分组。
    /// 体积不在这里算：没缓存时每张都要读一次资源文件，几千张会让页面空白好几秒。先用缓存里有的，剩下的显示出来以后再补。
    private func buildSections(_ ids: [String], token: Int) {
        let calendar = Calendar.current
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let fetched = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
            var photos: [PhotoItem] = []
            var cachedBytes: [String: Int64] = [:]
            photos.reserveCapacity(fetched.count)
            fetched.enumerateObjects { asset, _, _ in
                let id = asset.localIdentifier
                let date = asset.creationDate ?? .distantPast
                photos.append(PhotoItem(
                    identifier: id,
                    asset: asset,
                    date: date,
                    isFavorite: asset.isFavorite,
                    isVideo: asset.mediaType == .video,
                    placeKey: Self.placeKey(for: asset.location)
                ))
                if let bytes = CleanByteCache.shared.cachedByteSize(forIdentifier: id) {
                    cachedBytes[id] = bytes
                }
            }
            let order = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
            photos.sort { (order[$0.identifier] ?? 0) < (order[$1.identifier] ?? 0) }

            var monthMap: [String: [PhotoItem]] = [:]
            for photo in photos {
                let parts = calendar.dateComponents([.year, .month], from: photo.date)
                let key = String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
                monthMap[key, default: []].append(photo)
            }
            var sections: [MonthSection] = []
            for key in monthMap.keys.sorted(by: >) {
                let items = monthMap[key] ?? []
                guard let sample = items.first,
                      let monthDate = calendar.date(from: calendar.dateComponents([.year, .month], from: sample.date)) else { continue }
                var dayMap: [String: [PhotoItem]] = [:]
                for photo in items {
                    let day = calendar.startOfDay(for: photo.date)
                    let dayKey = Self.dayFormatter.string(from: day) + "-" + key
                    dayMap[dayKey, default: []].append(photo)
                }
                let days: [DaySection] = dayMap.keys.sorted(by: >).compactMap { dayKey in
                    let dayItems = dayMap[dayKey] ?? []
                    guard let first = dayItems.first else { return nil }
                    let day = calendar.startOfDay(for: first.date)
                    let place = dayItems.compactMap(\.placeKey).first
                    return DaySection(
                        id: dayKey,
                        date: day,
                        dateText: Self.dayFormatter.string(from: day),
                        placeKey: place,
                        items: dayItems
                    )
                }
                sections.append(MonthSection(
                    id: key,
                    title: Self.monthFormatter.string(from: monthDate),
                    days: days
                ))
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, token == self.loadToken else { return }
                self.months = sections
                let valid = Set(sections.map(\.id))
                self.expandedMonthIDs = self.expandedMonthIDs.intersection(valid)
                if self.expandedMonthIDs.isEmpty, let newest = sections.first?.id {
                    self.expandedMonthIDs = [newest]
                }
                self.placeNames = Self.cachedPlaces(in: sections)
                // 已知的体积留着，换分类再回来不用重新显示「—」。
                self.byteSizes.merge(cachedBytes) { _, new in new }
                self.render()
                // 只反编码当前展开的那一组。别的月份等用户点开再查。
                self.enqueuePlaces(monthIDs: self.expandedMonthIDs, token: token, reset: true)
                self.fillMissingBytes(token: token)
            }
        }
    }

    private func render() {
        rebuildRows()
        applySummaryFromMonths()
        emptyLabel.isHidden = !months.isEmpty
        monthList.reloadData()
    }

    private func applySummaryFromMonths() {
        var days = 0
        var photoCount = 0
        var videoCount = 0
        for month in months {
            days += month.days.count
            for day in month.days {
                for item in day.items {
                    if item.isVideo { videoCount += 1 } else { photoCount += 1 }
                }
            }
        }
        applySummary(days: days, places: resolvedPlaceCount(), photos: photoCount, videos: videoCount)
    }

    private func resolvedPlaceCount() -> Int {
        Set(months.flatMap { $0.days.compactMap { day -> String? in
            guard let key = day.placeKey else { return nil }
            return placeNames[key]
        } }).count
    }

    /// 按月份从新到旧补体积。每算完一个月就更新那张卡片的标题，不用等全部算完。
    private func fillMissingBytes(token: Int) {
        let known = byteSizes
        let pending: [(monthID: String, ids: [String])] = months.compactMap { month in
            let ids = month.days.flatMap(\.items).map(\.identifier).filter { known[$0] == nil }
            return ids.isEmpty ? nil : (month.id, ids)
        }
        guard !pending.isEmpty else { return }
        let job = SkyByteJob()
        byteJob = job
        DispatchQueue.global(qos: .utility).async { [weak self] in
            for chunk in pending {
                if job.isCancelled { return }
                let sizes = CleanByteCache.shared.prefetch(identifiers: chunk.ids)
                DispatchQueue.main.async {
                    guard let self, !job.isCancelled, token == self.loadToken else { return }
                    self.byteSizes.merge(sizes) { _, new in new }
                    self.refreshMonthHeader(id: chunk.monthID)
                }
            }
        }
    }

    private func refreshMonthHeader(id: String) {
        guard let section = months.firstIndex(where: { $0.id == id }),
              section < monthList.numberOfSections else { return }
        let path = IndexPath(item: 0, section: section)
        guard let cell = monthList.cellForItem(at: path) as? SkyMonthHeaderCell else { return }
        cell.setSizeText(monthByteText(months[section]))
    }

    private func dayTitle(_ day: DaySection) -> String {
        guard let key = day.placeKey, let place = placeNames[key], !place.isEmpty else {
            return day.dateText
        }
        return "\(day.dateText) · \(place)"
    }

    /// 地点名回来后，只改屏幕上那几天的标题。滚出去的格子下次出现时会按新名字配置。
    private func refreshPlaceTitles() {
        for path in monthList.indexPathsForVisibleItems {
            guard case let .day(dayIndex) = row(at: path),
                  let cell = monthList.cellForItem(at: path) as? SkyDayHeaderCell else { continue }
            cell.setTitle(dayTitle(months[path.section].days[dayIndex]))
        }
        placeValue.text = "\(resolvedPlaceCount())"
    }

    private func row(at path: IndexPath) -> MonthRow? {
        guard monthRows.indices.contains(path.section),
              monthRows[path.section].indices.contains(path.item) else { return nil }
        return monthRows[path.section][path.item]
    }

    private static func cachedPlaces(in sections: [MonthSection]) -> [String: String] {
        var names: [String: String] = [:]
        for month in sections {
            for day in month.days {
                guard let key = day.placeKey, let name = placeCache[key] else { continue }
                names[key] = name
            }
        }
        return names
    }

    /// 把指定月份里还没有城市的坐标排进队列。`reset` 用于换分类或重新进页，丢掉还没发出的旧队列。
    private func enqueuePlaces(monthIDs: Set<String>, token: Int, reset: Bool) {
        if reset {
            placeQueue.removeAll()
            geocodeGeneration += 1
            geocodeRetries.removeAll()
            placePumpActive = false
        }
        let targets = months.filter { monthIDs.contains($0.id) }
        let missingLocation = targets.flatMap(\.days).filter { $0.placeKey == nil }.count
        if missingLocation > 0 {
            let titles = targets.map(\.title).joined(separator: "、")
            print("[SkyPlace] \(titles) 有 \(missingLocation) 天没有坐标，这些天不会出现城市")
        }
        var queued = Set(placeQueue)
        var filledFromCache = false
        for month in targets {
            for day in month.days {
                guard let key = day.placeKey else { continue }
                if let cached = Self.placeCache[key] {
                    if placeNames[key] != cached {
                        placeNames[key] = cached
                        filledFromCache = true
                    }
                    continue
                }
                if Self.placeGaveUp.contains(key) || queued.contains(key) { continue }
                queued.insert(key)
                placeQueue.append(key)
            }
        }
        if filledFromCache { refreshPlaceTitles() }
        guard !placeQueue.isEmpty, !placePumpActive else { return }
        pumpPlaces(token: token, generation: geocodeGeneration)
    }

    private static func rememberPlace(_ name: String, for key: String) {
        placeCache[key] = name
        UserDefaults.standard.set(placeCache, forKey: placeCacheDefaultsKey)
    }

    /// 苹果的反编码有频率限制，而且同一个 CLGeocoder 同时只能有一个请求。
    /// 请求之间留出间隔；上一轮还没回来时只等，不另开一个。
    private func pumpPlaces(token: Int, generation: Int) {
        guard token == loadToken, generation == geocodeGeneration else { return }
        guard !placeQueue.isEmpty else {
            placePumpActive = false
            return
        }
        placePumpActive = true
        if geocoder.isGeocoding {
            schedulePump(token: token, generation: generation, after: 0.3)
            return
        }
        let key = placeQueue.removeFirst()
        if let cached = Self.placeCache[key] {
            if placeNames[key] != cached {
                placeNames[key] = cached
                refreshPlaceTitles()
            }
            pumpPlaces(token: token, generation: generation)
            return
        }
        if Self.placeGaveUp.contains(key) {
            pumpPlaces(token: token, generation: generation)
            return
        }
        guard let location = SkyPlace.location(from: key) else {
            print("[SkyPlace] \(key) 坐标拆不开，跳过反编码")
            Self.placeGaveUp.insert(key)
            pumpPlaces(token: token, generation: generation)
            return
        }
        geocoder.reverseGeocodeLocation(location, preferredLocale: .current) { [weak self] marks, error in
            DispatchQueue.main.async {
                self?.finishGeocode(
                    key: key,
                    marks: marks,
                    error: error,
                    token: token,
                    generation: generation
                )
            }
        }
    }

    private func finishGeocode(key: String,
                               marks: [CLPlacemark]?,
                               error: Error?,
                               token: Int,
                               generation: Int) {
        if let error, SkyPlace.isCancelled(error) { return }
        // 先收下已经到手的地名。列表就算刚被扫描刷新换掉，下次也不用再问一次。
        if let mark = marks?.first, let city = SkyPlace.city(from: mark) {
            Self.rememberPlace(city.text, for: key)
            guard token == loadToken, generation == geocodeGeneration else { return }
            if city.source != "locality" {
                print("[SkyPlace] \(key) 没有 locality，改用 \(city.source)：\(city.text)")
            }
            placeNames[key] = city.text
            refreshPlaceTitles()
            schedulePump(token: token, generation: generation, after: 0.8)
            return
        }
        guard token == loadToken, generation == geocodeGeneration else { return }
        if let error {
            let reason = SkyPlace.describe(error)
            let attempts = geocodeRetries[key, default: 0]
            if SkyPlace.shouldRetry(error), attempts < 1 {
                geocodeRetries[key] = attempts + 1
                print("[SkyPlace] \(key) 反编码失败，1.2 秒后重试: \(reason)")
                placeQueue.insert(key, at: 0)
                schedulePump(token: token, generation: generation, after: 1.2)
                return
            }
            print("[SkyPlace] \(key) 反编码失败，这次先跳过，下次进入还会再试: \(reason)")
            schedulePump(token: token, generation: generation, after: 0.8)
            return
        }
        if let mark = marks?.first {
            print("[SkyPlace] \(key) 反编码没有可用地名，本次启动不再重试: \(SkyPlace.dump(mark))")
        } else {
            print("[SkyPlace] \(key) 反编码没有结果，本次启动不再重试")
        }
        Self.placeGaveUp.insert(key)
        schedulePump(token: token, generation: generation, after: 0.8)
    }

    private func schedulePump(token: Int, generation: Int, after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.pumpPlaces(token: token, generation: generation)
        }
    }

    private func makeCard() -> UIView {
        let card = UIView()
        card.backgroundColor = UIColor.white.withAlphaComponent(0.9)
        card.layer.cornerRadius = 24.fit
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.white.cgColor
        card.layer.shadowColor = UIColor(hex: 0x5B8ED5).cgColor
        card.layer.shadowOpacity = 0.15
        card.layer.shadowRadius = 10.fit
        card.layer.shadowOffset = CGSize(width: 0, height: 8.fit)
        return card
    }

    private func summaryColumn(value: UILabel, caption: String) -> UIView {
        value.font = Theme.Font.bold(20)
        value.textColor = Theme.Color.textPrimary
        value.textAlignment = .center
        let captionLabel = UILabel()
        captionLabel.text = caption
        captionLabel.font = Theme.Font.medium(12)
        captionLabel.textColor = Theme.Color.textSecondary
        captionLabel.textAlignment = .center
        let column = UIStackView(arrangedSubviews: [value, captionLabel])
        column.axis = .vertical
        column.spacing = 4.fit
        column.alignment = .center
        return column
    }

    private static func placeKey(for location: CLLocation?) -> String? {
        guard let location else { return nil }
        return SkyPlace.key(for: location)
    }

    @objc private func goBack() {
        navigationController?.popViewController(animated: true)
    }

    @objc private func showYearPicker() {
        SkyYearPickerController.present(from: self)
    }

    /// 只重排这一个月。其他月份的格子和滚动位置不动。
    private func toggleMonth(at section: Int) {
        guard months.indices.contains(section), monthRows.indices.contains(section) else { return }
        let id = months[section].id
        let expanding = !expandedMonthIDs.contains(id)
        if expanding {
            expandedMonthIDs.insert(id)
            // 格子刷新前先铺上缓存里已有的城市，避免展开后再闪一次。
            applyCachedCities(in: months[section])
        } else {
            expandedMonthIDs.remove(id)
        }
        monthRows[section] = rows(for: months[section])
        UIView.performWithoutAnimation {
            monthList.reloadSections(IndexSet(integer: section))
        }
        guard expanding else { return }
        enqueuePlaces(monthIDs: [id], token: loadToken, reset: false)
    }

    /// 这个月里缓存过的城市直接写上，不再发请求。
    private func applyCachedCities(in month: MonthSection) {
        var changed = false
        for day in month.days {
            guard let key = day.placeKey, let name = Self.placeCache[key] else { continue }
            guard placeNames[key] != name else { continue }
            placeNames[key] = name
            changed = true
        }
        if changed { refreshPlaceTitles() }
    }

    /// Clean 是天空相册的清理入口。先过订阅页，通过后再进当天详情。删除确认仍留在详情页。
    private func cleanDay(section: Int, dayIndex: Int) {
        guard months.indices.contains(section),
              months[section].days.indices.contains(dayIndex) else { return }
        let day = months[section].days[dayIndex]
        guard !day.items.isEmpty else { return }
        SubManager.gate(.clean) { [weak self] in
            self?.openPhoto(day: day, index: 0)
        }
    }

    private func openPhoto(day: DaySection, index: Int) {
        let viewer = SkyPhotoController(
            titleText: dayTitle(day),
            identifiers: day.items.map(\.identifier),
            startIndex: index
        )
        viewer.onLibraryChange = { [weak self] in
            self?.reload()
        }
        navigationController?.pushViewController(viewer, animated: true)
    }

    @objc private func onScanUpdate() {
        guard view.window != nil else { return }
        displayedYear = SkyScanEngine.shared.year
        applyYearTitle()
        reload()
    }
}

extension SkyListController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    func numberOfSections(in collectionView: UICollectionView) -> Int {
        collectionView === monthList ? monthRows.count : 1
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        guard collectionView === monthList else { return kinds.count }
        return monthRows.indices.contains(section) ? monthRows[section].count : 0
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        guard collectionView === monthList else {
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: SkyCleanFilterCell.reuseID, for: indexPath)
            guard let filter = cell as? SkyCleanFilterCell else { return cell }
            let kind = kinds[indexPath.item]
            filter.configure(title: kind.title, selected: kind == selectedKind)
            return filter
        }
        let month = months[indexPath.section]
        switch row(at: indexPath) {
        case let .day(dayIndex):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: SkyDayHeaderCell.reuseID, for: indexPath) as! SkyDayHeaderCell
            cell.setTitle(dayTitle(month.days[dayIndex]))
            let section = indexPath.section
            cell.onClean = { [weak self] in
                self?.cleanDay(section: section, dayIndex: dayIndex)
            }
            return cell
        case let .photo(dayIndex, itemIndex):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: SkyMomentPhotoCell.reuseID, for: indexPath) as! SkyMomentPhotoCell
            cell.configure(month.days[dayIndex].items[itemIndex])
            return cell
        case .header, .none:
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: SkyMonthHeaderCell.reuseID, for: indexPath) as! SkyMonthHeaderCell
            cell.configure(
                title: month.title,
                sizeText: monthByteText(month),
                expanded: expandedMonthIDs.contains(month.id))
            return cell
        }
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        CGSize(width: 106.fit, height: 36.fit)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard collectionView === monthList else {
            let kind = kinds[indexPath.item]
            guard kind != selectedKind else { return }
            selectedKind = kind
            Statistics.trackSkyTypeSwitch(kind)
            filters.reloadData()
            filters.scrollToItem(at: indexPath, at: .centeredHorizontally, animated: true)
            reload()
            return
        }
        collectionView.deselectItem(at: indexPath, animated: false)
        switch row(at: indexPath) {
        case .header:
            toggleMonth(at: indexPath.section)
        case let .photo(dayIndex, itemIndex):
            openPhoto(day: months[indexPath.section].days[dayIndex], index: itemIndex)
        case .day, .none:
            break
        }
    }
}

/// 天空列表的体积任务。只用来让后台循环知道这一轮已经作废。
private final class SkyByteJob {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

/// 月份白卡片，画在整个 section 下面。样式和概览卡片一致。
private final class SkyMonthCardBackground: UICollectionReusableView {

    static let kind = "SkyMonthCardBackground"

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.white.withAlphaComponent(0.9)
        layer.cornerRadius = 24.fit
        layer.borderWidth = 1
        layer.borderColor = UIColor.white.cgColor
        layer.shadowColor = UIColor(hex: 0x5B8ED5).cgColor
        layer.shadowOpacity = 0.15
        layer.shadowRadius = 10.fit
        layer.shadowOffset = CGSize(width: 0, height: 8.fit)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 给阴影一条固定路径，滚动时不用每帧按透明度重算阴影形状。
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 24.fit).cgPath
    }
}

/// 月份标题：箭头、月份名、这个月的体积。点整行展开或收起。
private final class SkyMonthHeaderCell: UICollectionViewCell {

    static let reuseID = "SkyMonthHeaderCell"

    private let chevron = UIImageView(image: UIImage(named: "ic_Expand"))
    private let titleLabel = UILabel()
    private let sizeLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        chevron.contentMode = .scaleAspectFit
        if chevron.image == nil {
            print("[SkyClean] ic_Expand 资源缺失，月份标题没有箭头")
        }
        titleLabel.font = Theme.Font.bold(16)
        titleLabel.textColor = Theme.Color.textPrimary
        sizeLabel.font = Theme.Font.medium(12)
        sizeLabel.textColor = Theme.Color.textSecondary
        sizeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        contentView.addSubviews(chevron, titleLabel, sizeLabel)
        chevron.snp.makeConstraints { make in
            make.leading.centerY.equalToSuperview()
            make.size.equalTo(12.fit)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalTo(chevron.snp.trailing).offset(8.fit)
            make.centerY.equalToSuperview()
            make.trailing.lessThanOrEqualTo(sizeLabel.snp.leading).offset(-8.fit)
        }
        sizeLabel.snp.makeConstraints { make in
            make.trailing.centerY.equalToSuperview()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(title: String, sizeText: String, expanded: Bool) {
        titleLabel.text = title
        sizeLabel.text = sizeText
        chevron.transform = expanded ? CGAffineTransform(rotationAngle: .pi / 2) : .identity
        accessibilityTraits = .button
        accessibilityLabel = title
    }

    func setSizeText(_ text: String) {
        sizeLabel.text = text
    }
}

/// 每天的标题行：日期（有地点时带地点）和右侧 Clean。
private final class SkyDayHeaderCell: UICollectionViewCell {

    static let reuseID = "SkyDayHeaderCell"

    var onClean: (() -> Void)?

    private let titleLabel = UILabel()
    private let cleanButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = Theme.Font.bold(12)
        titleLabel.textColor = Theme.Color.textPrimary

        cleanButton.setTitle("Clean".aglocal, for: .normal)
        cleanButton.setTitleColor(Theme.Color.accent, for: .normal)
        cleanButton.titleLabel?.font = Theme.Font.bold(12)
        cleanButton.backgroundColor = UIColor(hex: 0xECF3FF)
        cleanButton.layer.cornerRadius = 12.fit
        cleanButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 10.fit, bottom: 0, right: 10.fit)
        cleanButton.addTarget(self, action: #selector(tapClean), for: .touchUpInside)
        cleanButton.setContentHuggingPriority(.required, for: .horizontal)
        cleanButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        contentView.addSubviews(titleLabel, cleanButton)
        cleanButton.snp.makeConstraints { make in
            make.trailing.centerY.equalToSuperview()
            make.height.equalTo(24.fit)
            make.width.greaterThanOrEqualTo(54.fit)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.centerY.equalToSuperview()
            make.trailing.lessThanOrEqualTo(cleanButton.snp.leading).offset(-8.fit)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        onClean = nil
    }

    func setTitle(_ text: String) {
        titleLabel.text = text
    }

    @objc private func tapClean() {
        onClean?()
    }
}

/// 一天里的一张照片。收藏的左下角带爱心，视频中间带播放按钮。
private final class SkyMomentPhotoCell: UICollectionViewCell {

    static let reuseID = "SkyMomentPhotoCell"

    private let photoView = UIImageView()
    private let heartView = UIImageView(image: UIImage(named: "ic_yearbook_heart"))
    private let playView = UIImageView(image: UIImage(named: "btn_scan_video"))
    private var identifier: String?
    private var requestID: PHImageRequestID?

    override init(frame: CGRect) {
        super.init(frame: frame)
        photoView.contentMode = .scaleAspectFill
        photoView.clipsToBounds = true
        photoView.layer.cornerRadius = 10.fit
        photoView.backgroundColor = Theme.Color.emptyFill
        heartView.contentMode = .scaleAspectFit
        heartView.isHidden = true
        playView.contentMode = .scaleAspectFit
        playView.isHidden = true
        playView.isUserInteractionEnabled = false
        if playView.image == nil {
            print("[SkyClean] btn_scan_video 资源缺失，视频播放按钮不显示")
        }
        contentView.addSubview(photoView)
        photoView.addSubviews(heartView, playView)
        photoView.snp.makeConstraints { $0.edges.equalToSuperview() }
        heartView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(5.fit)
            make.bottom.equalToSuperview().offset(-5.fit)
            make.size.equalTo(16.fit)
        }
        playView.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(20.fit)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        AssetImageLoader.shared.cancel(requestID)
        requestID = nil
        identifier = nil
        photoView.image = nil
        heartView.isHidden = true
        playView.isHidden = true
    }

    fileprivate func configure(_ item: SkyListController.PhotoItem) {
        heartView.isHidden = !item.isFavorite
        playView.isHidden = !item.isVideo
        if identifier == item.identifier, photoView.image != nil { return }
        AssetImageLoader.shared.cancel(requestID)
        identifier = item.identifier
        photoView.image = nil
        let expected = item.identifier
        requestID = AssetImageLoader.shared.requestThumbnail(
            for: item.asset,
            targetSize: CGSize(width: 110.fit, height: 83.fit)
        ) { [weak self] image in
            guard let self, self.identifier == expected else { return }
            self.photoView.image = image
        }
    }
}

/// 顶部分类胶囊。选中用 btn_active，未选中是白底。
private final class SkyCleanFilterCell: UICollectionViewCell {

    static let reuseID = "SkyCleanFilterCell"

    private let activeView = UIImageView()
    private let fill = UIView()
    private let titleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        contentView.clipsToBounds = false
        activeView.image = UIImage(named: "btn_active")
        activeView.contentMode = .scaleToFill
        fill.layer.cornerRadius = 18.fit
        fill.clipsToBounds = true
        titleLabel.textAlignment = .center
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7
        contentView.addSubviews(activeView, fill)
        fill.addSubview(titleLabel)
        activeView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(-12.fit)
            make.trailing.equalToSuperview().offset(12.fit)
            make.top.equalToSuperview().offset(-6.fit)
            make.bottom.equalToSuperview().offset(18.fit)
        }
        fill.snp.makeConstraints { $0.edges.equalToSuperview() }
        titleLabel.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.leading.greaterThanOrEqualToSuperview().offset(8.fit)
            make.trailing.lessThanOrEqualToSuperview().offset(-8.fit)
        }
        contentView.layer.shadowOffset = CGSize(width: 0, height: 7.fit)
        contentView.layer.shadowRadius = 6.fit
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        contentView.layer.shadowPath = UIBezierPath(roundedRect: contentView.bounds, cornerRadius: 18.fit).cgPath
    }

    func configure(title: String, selected: Bool) {
        titleLabel.text = title
        activeView.isHidden = !selected
        if selected {
            fill.backgroundColor = .clear
            fill.layer.borderWidth = 0
            titleLabel.font = Theme.Font.bold(14)
            titleLabel.textColor = .white
            contentView.layer.shadowOpacity = 0
        } else {
            fill.backgroundColor = UIColor.white.withAlphaComponent(0.88)
            fill.layer.borderWidth = 1
            fill.layer.borderColor = UIColor.white.cgColor
            titleLabel.font = Theme.Font.semibold(14)
            titleLabel.textColor = Theme.Color.textPrimary.withAlphaComponent(0.7)
            contentView.layer.shadowColor = UIColor(hex: 0x7F9FBF).cgColor
            contentView.layer.shadowOpacity = 0.14
        }
    }
}
