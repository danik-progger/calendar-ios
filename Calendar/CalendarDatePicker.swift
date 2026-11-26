import SwiftUI

struct CalendarDatePicker: View {
    let anchor: Anchor<CGRect>
    let selectedDate: Date
    let visibleHeight: CGFloat
    let dismiss: () -> Void
    let choose: (Date) -> Void
    @State private var month: Date
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 29

    init(
        anchor: Anchor<CGRect>, selectedDate: Date, visibleHeight: CGFloat = .infinity,
        dismiss: @escaping () -> Void, choose: @escaping (Date) -> Void
    ) {
        self.anchor = anchor
        self.selectedDate = selectedDate
        self.visibleHeight = visibleHeight
        self.dismiss = dismiss
        self.choose = choose
        _month = State(initialValue: gregorian.dateInterval(of: .month, for: selectedDate)?.start ?? selectedDate)
    }

    var body: some View {
        let headerHeight = max(26, rowHeight - 3)
        CalendarDropdown(anchor: anchor, size: CGSize(width: 252, height: headerHeight + 7 * rowHeight + 36),
                         visibleHeight: visibleHeight, dismiss: dismiss) {
            ScrollView { monthGrid(headerHeight: headerHeight) }
                .scrollBounceBehavior(.basedOnSize)
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
        }
    }

    private func monthGrid(headerHeight: CGFloat) -> some View {
        let first = monthGridStart(month)
        return VStack(spacing: 4) {
            HStack {
                Text(dateLabel(month, "MMMM yyyy")).fontWeight(.semibold).lineLimit(1)
                Spacer()
                HStack(spacing: 2) {
                    monthButton(.chevronLeft, label: "Previous month", step: -1)
                    monthButton(.chevronRight, label: "Next month", step: 1)
                }
            }.frame(height: headerHeight).padding(.horizontal, 2).foregroundStyle(textStrong)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
                ForEach(0..<7) { index in
                    Text(["M", "T", "W", "T", "F", "S", "S"][index])
                        .foregroundStyle(placeholderColor).frame(height: rowHeight).accessibilityHidden(true)
                }
                ForEach(0..<42) { index in
                    let day = addingDays(index, to: first)
                    let selected = day == selectedDate
                    Button { choose(day) } label: {
                        let color = gregorian.isDate(day, equalTo: month, toGranularity: .month)
                            ? textSecondary : outsideMonthColor
                        MonthDayLabel(day: dateLabel(day, "d"), selected: selected, color: color, height: rowHeight)
                    }.accessibilityLabel(dateLabel(day, "EEEE, MMMM d, yyyy"))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }.buttonStyle(.plain).font(.custom("Mulish", size: 12)).padding(10)
    }

    private func monthButton(_ icon: IconName, label: String, step: Int) -> some View {
        Button { month = gregorian.date(byAdding: .month, value: step, to: month) ?? month } label: {
            CalendarIcon(icon, size: 17).frame(width: 26, height: 26).contentShape(Rectangle())
        }.buttonStyle(IconButtonStyle()).accessibilityLabel(label)
    }
}
