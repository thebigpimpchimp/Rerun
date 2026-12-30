import UIKit

/// Stills from across the whole video. Pick one to jump there.
/// This is UIKit because the player's info panel won't let the remote into SwiftUI buttons.
final class TimelinePanel: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private let frames: [Storyboard.Frame]
    private let chapters: [Chapter]
    private let currentTime: () -> Double
    private let onSelect: (Double) -> Void
    private var collection: UICollectionView!

    init(frames: [Storyboard.Frame], chapters: [Chapter], currentTime: @escaping () -> Double, onSelect: @escaping (Double) -> Void) {
        self.frames = frames
        self.chapters = chapters
        self.currentTime = currentTime
        self.onSelect = onSelect
        super.init(nibName: nil, bundle: nil)
        title = "Timeline"
        preferredContentSize = CGSize(width: 0, height: 270)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Made in code only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: 280, height: 210)
        layout.minimumLineSpacing = 40
        layout.sectionInset = UIEdgeInsets(top: 0, left: 40, bottom: 0, right: 40)

        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        collection.remembersLastFocusedIndexPath = true
        collection.dataSource = self
        collection.delegate = self
        collection.register(StillCell.self, forCellWithReuseIdentifier: "still")

        let background = UIVisualEffectView(effect: Self.glass)
        background.clipsToBounds = true
        background.layer.cornerRadius = 44
        background.layer.cornerCurve = .continuous
        for child in [background, collection!] as [UIView] {
            child.frame = view.bounds
            child.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(child)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let now = currentTime()
        guard let nearest = frames.lastIndex(where: { $0.time <= now }) else { return }
        view.layoutIfNeeded()
        collection.scrollToItem(at: IndexPath(item: nearest, section: 0), at: .centeredHorizontally, animated: false)
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] { [collection] }

    private static var glass: UIVisualEffect {
        if #available(tvOS 26.0, *) { UIGlassEffect() } else { UIBlurEffect(style: .regular) }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { frames.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "still", for: indexPath) as! StillCell
        let frame = frames[indexPath.item]
        cell.show(frame, chapter: chapters.count > 1 ? chapters.last { $0.start <= frame.time }?.title : nil)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onSelect(frames[indexPath.item].time)
    }
}

private final class StillCell: UICollectionViewCell {
    private let picture = UIImageView()
    private let label = UILabel()
    private var loading: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.frame = CGRect(x: 0, y: 0, width: 280, height: 158)
        picture.contentMode = .scaleAspectFill
        picture.backgroundColor = UIColor(white: 1, alpha: 0.08)
        picture.clipsToBounds = true
        picture.layer.cornerRadius = 14
        label.frame = CGRect(x: 0, y: 174, width: 280, height: 32)
        contentView.addSubview(picture)
        contentView.addSubview(label)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Made in code only") }

    func show(_ frame: Storyboard.Frame, chapter: String?) {
        let size: CGFloat = 23
        let text = NSMutableAttributedString(string: frame.time.asClock, attributes: [
            .font: UIFont.monospacedDigitSystemFont(ofSize: size, weight: .medium), .foregroundColor: UIColor.white,
        ])
        if let chapter {
            text.append(NSAttributedString(string: "  \(chapter)", attributes: [
                .font: UIFont.systemFont(ofSize: size), .foregroundColor: UIColor(white: 1, alpha: 0.65),
            ]))
        }
        label.attributedText = text
        accessibilityLabel = "Jump to \(frame.time.asClock)"

        picture.image = nil
        loading?.cancel()
        loading = Task { [weak self] in
            let still = await ImageStore.still(frame)
            if !Task.isCancelled { self?.picture.image = still }
        }
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        coordinator.addCoordinatedAnimations { [self] in
            picture.transform = isFocused ? CGAffineTransform(scaleX: 1.08, y: 1.08) : .identity
            picture.layer.borderWidth = isFocused ? 5 : 0
            picture.layer.borderColor = UIColor.white.cgColor
        }
    }
}
