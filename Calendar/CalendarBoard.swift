import SwiftUI

struct CalendarBoard: View {
    let events: [CalendarEvent]
    let days: [Date]
    let current: Date
    let open: (CalendarEvent) -> Void
    let create: (Date, Int?) -> Void
    let move: (CalendarEvent) -> Void
    let change: (CalendarEvent) -> Void
    let shift: (Int) -> Void
    @State private var timelineTop: CGFloat = 76
    @State private var drag: DragPreview?
    @State private var suppressOpen = false
    @GestureState private var tracking = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var eventMotion
    private let rail: CGFloat = 52
    private let dayHeader: CGFloat = 42

    private struct DragPreview {
        let original: CalendarEvent
        var event: CalendarEvent?
    }

    private struct TimedCard: Identifiable {
        let event: CalendarEvent
        let x: CGFloat
        let width: CGFloat
        var id: String { event.id }
    }

    private struct SlotButtonStyle: PrimitiveButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .onTapGesture { configuration.trigger() }
                .accessibilityAction { configuration.trigger() }
        }
    }

    var body: some View {
        GeometryReader { size in
            let width = max((size.size.width - rail) / CGFloat(days.count), 150)
            let allDay = max(34, CGFloat(days.map { date in events.filter { $0.date == date && $0.allDay }.count }.max() ?? 0) * 26 + 5)
            let stickyHeight = dayHeader + allDay
            let hour = max(1, (size.size.height - stickyHeight) / 8)
            let contentWidth = rail + width * CGFloat(days.count)
            let board = VStack(spacing: 0) {
                headings(width: width)
                allDayRow(width: width, height: allDay, hour: hour, stickyHeight: stickyHeight, viewportHeight: size.size.height)
                ScrollViewReader { proxy in
                    ScrollView {
                        timeline(width: width, hour: hour, stickyHeight: stickyHeight, viewportHeight: size.size.height)
                    }
                    .onAppear { proxy.scrollTo(9, anchor: .top) }
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 24, coordinateSpace: .named("board"))
                            .onEnded {
                                guard drag == nil, days.count == 1,
                                      abs($0.translation.width) > abs($0.translation.height) * 1.5,
                                      abs($0.translation.width) > 65 else { return }
                                shift($0.translation.width < 0 ? 1 : -1)
                            }
                    )
                }
            }.frame(width: contentWidth)
                .coordinateSpace(name: "board")
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: events)
            Group {
                if contentWidth - size.size.width > 0.5 {
                    ScrollView(.horizontal) { board }
                } else {
                    board
                }
            }
            .onChange(of: tracking) { _, value in
                if !value {
                    Task { @MainActor in
                        await Task.yield()
                        if !tracking {
                            drag = nil
                            suppressOpen = false
                        }
                    }
                }
            }
        }
    }

    private func headings(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            if let day = days.first(where: { gregorian.isDate($0, inSameDayAs: current) }) ?? days.first {
                Button { create(day, 9 * 60) } label: {
                    CalendarIcon(.plus, size: 14)
                        .foregroundStyle(muted)
                        .frame(width: rail, height: dayHeader)
                        .contentShape(Rectangle())
                        .modifier(CalendarControlFocus())
                }
                .focusEffectDisabled()
                .buttonStyle(IconButtonStyle())
                .accessibilityLabel("Add event")
            }
            ForEach(days, id: \.self) { day in
                let today = gregorian.isDate(day, inSameDayAs: current)
                HStack(spacing: 8) {
                    Text(dateLabel(day, "EEE")).font(.custom("Mulish", size: 11)).foregroundStyle(textSecondary)
                    Text(dateLabel(day, "d")).font(.custom("Mulish", size: 12).weight(.medium))
                        .foregroundStyle(today ? accent : textStrong)
                }
                .frame(width: width)
                .accessibilityLabel(dateLabel(day, "EEEE, MMMM d"))
                .accessibilityAddTraits(.isHeader)
            }
        }.frame(height: dayHeader)
        .overlay(alignment: .bottom) { line.frame(height: 1) }
    }

    private func allDayRow(width: CGFloat, height: CGFloat, hour: CGFloat, stickyHeight: CGFloat, viewportHeight: CGFloat) -> some View {
        HStack(spacing: 0) {
            clearColor.frame(width: rail)
            ForEach(days, id: \.self) { date in
                ZStack(alignment: .topLeading) {
                    Button { create(date, nil) } label: {
                        clearColor.frame(width: width, height: height).contentShape(Rectangle())
                    }
                        .accessibilityLabel("Add all-day event on \(dateLabel(date, "MMMM d"))")
                }.frame(width: width, height: height)
                .overlay(alignment: .trailing) { line.frame(width: 1) }
            }
        }.frame(height: height).buttonStyle(.plain).background(hoverColor)
        .overlay(alignment: .bottom) { line.frame(height: 1) }
        .overlay(alignment: .topLeading) {
            let cards = events.filter { $0.allDay && days.contains($0.date) }
            ZStack(alignment: .topLeading) {
                ForEach(cards) { event in
                    if let index = days.firstIndex(of: event.date) {
                        let row = cards.prefix(while: { $0.id != event.id }).filter { $0.date == event.date }.count
                        card(event, width: width - 4, hour: hour, stickyHeight: stickyHeight,
                             viewportHeight: viewportHeight, column: width)
                            .offset(x: rail + CGFloat(index) * width, y: 3 + 26 * CGFloat(row))
                            .matchedGeometryEffect(id: event.id, in: eventMotion)
                            .transition(.opacity)
                    }
                }
                if let preview = drag?.event, preview.allDay, let index = days.firstIndex(of: preview.date) {
                    eventLabel(preview, width: width - 4).frame(width: width - 4, height: 24, alignment: .topLeading)
                        .background(eventBackground(preview), in: RoundedRectangle(cornerRadius: 8))
                        .offset(x: rail + CGFloat(index) * width, y: 3)
                        .opacity(0.85).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
        }
    }

    private func timeline(width: CGFloat, hour: CGFloat, stickyHeight: CGFloat, viewportHeight: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                ForEach(0..<24) { index in
                    Text(index == 0 ? "" : String(index))
                        .font(.custom("Mulish", size: 10)).foregroundStyle(hourLabelColor)
                        .offset(y: -6).frame(width: rail, height: hour, alignment: .top).id(index)
                }
            }.accessibilityHidden(true)
            ForEach(days, id: \.self) { date in
                ZStack(alignment: .topLeading) {
                    VStack(spacing: 0) {
                        ForEach(0..<24) { index in
                            Button { create(date, index * 60) } label: {
                                clearColor.contentShape(Rectangle())
                                    .overlay(alignment: .bottom) { line.frame(height: 1) }
                            }
                            .frame(height: hour)
                            .accessibilityLabel("Add event on \(dateLabel(date, "MMMM d")) at \(clockLabel(index * 60))")
                        }
                    }
                    .buttonStyle(SlotButtonStyle())
                }.frame(width: width, height: hour * 24)
                .overlay(alignment: .trailing) { line.frame(width: 1).allowsHitTesting(false) }
            }
        }
        .overlay(alignment: .topLeading) {
            let cards = days.enumerated().flatMap { index, date in
                timedCards(events.filter { !$0.allDay && $0.date == date },
                           x: rail + CGFloat(index) * width, width: width, hour: hour)
            }
            ZStack(alignment: .topLeading) {
                ForEach(cards) { placed in
                    card(placed.event, width: placed.width, hour: hour, stickyHeight: stickyHeight,
                         viewportHeight: viewportHeight, column: width)
                        .offset(x: placed.x, y: CGFloat(placed.event.start) / 60 * hour)
                        .matchedGeometryEffect(id: placed.id, in: eventMotion)
                        .transition(.opacity)
                }
                if let preview = drag?.event, !preview.allDay, let index = days.firstIndex(of: preview.date),
                   let placed = timedCards(events.filter { !$0.allDay && $0.date == preview.date && $0.id != preview.id } + [preview],
                                           x: rail + CGFloat(index) * width, width: width, hour: hour).first(where: { $0.id == preview.id }) {
                    eventLabel(preview, width: placed.width)
                        .frame(width: placed.width, height: cardHeight(preview, hour: hour), alignment: .topLeading)
                        .background(eventBackground(preview), in: RoundedRectangle(cornerRadius: 8))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .shadow(color: eventShadowColor, radius: 8, y: 4)
                        .opacity(0.88)
                        .offset(x: placed.x, y: CGFloat(preview.start) / 60 * hour)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                if let index = days.firstIndex(where: { gregorian.isDate($0, inSameDayAs: current) }) {
                    let time = gregorian.dateComponents([.hour, .minute], from: current)
                    let minute = (time.hour ?? 0) * 60 + (time.minute ?? 0)
                    Rectangle().fill(accent).frame(width: width, height: 2)
                        .overlay(alignment: .leading) { Circle().fill(accent).frame(width: 7, height: 7).offset(x: -4) }
                        .offset(x: rail + CGFloat(index) * width, y: CGFloat(minute) / 60 * hour)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
        }
        .background {
            GeometryReader { geometry in
                let top = geometry.frame(in: .named("board")).minY
                clearColor.onChange(of: top, initial: true) { _, value in timelineTop = value }
            }
        }
    }

    private func card(_ event: CalendarEvent, width: CGFloat, hour: CGFloat, stickyHeight: CGFloat, viewportHeight: CGFloat, column: CGFloat) -> some View {
        Button(action: {
            if !suppressOpen { open(event) }
        }) {
            eventLabel(event, width: width).frame(width: width, height: cardHeight(event, hour: hour), alignment: .topLeading)
                .background(eventBackground(event), in: RoundedRectangle(cornerRadius: 8))
                .clipShape(RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
                .modifier(CalendarControlFocus(radius: 8))
        }
        .accessibilityLabel(event.title + (event.allDay ? ", all day" : ", \(clockLabel(event.start)) to \(clockLabel(event.end))"))
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .simultaneousGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("board"))
                .updating($tracking) { _, state, _ in state = true }
                .onChanged { point in
                    guard suppressOpen else { return }
                    let x = point.location.x
                    let y = point.location.y
                    let index = Int(floor((x - rail) / column))
                    var target: CalendarEvent?
                    if days.indices.contains(index), (dayHeader...max(dayHeader, viewportHeight)).contains(y) {
                        let originalTop = event.allDay ? point.startLocation.y : timelineTop + CGFloat(event.start) / 60 * hour
                        let grab = max(0, point.startLocation.y - originalTop)
                        let minute = max(0, min(1440, snapped(Double((y - timelineTop - grab) / hour * 60))))
                        target = event.moved(to: days[index], minute: y < stickyHeight ? nil : minute)
                    }
                    drag = DragPreview(original: event, event: target)
                }
                .onEnded { _ in
                    if let next = drag?.event, let original = drag?.original, next != original { move(next) }
                    drag = nil
                }
        )
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.23, maximumDistance: 12)
            .onEnded { _ in suppressOpen = true })
        .opacity(drag?.original.id == event.id ? 0.24 : 1)
        .accessibilityAction(named: "Extend by five minutes") {
            guard !event.allDay, event.end < 1440 else { return }
            var event = event
            event.end = min(1440, event.end + 5)
            change(event)
        }
        .accessibilityAction(named: "Shorten by five minutes") {
            guard !event.allDay, event.end - event.start > 5 else { return }
            var event = event
            event.end = max(event.start + 5, event.end - 5)
            change(event)
        }
    }

    private func timedCards(_ events: [CalendarEvent], x: CGFloat, width: CGFloat, hour: CGFloat) -> [TimedCard] {
        let sorted = events.sorted { ($0.start, -$0.end, $0.id) < ($1.start, -$1.end, $1.id) }
        var cards: [TimedCard] = []
        var group: [(event: CalendarEvent, column: Int)] = []
        var columnEnds: [CGFloat] = []
        var groupEnd: CGFloat = 0

        func finishGroup() {
            guard !group.isEmpty else { return }
            let step = width / CGFloat(columnEnds.count)
            cards += group.map { TimedCard(event: $0.event, x: x + CGFloat($0.column) * step, width: step - min(4, step / 2)) }
            group.removeAll()
            columnEnds.removeAll()
        }

        for event in sorted {
            let top = CGFloat(event.start) / 60 * hour
            if top >= groupEnd { finishGroup() }
            let bottom = max(CGFloat(event.end) / 60 * hour, top + cardHeight(event, hour: hour))
            let column = columnEnds.firstIndex { $0 <= top } ?? columnEnds.count
            if column == columnEnds.count { columnEnds.append(bottom) } else { columnEnds[column] = bottom }
            groupEnd = max(groupEnd, bottom)
            group.append((event, column))
        }
        finishGroup()
        return cards
    }

    private func cardHeight(_ event: CalendarEvent, hour: CGFloat) -> CGFloat {
        if event.allDay { return 24 }
        return max(CGFloat(event.end - event.start) / 60 * hour, event.end - event.start < 30 ? 24 : 38) - 3
    }

    private func eventLabel(_ event: CalendarEvent, width: CGFloat) -> some View {
        let timed = !event.allDay && event.end - event.start >= 30
        return VStack(alignment: .leading, spacing: 2) {
            Text(event.title).font(.custom("Mulish", size: 13, relativeTo: .body).weight(.semibold))
                .foregroundStyle(mixed(event.calendar.rgb, textStrongRGB, weight: 0.82)).lineLimit(3)
                .contentTransition(.opacity)
            if timed {
                Text("\(eventTime(event.start)) – \(eventTime(event.end))")
                    .font(.custom("Mulish", size: 10).weight(.medium)).foregroundStyle(Color(rgb: event.calendar.rgb))
                    .lineLimit(1)
                    .contentTransition(.opacity)
                    .transition(.opacity)
            }
        }.padding(.horizontal, min(event.allDay ? 10 : 8, width / 4)).padding(.vertical, timed ? 4 : 2)
    }

    private func eventBackground(_ event: CalendarEvent) -> Color {
        mixed(event.calendar.rgb, surfaceRGB, weight: event.allDay ? 0.28 : 0.24)
    }

}
