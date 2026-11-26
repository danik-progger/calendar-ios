import SwiftUI

struct CalendarDropdown<Content: View>: View {
    let anchor: Anchor<CGRect>
    let size: CGSize
    var visibleHeight: CGFloat = .infinity
    var passthrough: [Anchor<CGRect>] = []
    let dismiss: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { geometry in
            let trigger = geometry[anchor]
            let width = min(size.width, max(0, geometry.size.width - 16))
            let below = min(geometry.size.height, visibleHeight) - trigger.maxY - 13
            let above = trigger.minY - 13
            let opensBelow = below >= size.height || below >= above
            let height = min(size.height, max(0, opensBelow ? below : above))
            let dismissArea = Path { path in
                path.addRect(CGRect(origin: .zero, size: geometry.size))
                for anchor in passthrough { path.addRect(geometry[anchor]) }
            }

            clearColor.contentShape(dismissArea, eoFill: true)
                .onTapGesture(perform: dismiss)
                .accessibilityHidden(true)
            content()
                .frame(width: width, height: height)
                .background {
                    RoundedRectangle(cornerRadius: 8).fill(surfaceColor)
                        .shadow(color: eventShadowColor, radius: 12, y: 8)
                }
                .accessibilityAction(.escape, dismiss)
                .offset(
                    x: max(8, min(trigger.minX, geometry.size.width - width - 8)),
                    y: opensBelow ? trigger.maxY + 5 : trigger.minY - height - 5
                )
        }
    }
}
