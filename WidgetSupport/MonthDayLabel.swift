import SwiftUI

struct MonthDayLabel: View {
    let day: String
    let selected: Bool
    let color: Color
    let height: CGFloat

    var body: some View {
        Text(day)
            .fontWeight(selected ? .semibold : .regular)
            .frame(maxWidth: .infinity, minHeight: height)
            .foregroundStyle(selected ? surfaceColor : color)
            .background(selected ? textStrong : Color.clear, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
    }
}
