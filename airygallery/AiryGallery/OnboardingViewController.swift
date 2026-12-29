//
//  OnboardingViewController.swift
//  AiryGallery
//
//  首次启动引导页（对齐 Figma 1039:4953）。
//  插图在上，底部渐隐用 mask_guide。下半部分铺 guide_bg。
//  标题固定两行，说明固定三行，指示点和按钮在文案下面。
//

import UIKit
import SnapKit
import SwifterKnife

/// 引导页完成状态（进入过一次主页后不再展示）
enum OnboardingStore {
    private static let key = "litegallery.hasCompletedOnboarding"

    static var hasCompleted: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

final class OnboardingViewController: UIViewController {

    /// 引导结束回调（由 AppDelegate 切到主 Tab）
    var onFinished: (() -> Void)?

    private struct Page {
        let imageName: String
        let titleKey: String
        let bodyKey: String
    }

    private let pages: [Page] = [
        .init(
            imageName: "img_guide_moments",
            titleKey: "Every Sky Has Its Moment",
            bodyKey: "Sunrises, sunsets, cloudy days, and clear skies. They're more than photos—they're little moments worth remembering."
        ),
        .init(
            imageName: "img_guide_yearbook",
            titleKey: "Build Your Sky Yearbook",
            bodyKey: "Some days begin with sunrise. Some end in color. Collect them all, and make your own sky yearbook."
        ),
        .init(
            imageName: "img_guide_clean",
            titleKey: "Make Room for New Skies",
            bodyKey: "Clear away the duplicates. Keep the moments that matter, and make space for what comes next."
        ),
    ]

    private let backdrop = CAGradientLayer()
    /// 下半部分底图。设计稿高 290，贴在屏幕底，三页共用，不跟着插图横滑。
    private let guideBackground = UIImageView()
    private var pageCollection: UICollectionView!
    private let pageDots = OnboardingPageDots(count: 3)
    private let nextButton = UIButton(type: .custom)
    private var currentPage = 0
    /// 按钮翻页的动画。手指中途拖动时要停在当前位置，不能再弹到目标页。
    private var pageAnimator: UIViewPropertyAnimator?
    /// 上次按页宽排过版的尺寸。尺寸没变就不要重建布局，否则按钮翻页的每一帧都会被掐断。
    private var collectionSize: CGSize = .zero

    override func viewDidLoad() {
        super.viewDidLoad()
        backdrop.colors = [
            UIColor(hex: 0xF6F8FF).cgColor,
            UIColor(hex: 0xFBFCFF).cgColor
        ]
        backdrop.startPoint = CGPoint(x: 0.5, y: 0)
        backdrop.endPoint = CGPoint(x: 0.5, y: 1)
        view.layer.addSublayer(backdrop)
        setupGuideBackground()
        setupCollection()
        setupBottomChrome()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        backdrop.frame = view.bounds
        guard pageCollection != nil else { return }
        let size = pageCollection.bounds.size
        guard size.width > 1, size.height > 1 else { return }
        let widthChanged = abs(size.width - collectionSize.width) > 0.5
        let heightChanged = abs(size.height - collectionSize.height) > 0.5
        guard widthChanged || heightChanged else { return }
        collectionSize = size
        if let layout = pageCollection.collectionViewLayout as? UICollectionViewFlowLayout {
            layout.itemSize = size
        }
        pageCollection.collectionViewLayout.invalidateLayout()
    }

    // MARK: - UI

    /// 下半部分背景。切图 390×290，铺满屏幕宽度并贴底。
    /// 必须放在翻页容器下面：单元格是透明的，文案才能露在这张图上。
    private func setupGuideBackground() {
        guideBackground.image = UIImage(named: "guide_bg")
        guideBackground.contentMode = .scaleToFill
        guideBackground.clipsToBounds = true
        guideBackground.isUserInteractionEnabled = false
        if guideBackground.image == nil {
            print("[Onboarding] guide_bg 资源缺失，下半部分只剩渐变底色")
        }
        view.addSubview(guideBackground)
        guideBackground.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.height.equalTo(300.fit)
        }
    }

