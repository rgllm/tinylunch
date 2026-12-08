import SwiftUI
import UIKit
import CoreText

/// Shared colors follow appearance; the interface still uses native navigation and controls.

enum VoiceOverAnnouncement {
    /// Status that is easy to miss when the control VoiceOver was on disappears.
    @MainActor static func post(_ message: String) {
        UIAccessibility.post(notification: .announcement, argument: message)
    }
}
enum TinyLunchStyle {
    static let paper = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.08, green: 0.085, blue: 0.075, alpha: 1)
        : UIColor(red: 0.975, green: 0.961, blue: 0.935, alpha: 1) })
    static let card = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.13, green: 0.14, blue: 0.12, alpha: 1) : .white })
    /// Body and caption copy. Dark enough for small text on paper, cards, and the soft fill.
    static let ink = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.93, green: 0.90, blue: 0.85, alpha: 1)
        : UIColor(red: 0.24, green: 0.16, blue: 0.11, alpha: 1) })
    /// The app icon's rust, lighter in dark mode. The app tint, primary buttons, the plate, and display type.
    static let brand = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 1, green: 0.68, blue: 0.48, alpha: 1)
        : UIColor(red: 0.65, green: 0.24, blue: 0.11, alpha: 1) })
    /// Text and icons on `brand`.
    static let onBrand = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.08, green: 0.085, blue: 0.075, alpha: 1)
        : UIColor(red: 1, green: 0.992, blue: 0.973, alpha: 1) })
    static let soft = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.21, green: 0.17, blue: 0.12, alpha: 1)
        : UIColor(red: 0.95, green: 0.90, blue: 0.82, alpha: 1) })
}

struct TinyLunchCard: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(TinyLunchStyle.card, in: RoundedRectangle(cornerRadius: 28))
    }
}

extension View {
    func tinyLunchCard() -> some View { modifier(TinyLunchCard()) }

    /// Bricolage display type for screen titles (brand) and section titles (ink).
    func display(_ size: CGFloat = 34, relativeTo style: Font.TextStyle = .largeTitle, color: Color = TinyLunchStyle.brand) -> some View {
        font(TinyLunchFont.display(size, relativeTo: style)).foregroundStyle(color)
    }

    /// Paper that runs under the floating tab bar. The closure form keeps the
    /// layout in the safe area; a ShapeStyle background would not.
    func tinylunchPaper() -> some View {
        background { TinyLunchStyle.paper.ignoresSafeArea() }
    }

    /// Extra room so the last line of a tab-root scroller can rest above the floating tab bar.
    func clearsFloatingTabBar() -> some View {
        contentMargins(.bottom, 32, for: .scrollContent)
            .scrollBounceBehavior(.basedOnSize)
    }
}

struct PrimaryAction: ButtonStyle {
    var prominent = true
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 26).padding(.vertical, 16).padding(.horizontal, 20)
            .foregroundStyle(enabled && prominent ? TinyLunchStyle.onBrand : configuration.role == .destructive ? Color.red : TinyLunchStyle.ink)
            .background(enabled && prominent ? TinyLunchStyle.brand : TinyLunchStyle.card, in: RoundedRectangle(cornerRadius: 29))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct PresentationIssueCard: View {
    let issue: PresentationIssue
    var recover: (() -> Void)? = nil
    var dismiss: () -> Void
    @AccessibilityFocusState private var issueFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(issue.cause.title).font(.headline).accessibilityAddTraits(.isHeader)
                .accessibilityFocused($issueFocused)
            Text(issue.message).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            if let recovery = issue.recovery, let recover {
                Button(recovery.title, action: recover)
                    .buttonStyle(ScaledTextButton())
                    .accessibilityIdentifier("recoverIssue")
            }
            Button(issue.cause.dismissal, action: dismiss)
                .buttonStyle(ScaledTextButton())
                .accessibilityIdentifier("dismissIssue")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TinyLunchStyle.soft.opacity(0.3), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("presentationIssue")
        .onAppear { Task { @MainActor in issueFocused = true } }
    }
}

