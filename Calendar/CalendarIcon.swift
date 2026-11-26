import SwiftUI

enum IconName: String {
    case calendarDays = "CalendarDays"
    case check = "Check"
    case chevronDown = "ChevronDown"
    case chevronLeft = "ChevronLeft"
    case chevronRight = "ChevronRight"
    case logOut = "LogOut"
    case mail = "Mail"
    case plus = "Plus"
    case square = "Square"
    case userRound = "UserRound"
}

private struct IconCatalog: Decodable {
    struct Layer: Decodable {
        let paths: [[[CGFloat]]]
        let frames: [[CGFloat]]
    }

    let frameRate: Double
    let icons: [String: [Layer]]

    static let shared: Self = {
        guard let url = Bundle.main.url(forResource: "calendar-icons", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(Self.self, from: data) else {
            preconditionFailure("Invalid bundled AnimateIcons data")
        }
        return catalog
    }()
}

private struct IconStart: EnvironmentKey {
    static let defaultValue: Date? = nil
}

private extension EnvironmentValues {
    var iconStart: Date? {
        get { self[IconStart.self] }
        set { self[IconStart.self] = newValue }
    }
}

struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Trigger(label: configuration.label, pressed: configuration.isPressed)
    }

    private struct Trigger: View {
        let label: ButtonStyleConfiguration.Label
        let pressed: Bool
        @Environment(\.isFocused) private var focused
        @State private var start: Date?

        var body: some View {
            label
                .environment(\.iconStart, start)
                .onHover { start = $0 ? .now : nil }
                .onChange(of: focused) { _, active in start = active ? .now : nil }
                .onChange(of: pressed) { _, active in
                    if active { start = .now }
                }
        }
    }
}

struct CalendarControlFocus: ViewModifier {
    @Environment(\.isFocused) private var focused
    var radius: CGFloat = 5

    func body(content: Content) -> some View {
        content.overlay {
            if focused {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(controlFocus, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
    }
}

struct CalendarActionLabel: View {
    let title: LocalizedStringKey
    var minHeight: CGFloat = 32

    var body: some View {
        Text(title)
            .font(.custom("Mulish", size: 13, relativeTo: .body).weight(.semibold))
            .foregroundStyle(muted)
            .padding(.horizontal, 12)
            .frame(minHeight: minHeight)
            .contentShape(Rectangle())
            .modifier(CalendarControlFocus(radius: 6))
    }
}

struct CalendarIcon: View {
    let name: IconName
    let size: CGFloat
    @Environment(\.iconStart) private var buttonStart
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoverStart: Date?
    @State private var playing = false

    init(_ name: IconName, size: CGFloat) {
        self.name = name
        self.size = size
    }

    var body: some View {
        let catalog = IconCatalog.shared
        let layers = catalog.icons[name.rawValue] ?? []
        let start = reduceMotion || layers.allSatisfy(\.frames.isEmpty) ? nil : buttonStart ?? hoverStart
        TimelineView(.animation(paused: !playing || start == nil)) { timeline in
            let frame = start.map { max(0, Int(timeline.date.timeIntervalSince($0) * catalog.frameRate)) } ?? 0
            Canvas { context, _ in
                for layer in layers {
                    var drawing = context
                    drawing.scaleBy(x: size / 24, y: size / 24)
                    if !layer.frames.isEmpty {
                        let m = layer.frames[min(frame, layer.frames.count - 1)]
                        drawing.concatenate(CGAffineTransform(a: m[0], b: m[1], c: m[2], d: m[3], tx: m[4], ty: m[5]))
                    }
                    for commands in layer.paths {
                        let path = Path { path in
                            for command in commands {
                                switch command.count {
                                case 0: path.closeSubpath()
                                case 3:
                                    let point = CGPoint(x: command[0], y: command[1])
                                    if command[2] == 0 { path.move(to: point) } else { path.addLine(to: point) }
                                case 6:
                                    path.addCurve(to: CGPoint(x: command[4], y: command[5]),
                                                  control1: CGPoint(x: command[0], y: command[1]),
                                                  control2: CGPoint(x: command[2], y: command[3]))
                                default: break
                                }
                            }
                        }
                        drawing.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    }
                }
            }
        }
        .task(id: start) {
            playing = start != nil
            if start != nil {
                let duration = Double(layers.map(\.frames.count).max() ?? 0) / catalog.frameRate
                do { try await Task.sleep(for: .seconds(duration)) } catch { return }
                playing = false
            }
        }
        .onHover { hoverStart = $0 ? .now : nil }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