    private func setupCollection() {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0

        pageCollection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        pageCollection.backgroundColor = .clear
        pageCollection.isOpaque = false
        pageCollection.isPagingEnabled = true
        pageCollection.showsHorizontalScrollIndicator = false
        pageCollection.bounces = true
        pageCollection.contentInsetAdjustmentBehavior = .never
        pageCollection.dataSource = self
        pageCollection.delegate = self
        pageCollection.register(OnboardingPageCell.self, forCellWithReuseIdentifier: OnboardingPageCell.reuseID)

        view.addSubview(pageCollection)
        pageCollection.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }

    private func setupBottomChrome() {
        nextButton.adjustsImageWhenHighlighted = false
        nextButton.accessibilityLabel = "Next".aglocal
        if let image = UIImage(named: "btn_guide_next") {
            nextButton.setImage(image, for: .normal)
        } else {
            nextButton.backgroundColor = Theme.Color.accent
            nextButton.layer.cornerRadius = 32.fit
            print("[Onboarding] btn_guide_next 资源缺失，下一步按钮改用纯色")
        }
        nextButton.imageView?.contentMode = .scaleAspectFit
        nextButton.contentHorizontalAlignment = .fill
        nextButton.contentVerticalAlignment = .fill
        nextButton.addTarget(self, action: #selector(tapNext), for: .touchUpInside)

        view.addSubviews(pageDots, nextButton)
        // 切图是 100pt，圆钮在切图内部偏上。底边距 12，右边距 14，和设计稿一致。
        nextButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-14.fit)
            make.bottom.equalToSuperview().offset(-12.fit)
            make.size.equalTo(100.fit)
        }
        pageDots.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(36.fit)
            make.centerY.equalTo(nextButton.snp.centerY).offset(-6.fit)
            make.height.equalTo(44.fit)
        }
        pageDots.setCurrent(0)
    }

    // MARK: - 动作

    @objc private func tapNext() {
        guard pageAnimator?.isRunning != true else { return }
        guard currentPage < pages.count - 1 else {
            finishOnboarding()
            return
        }
        let next = currentPage + 1
        let width = pageCollection.bounds.width
        guard width > 1 else { return }
        currentPage = next
        pageDots.setCurrent(next)
        turnToPage(next, width: width)
    }

    /// 分页开关会把系统的 scrollToItem 动画从中途掐成两段。按钮翻页改成一次缓动，结束后再交还手指分页。
    private func turnToPage(_ page: Int, width: CGFloat) {
        let target = CGPoint(x: width * CGFloat(page), y: pageCollection.contentOffset.y)
        pageCollection.isPagingEnabled = false
        let animator = UIViewPropertyAnimator(duration: 0.42, curve: .easeInOut) {
            self.pageCollection.contentOffset = target
        }
        animator.addCompletion { [weak self] _ in
            guard let self else { return }
            self.pageCollection.isPagingEnabled = true
            self.pageAnimator = nil
            self.syncPageFromScroll()
        }
        pageAnimator = animator
        animator.startAnimation()
    }

    /// 手指接管时停在当前露出的位置，避免动画和拖动抢 contentOffset。
    private func stopTurnAnimation() {
        guard let animator = pageAnimator else { return }
        if animator.isRunning {
            animator.pauseAnimation()
            animator.stopAnimation(false)
            animator.finishAnimation(at: .current)
        }
        pageAnimator = nil
        pageCollection.isPagingEnabled = true
    }

    private func finishOnboarding() {
        OnboardingStore.hasCompleted = true
        onFinished?()
    }

    private func syncPageFromScroll() {
        let width = max(pageCollection.bounds.width, 1)
        let page = Int(round(pageCollection.contentOffset.x / width))
        let clamped = max(0, min(page, pages.count - 1))
        guard clamped != currentPage else { return }
        currentPage = clamped
        pageDots.setCurrent(clamped)
    }
}

// MARK: - UICollectionView

extension OnboardingViewController: UICollectionViewDataSource,
                                    UICollectionViewDelegateFlowLayout {

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        pages.count
    }

    func collectionView(_ collectionView: UICollectionView,
                        cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: OnboardingPageCell.reuseID,
            for: indexPath) as! OnboardingPageCell
        let page = pages[indexPath.item]
        cell.configure(
            imageName: page.imageName,
            title: page.titleKey.aglocal,
            body: page.bodyKey.aglocal)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        collectionView.bounds.size
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        stopTurnAnimation()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        syncPageFromScroll()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            syncPageFromScroll()
        }
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        syncPageFromScroll()
    }
}

// MARK: - 单页：插图 + 渐隐 + 文案