/// Icon and title that stack at accessibility sizes so the title wraps instead of truncating.
struct AccessibleActionLabel: View {
    let title: LocalizedStringKey
    let systemImage: String
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 6) {
                Image(systemName: systemImage).accessibilityHidden(true)
                Text(title)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
            }
        } else {
            HStack(spacing: 8) {
                Image(systemName: systemImage).accessibilityHidden(true)
                Text(title).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct MedicalDisclaimer: View {
    var prominent = true
    @Environment(\.dynamicTypeSize) private var typeSize
    private var message: some View {
        let icon = Image(systemName: "cross.case")
            .font(prominent ? .subheadline : .caption)
            .foregroundStyle(TinyLunchStyle.brand)
            .accessibilityHidden(true)
        let copy = Text("TinyLunch is not a medical device. These are estimates only, not medical or dietary advice. Consult a qualified professional for guidance about your health.")
            .font(prominent ? .headline : .footnote)
            .foregroundStyle(prominent ? Color.primary : TinyLunchStyle.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        return Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) { icon; copy }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 10) { icon; copy }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("medicalDisclaimer")
    }
    var body: some View {
        if prominent {
            message
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(TinyLunchStyle.card, in: RoundedRectangle(cornerRadius: 20))
        } else {
            message.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct ScaledTextButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
    }
}

/// Icon and wrapping title. Stacks at accessibility sizes so the title is not clipped beside the symbol.
struct IconLabel: View {
    let title: LocalizedStringKey
    let systemImage: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) { icon; titleText }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) { icon; titleText }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var icon: some View {
        Image(systemName: systemImage).accessibilityHidden(true)
    }

    private var titleText: some View {
        Text(title)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FoodBadge: View {
    let name: String
    var size: CGFloat = 46
    private var emoji: String {
        let lower = name.lowercased()
        // Decoration only; this mapping never establishes a food identity or calorie value.
        let symbols: [(String, String)] = [("rice", "🍚"), ("avocado", "🥑"), ("salad", "🥗"),
            ("egg", "🥚"), ("pizza", "🍕"), ("pasta", "🍝"), ("bread", "🍞"),
            ("chicken", "🍗"), ("apple", "🍎"), ("banana", "🍌"), ("coffee", "☕️"),
            ("salmon", "🐟"), ("fish", "🐟"), ("broccoli", "🥦"), ("oat", "🥣")]
        return symbols.first { lower.contains($0.0) }?.1 ?? "🍽️"
    }
    var body: some View {
        Text(emoji)
            .font(.title2)
            .frame(minWidth: size, minHeight: size)
            .background(TinyLunchStyle.soft, in: Circle())
            .accessibilityHidden(true)
            .accessibilityIdentifier("decorativeGlyph")
    }
}

/// Bricolage Grotesque ExtraBold, bundled under Resources/Fonts (SIL Open Font License) and registered at launch.
enum TinyLunchFont {
    static func register() {
        guard let url = Bundle.main.url(forResource: "BricolageGrotesque-ExtraBold", withExtension: "ttf", subdirectory: "Fonts") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }

    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle) -> Font {
        .custom("BricolageGrotesque36pt-ExtraBold", size: size, relativeTo: style)
    }
}

/// The home plate: the app icon's plate with a lunch on it. Labels name the last saved meal's foods.
struct PlateHero: View {
    var meal: Meal?
    @State private var taps = 0
    @State private var chef = false
    @AccessibilityFocusState private var plateFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Label tops in the artwork's 342 by 318 space: beside the rice, the chicken, the dressing, then the avocado.
    private static let slots: [(top: CGFloat, trailing: Bool)] = [(132, true), (196, false), (40, false), (268, true)]

    private var foods: [PlateFood] { PlateFood.foods(in: meal, limit: Self.slots.count) }

    var body: some View {
        let reduceMotion = reduceMotion
        return Button {
            taps += 1
            if taps.isMultiple(of: 5) { chef = true }
        } label: {
            PlateArt()
                .aspectRatio(PlateArt.size.width / PlateArt.size.height, contentMode: .fit)
                .keyframeAnimator(initialValue: Wobble(), trigger: taps) { content, wobble in
                    content
                        .scaleEffect(reduceMotion ? 1 : wobble.scale)
                        .rotationEffect(.degrees(reduceMotion ? 0 : wobble.angle))
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        SpringKeyframe(0.94, duration: 0.12)
                        SpringKeyframe(1, duration: 0.4)
                    }
                    KeyframeTrack(\.angle) {
                        CubicKeyframe(-7, duration: 0.1)
                        CubicKeyframe(5, duration: 0.12)
                        SpringKeyframe(0, duration: 0.35)
                    }
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("The TinyLunch plate")
        .accessibilityIdentifier("plateHero")
        .accessibilityFocused($plateFocused)
        .accessibilityAction(named: "Discover the chef’s table") { chef = true }
        .overlay(alignment: .topLeading) {
            if !foods.isEmpty && !typeSize.isAccessibilitySize {
                GeometryReader { proxy in
                    let scale = proxy.size.width / PlateArt.size.width
                    ForEach(Array(foods.enumerated()), id: \.offset) { index, food in
                        let slot = Self.slots[index]
                        Text(food.label)
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                            .foregroundStyle(TinyLunchStyle.onBrand)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(TinyLunchStyle.brand, in: Capsule())
                            .frame(maxWidth: 190, alignment: slot.trailing ? .trailing : .leading)
                            .frame(width: proxy.size.width, alignment: slot.trailing ? .trailing : .leading)
                            .offset(y: slot.top * scale)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(foods.map(\.spoken).joined(separator: ". "))
                .accessibilityIdentifier("plateFoods")
            }
        }
        .sensoryFeedback(.selection, trigger: taps)
        .sheet(isPresented: $chef, onDismiss: {
            Task { @MainActor in plateFocused = true }
        }) { SurpriseSheet(kind: .chef) }
    }
}

private struct Wobble {
    var scale = 1.0
    var angle = 0.0
}

/// The plate turning slowly while the model works. Holds still with Reduce Motion.
struct SpinningPlate: View {
    var size: CGFloat = 40
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinning = false

    var body: some View {
        PlateArt()
            .frame(width: size, height: size * PlateArt.size.height / PlateArt.size.width)
            .rotationEffect(.degrees(spinning ? 360 : 0))
            .animation(spinning ? .linear(duration: 2.4).repeatForever(autoreverses: false) : nil, value: spinning)
            .onAppear { spinning = !reduceMotion }
            .accessibilityHidden(true)
    }
}

/// Playful lines under the analysis status. Decoration only: they claim no step, progress, or result.
struct KitchenChatter: View {
    private static let lines: [LocalizedStringKey] = [
        "Our tiny chef is taking a look.",
        "Sizing things up.",
        "Staying right here on your iPhone.",
        "Peeking under the garnish.",
        "Good things take a moment.",
    ]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 2.8)) { context in
            let index = Int(context.date.timeIntervalSinceReferenceDate / 2.8) % Self.lines.count
            Text(Self.lines[index])
                .font(.footnote)
                .foregroundStyle(TinyLunchStyle.ink)
                .fixedSize(horizontal: false, vertical: true)
                .id(index)
                .transition(.opacity)
                .animation(.easeInOut(duration: 0.3), value: index)
        }
        .accessibilityHidden(true)
    }
}

/// A one-shot burst of food from the point it is attached to. Nothing with Reduce Motion.
struct FoodBurst: View {
    private static let foods = ["🥑", "🍋", "🥐", "🍓", "🍳", "🥕", "🍅", "🧀"]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var burst = false
    @State private var faded = false

    var body: some View {
        ZStack {
            if !reduceMotion {
                ForEach(Array(Self.foods.enumerated()), id: \.offset) { index, food in
                    let angle = Double(index) / Double(Self.foods.count) * 2 * .pi - .pi / 2
                    let distance: CGFloat = index.isMultiple(of: 2) ? 110 : 80
                    Text(food)
                        .font(.title2)
                        .offset(x: burst ? cos(angle) * distance : 0, y: burst ? sin(angle) * distance : 0)
                        .scaleEffect(burst ? 1 : 0.3)
                        .rotationEffect(.degrees(burst ? Double(index * 40 - 140) : 0))
                        .opacity(faded ? 0 : 1)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.spring(duration: 0.9, bounce: 0.25)) { burst = true }
            withAnimation(.easeIn(duration: 0.5).delay(0.8)) { faded = true }
        }
    }
}

/// Slides a view up into place after a short delay. Appears at once with Reduce Motion.
struct PopIn: ViewModifier {
    var delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 14)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.spring(duration: 0.45, bounce: 0.3).delay(delay)) { shown = true }
            }
    }
}

