import UIKit

enum Christmas {
    static let pine = UIColor(red: 0.035, green: 0.20, blue: 0.19, alpha: 1)
    static let gold = UIColor(red: 1, green: 0.85, blue: 0.55, alpha: 1)
    static let berry = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.50, blue: 0.55, alpha: 1)
            : UIColor(red: 0.72, green: 0.11, blue: 0.24, alpha: 1)
    }

    // Keep the decoration behind the buttons and out of the accessibility tree.
    static let snowflakes = UIGraphicsImageRenderer(size: CGSize(width: 156, height: 20)).image { _ in
        let flake = UIImage(systemName: "snowflake")?.withTintColor(gold, renderingMode: .alwaysOriginal)
        for x: CGFloat in [4, 138] {
            flake?.draw(in: CGRect(x: x, y: 3, width: 14, height: 14), blendMode: .normal, alpha: 0.75)
        }
    }
}

final class ChristmasHeader: UIView {
    private let brand = UILabel()
    private let christmas = UILabel()
    private let newYear = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
        brand.text = "AniPad"
        brand.font = UIFontMetrics(forTextStyle: .subheadline)
            .scaledFont(for: .systemFont(ofSize: 15, weight: .semibold), maximumPointSize: 18)
        brand.textColor = Christmas.gold
        let firstLine = "С Рождеством"
        let secondLine = "и Новым годом!"
        christmas.text = firstLine
        newYear.text = secondLine
        for label in [christmas, newYear] {
            label.font = UIFontMetrics(forTextStyle: .title2)
                .scaledFont(for: .systemFont(ofSize: 23, weight: .bold), maximumPointSize: 25)
            label.textColor = .white
            label.adjustsFontSizeToFitWidth = true
        }
        for label in [brand, christmas, newYear] {
            label.adjustsFontForContentSizeCategory = true
            addSubview(label)
        }
        isAccessibilityElement = true
        accessibilityLabel = "AniPad. \(firstLine) \(secondLine)"
        accessibilityTraits = .header
    }
    required init?(coder: NSCoder) { fatalError() }

    private var card: CGRect {
        bounds.inset(by: UIEdgeInsets(top: 14, left: layoutMargins.left, bottom: 0, right: layoutMargins.right))
    }
    private var wide: Bool { card.width >= 360 }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = max(0, card.width - (wide ? 170 : 106))
        let x = card.minX + 20
        brand.frame = CGRect(x: x, y: card.midY - 41, width: width, height: 22)
        christmas.frame = CGRect(x: x, y: card.midY - 19, width: width, height: 31)
        newYear.frame = CGRect(x: x, y: card.midY + 10, width: width, height: 31)
    }

    override func draw(_ rect: CGRect) {
        UIBezierPath(roundedRect: card, cornerRadius: 16).addClip()
        Christmas.pine.setFill()
        UIRectFill(card)
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.translateBy(x: card.maxX - (wide ? 82 : 42), y: card.maxY)
        let mint = UIColor(red: 0.49, green: 0.84, blue: 0.70, alpha: 1)
        func tree(_ x: CGFloat, _ scale: CGFloat, _ color: UIColor) {
            let path = UIBezierPath()
            path.move(to: CGPoint(x: x, y: -76 * scale))
            for (dx, dy): (CGFloat, CGFloat) in [(19,-47),(10,-47),(26,-25),(15,-25),(34,0),
                                                 (-34,0),(-15,-25),(-26,-25),(-10,-47),(-19,-47)] {
                path.addLine(to: CGPoint(x: x + dx * scale, y: dy * scale))
            }
            color.setFill()
            path.fill()
        }
        if wide {
            tree(-46, 0.61, mint.withAlphaComponent(0.35))
            tree(50, 0.78, mint.withAlphaComponent(0.5))
        }
        tree(0, 1, mint)
        UIImage(systemName: "star.fill")?.withTintColor(Christmas.gold, renderingMode: .alwaysOriginal)
            .draw(in: CGRect(x: -9, y: -91, width: 18, height: 18))
        for (x, y): (CGFloat, CGFloat) in [(-6,-52),(8,-37),(-12,-29),(17,-12),(-5,-10)] {
            (x < 0 ? UIColor.systemRed : Christmas.gold).setFill()
            UIBezierPath(ovalIn: CGRect(x: x - 3, y: y - 3, width: 6, height: 6)).fill()
        }
        UIColor.white.withAlphaComponent(0.75).setFill()
        for (x, y): (CGFloat, CGFloat) in [(-60,-68),(-39,-85),(-30,-57),(25,-71),(54,-88),(68,-55)] {
            if wide || abs(x) <= 30 {
                UIBezierPath(ovalIn: CGRect(x: x, y: y, width: 3, height: 3)).fill()
            }
        }
    }
}