private final class OnboardingPageCell: UICollectionViewCell {
    static let reuseID = "OnboardingPageCell"

    private let illustrationView = UIImageView()
    private let fadeView = UIImageView()
    private let titleLabel = UILabel()
    private let bodyLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupUI() {
        contentView.backgroundColor = .clear
        contentView.isOpaque = false
        backgroundColor = .clear
        isOpaque = false

        illustrationView.contentMode = .scaleAspectFill
        illustrationView.clipsToBounds = true

        fadeView.image = UIImage(named: "mask_guide")
        fadeView.contentMode = .scaleToFill
        fadeView.isUserInteractionEnabled = false
        if fadeView.image == nil {
            print("[Onboarding] mask_guide 资源缺失，插图底部不会渐隐")
        }

        // 设计稿标题两行（28/34），说明三行（14/20）。行数写死，翻译再长也只截断。
        titleLabel.numberOfLines = 2
        titleLabel.lineBreakMode = .byTruncatingTail
        bodyLabel.numberOfLines = 3
        bodyLabel.lineBreakMode = .byWordWrapping
        // 高度如果刚好等于行高乘行数，最后一行会被整行丢掉。多留几磅，第三行才出得来。
        bodyLabel.setContentCompressionResistancePriority(.required, for: .vertical)

        contentView.addSubviews(illustrationView, fadeView, titleLabel, bodyLabel)

        // 文案从底部按钮上方排。底边距 136 是设计稿里文案块到屏幕底的距离，按钮和指示点在这块下面。
        bodyLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(36.fit)
            make.trailing.equalToSuperview().offset(-36.fit)
            make.bottom.equalToSuperview().offset(-136.fit)
            make.height.equalTo(68.fit)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(40.fit)
            make.trailing.equalToSuperview().offset(-40.fit)
            make.bottom.equalTo(bodyLabel.snp.top).offset(-12.fit)
            make.height.equalTo(68.fit)
        }
        // 插图只占标题上方。矮屏时变矮，两行标题和三行说明仍留在屏幕里。
        illustrationView.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
            make.bottom.equalTo(titleLabel.snp.top).offset(-14.fit)
        }
        // mask_guide 贴在插图底部、标题正上方，高 84。把插图下沿渐隐到页面底色。
        fadeView.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.bottom.equalTo(illustrationView).offset(0.fit)
            make.height.equalTo(80.fit)
        }
        contentView.bringSubviewToFront(fadeView)
    }

    func configure(imageName: String, title: String, body: String) {
        illustrationView.image = UIImage(named: imageName)
        if illustrationView.image == nil {
            print("[Onboarding] 插图资源缺失: \(imageName)")
        }
        titleLabel.attributedText = Self.styled(
            title,
            font: Theme.Font.bold(28),
            color: Theme.Color.textPrimary,
            lineHeight: 34.fit)
        bodyLabel.attributedText = Self.styled(
            body,
            font: Theme.Font.medium(14),
            color: Theme.Color.textSecondary,
            lineHeight: 20.fit)
    }

    private static func styled(_ text: String, font: UIFont, color: UIColor, lineHeight: CGFloat) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byWordWrapping
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        // 自定义字体的行盒比设定行高矮，不把基线上移的话，最后一行会画到标签外面被裁掉。
        let baseline = (lineHeight - font.lineHeight) / 2
        return NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style,
            .baselineOffset: baseline
        ])
    }
}

// MARK: - 页面指示点

private final class OnboardingPageDots: UIView {

    private var dots: [UIView] = []

    init(count: Int) {
        super.init(frame: .zero)
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 0
        addSubview(stack)
        stack.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        for _ in 0..<count {
            let slot = UIView()
            let dot = UIView()
            slot.addSubview(dot)
            stack.addArrangedSubview(slot)
            slot.snp.makeConstraints { make in
                make.width.equalTo(32.fit)
                make.height.equalTo(44.fit)
            }
            dot.layer.cornerRadius = 4.fit
            dot.snp.makeConstraints { make in
                make.center.equalToSuperview()
                make.size.equalTo(8.fit)
            }
            dots.append(dot)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setCurrent(_ index: Int) {
        for (i, dot) in dots.enumerated() {
            dot.backgroundColor = i == index ? Theme.Color.accent : UIColor(hex: 0xD5DCEA)
        }
    }
}