extension View {
    func popIn(delay: Double = 0) -> some View { modifier(PopIn(delay: delay)) }
}

/// The plate illustration, drawn in a 342 by 318 space and scaled to fit.
private struct PlateArt: View {
    static let size = CGSize(width: 342, height: 318)
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, canvas in
            let dark = scheme == .dark
            let deep = Color(red: 0.77, green: 0.34, blue: 0.18)
            let center = CGPoint(x: 171, y: 162)
            func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
            func turned(_ path: Path, _ degrees: Double, around x: CGFloat, _ y: CGFloat) -> Path {
                path.applying(CGAffineTransform(translationX: -x, y: -y)
                    .concatenating(CGAffineTransform(rotationAngle: degrees * .pi / 180))
                    .concatenating(CGAffineTransform(translationX: x, y: y)))
            }
            context.scaleBy(x: canvas.width / Self.size.width, y: canvas.height / Self.size.height)

            // Rim, with the icon's bite and crumbs.
            context.fill(circle(171, 162, 146), with: .color(TinyLunchStyle.brand))
            context.blendMode = .clear
            for (x, y, r) in [(266.0, 44.0, 20.0), (286, 62, 18), (296, 84, 16)] {
                context.fill(circle(x, y, r), with: .color(.black))
            }
            context.blendMode = .normal
            var crumbs = Path()
            for (from, to) in [((310.0, 10.0), (303.0, 30.0)), ((332, 34), (316, 49)), ((338, 68), (318, 70))] {
                crumbs.move(to: CGPoint(x: from.0, y: from.1))
                crumbs.addLine(to: CGPoint(x: to.0, y: to.1))
            }
            context.stroke(crumbs, with: .color(TinyLunchStyle.brand), style: StrokeStyle(lineWidth: 7, lineCap: .round))
            context.fill(circle(171, 162, 124), with: .color(TinyLunchStyle.card))
            context.stroke(circle(171, 162, 113), with: .color(TinyLunchStyle.brand), lineWidth: 3)

            // Rice.
            var rice = Path()
            rice.move(to: center)
            rice.addLine(to: CGPoint(x: 171, y: 58))
            rice.addArc(center: center, radius: 104, startAngle: .degrees(-90), endAngle: .degrees(27.55), clockwise: false)
            rice.closeSubpath()
            context.fill(rice, with: .color(TinyLunchStyle.soft))
            let grain = Path(ellipseIn: CGRect(x: -6, y: -3, width: 12, height: 6))
            for (x, y, degrees) in [(200.0, 96.0, 0.0), (228, 128, 30), (190, 130, -20), (238, 168, 0), (208, 160, 50), (185, 82, 10)] {
                let placed = turned(grain, degrees, around: 0, 0).applying(CGAffineTransform(translationX: x, y: y))
                context.fill(placed, with: .color(dark ? TinyLunchStyle.ink : TinyLunchStyle.card))
            }

            // Chicken.
            for (x, y, width, cx, cy) in [(80.0, 150.0, 86.0, 123.0, 160.0), (74, 180, 90, 119, 190), (86, 210, 80, 126, 220)] {
                let slice = Path(roundedRect: CGRect(x: x, y: y, width: width, height: 20), cornerRadius: 10)
                context.fill(turned(slice, -24, around: cx, cy), with: .color(dark ? deep : TinyLunchStyle.ink))
            }

            // Avocado.
            for (start, control, end, back) in [((180.0, 224.0), (216.0, 214.0), (238.0, 238.0), (204.0, 256.0)),
                                                 ((168, 244), (204, 238), (222, 266), (186, 278))] {
                var slice = Path()
                slice.move(to: CGPoint(x: start.0, y: start.1))
                slice.addQuadCurve(to: CGPoint(x: end.0, y: end.1), control: CGPoint(x: control.0, y: control.1))
                slice.addQuadCurve(to: CGPoint(x: start.0, y: start.1), control: CGPoint(x: back.0, y: back.1))
                slice.closeSubpath()
                context.fill(slice, with: .color(Color(red: 0.91, green: 0.71, blue: 0.56)))
                context.stroke(slice, with: .color(dark ? TinyLunchStyle.paper : TinyLunchStyle.ink), lineWidth: 2)
            }

            // Dressing.
            context.fill(circle(118, 104, 28), with: .color(TinyLunchStyle.ink))
            context.fill(circle(118, 104, 20), with: .color(dark ? deep : TinyLunchStyle.brand))
        }
        .accessibilityHidden(true)
    }
}

/// Three facts about the last saved meal. A meal with no estimate shows no kcal figure rather than zero.
struct LastPlateStats: View {
    let meal: Meal
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            if let calories = meal.calories {
                stat(calories.formatted(.number.precision(.fractionLength(0))),
                     meal.isIncomplete ? Text("kcal known foods") : Text("kcal last plate"))
            }
            stat(meal.items.count.formatted(), meal.isIncomplete ? Text("foods, incomplete") : Text("foods, estimate"))
            stat(meal.savedAt.formatted(.dateTime.weekday(.abbreviated).day()),
                 Text(meal.savedAt.formatted(.dateTime.month(.wide))))
        }
        .foregroundStyle(TinyLunchStyle.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Last saved meal: \(meal.historyAccessibilityLabel)"))
        .accessibilityIdentifier("lastPlateStats")
    }

    private func stat(_ value: String, _ caption: Text) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(TinyLunchFont.display(24, relativeTo: .title2))
                .monospacedDigit()
            caption
                .font(.footnote.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One labelled food on the plate. Foods without an estimate say so; they never read as zero.
struct PlateFood: Equatable {
    var label: String
    var spoken: String

    /// The highest-energy foods first. Past the limit, the rest share one "+N more" label.
    static func foods(in meal: Meal?, limit: Int) -> [PlateFood] {
        guard let meal, !meal.items.isEmpty else { return [] }
        let items = meal.items.sorted { ($0.calories ?? -1) > ($1.calories ?? -1) }
        let shown = items.count > limit ? Array(items.prefix(limit - 1)) : items
        var foods = shown.map { item -> PlateFood in
            guard let calories = item.calories else {
                return PlateFood(label: "\(item.name) · ?", spoken: String(localized: "\(item.name), not estimated"))
            }
            let kcal = calories.formatted(.number.precision(.fractionLength(0)))
            return PlateFood(label: "\(item.name) · \(kcal)", spoken: String(localized: "\(item.name), \(kcal) kilocalories"))
        }
        let rest = items.count - shown.count
        if rest > 0 {
            foods.append(PlateFood(label: String(localized: "+\(rest) more"), spoken: String(localized: "\(rest) more foods")))
        }
        return foods
    }
}

extension EnvironmentValues {
    /// The selected tab, for the pill tab bar under each tab's root screen.
    @Entry var tabSelection: Binding<Int>? = nil
}

extension View {
    /// Puts the pill tab bar under a tab's root screen. It sits inside the navigation stack so the screen's safe area makes room for it.
    func pillTabBar() -> some View { modifier(PillTabBarInset()) }
}

private struct PillTabBarInset: ViewModifier {
    @Environment(\.tabSelection) private var selection
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if let selection {
                PillTabBar(selection: selection).padding(.horizontal, 24).padding(.bottom, 4)
                    .background(TinyLunchStyle.paper.ignoresSafeArea(edges: .bottom))
            }
        }
    }
}

/// The app's two tabs as one pill: the current tab sits in its own lighter pill.
struct PillTabBar: View {
    @Binding var selection: Int
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        HStack(spacing: 6) {
            item("Snap", systemImage: "camera", value: 0, dark: dark)
            item("History", systemImage: "clock.arrow.circlepath", value: 1, dark: dark)
        }
        .padding(6)
        .background(dark ? TinyLunchStyle.card : TinyLunchStyle.ink, in: Capsule())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func item(_ title: LocalizedStringKey, systemImage: String, value: Int, dark: Bool) -> some View {
        let selected = selection == value
        return Button { selection = value } label: {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(selected ? .bold : .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(selected ? (dark ? TinyLunchStyle.onBrand : TinyLunchStyle.brand) : (dark ? TinyLunchStyle.ink : TinyLunchStyle.paper))
                .frame(maxWidth: .infinity, minHeight: 52)
                .background { if selected { Capsule().fill(dark ? TinyLunchStyle.brand : TinyLunchStyle.paper) } }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SurpriseSheet: View {
    enum Kind { case chef, toast }
    let kind: Kind
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var titleFocused: Bool
    @State private var served = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Text(kind == .chef ? (served ? "🥞" : "🧑‍🍳") : "🍞")
                        .font(.system(size: 86)).padding(.top, 26)
                        .rotationEffect(.degrees(served && !reduceMotion ? -8 : 0))
                        .accessibilityHidden(true)
                    Text(kind == .chef ? (served ? "On the house." : "The chef’s table") : "A little toast.")
                        .display()
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($titleFocused)
                    Text(kind == .chef ? (served ? "One imaginary pancake. No need to log this one." : "You found our tiny kitchen. There’s always a seat for the curious.") : "To good food, good company, and remembering to eat before it gets cold.")
                        .foregroundStyle(TinyLunchStyle.ink).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if kind == .chef {
                        Button(served ? "Compliments to the chef" : "Surprise me") {
                            if served { dismiss() }
                            else { withAnimation(reduceMotion ? nil : .spring(duration: 0.4)) { served = true } }
                        }.buttonStyle(PrimaryAction()).padding(.top, 8)
                    }
                }.padding(28)
            }
            .background(TinyLunchStyle.paper)
        }
        .tint(TinyLunchStyle.brand)
        .safeAreaInset(edge: .bottom) {
            Button("Done") { dismiss() }
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(TinyLunchStyle.paper)
                .accessibilityHint("Closes this screen.")
        }
        .onAppear { Task { @MainActor in titleFocused = true } }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.selection, trigger: served)
    }
}

struct PrivacySheet: View {
    @Bindable var health: HealthSync
    @State private var healthUpdating = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var noticeFocused: Bool
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    privacyHeading
                        .accessibilityFocused($noticeFocused)
                    Text("TinyLunch is built for on-device estimates. Your food photos and meal details aren’t sent to a server.")
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                    sectionHeader("What stays")
                    wrappingLabel("Only meals you choose to save", systemImage: "checkmark.circle")
                    wrappingLabel("Foods, portions, and estimates", systemImage: "list.bullet")
                    wrappingLabel("No saved photos", systemImage: "photo.badge.checkmark")
                    Text("History stays on this iPhone and is excluded from backups. Deleting the app removes it. You can delete individual meals in History.")
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Apple may need to download its model first. Choosing an iCloud photo may also need a connection.")
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                    sectionHeader("Photo analysis")
                    Text("Estimating from a photo uses Apple Intelligence on this iPhone. If that on-device model isn’t available, History stays usable and new estimates wait until it is.")
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Adjust portions and preparation before saving. Unknown foods stay unknown instead of becoming zero.")
                        .font(.body)
                        .foregroundStyle(TinyLunchStyle.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if health.isAvailable { healthSection }
                    Text("Not a medical device")
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    MedicalDisclaimer(prominent: false)
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(TinyLunchStyle.paper)
            .navigationTitle("Made to stay local").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityHint("Closes About privacy.")
                }
            }
        }
        .onAppear { Task { @MainActor in noticeFocused = true } }
        .onChange(of: scenePhase) { _, phase in if phase == .active { health.refreshStatus() } }
        .presentationDragIndicator(.visible)
    }

    private var healthSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Apple Health")
            Toggle(isOn: Binding(get: { health.enabled }, set: { on in
                healthUpdating = true
                Task {
                    await health.setEnabled(on)
                    healthUpdating = false
                }
            })) {
                Text("Save meals to Apple Health")
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .disabled(healthUpdating)
            .tint(TinyLunchStyle.brand)
            .accessibilityIdentifier("healthSyncToggle")
            .accessibilityHint("Writes the estimated energy of each meal you save as Dietary Energy. TinyLunch never reads your Health data.")
            Text("Each saved meal’s estimated energy is written as Dietary Energy, and edits and deletions update it. TinyLunch only writes to Health and never reads it. Incomplete meals are skipped.")
                .font(.subheadline)
                .foregroundStyle(TinyLunchStyle.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let message = health.message {
                Text(message)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("healthSettingMessage")
                if health.status == .denied {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .accessibilityHint("Opens Settings so you can allow TinyLunch to write to Apple Health.")
                }
            }
        }
    }

    private var privacyHeading: some View {
        let icon = Image(systemName: "lock.iphone")
            .font(.title2.weight(.semibold))
            .foregroundStyle(TinyLunchStyle.brand)
            .accessibilityHidden(true)
        let title = Text("Processed on this iPhone")
            .display(28, relativeTo: .title)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        return Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) { icon; title }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 10) { icon; title }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.body.weight(.semibold))
            .foregroundStyle(TinyLunchStyle.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    private func wrappingLabel(_ title: LocalizedStringKey, systemImage: String) -> some View {
        IconLabel(title: title, systemImage: systemImage)
            .font(.body)
            .foregroundStyle(.primary)
    }
}
