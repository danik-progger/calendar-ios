import SwiftUI

struct EditorDraft {
    var event: CalendarEvent
    let existing: Bool
}

struct EventEditor: View {
    @State var draft: EditorDraft
    let compact: Bool
    let topInset: CGFloat?
    let visibleHeight: CGFloat
    let cancel: () -> Void
    let save: (CalendarEvent) async -> Bool
    let delete: () async -> Bool
    let error: () -> String?
    @State private var picker: Field?
    @State private var startText = ""
    @State private var endText = ""
    @State private var message: String?
    @State private var contentHeight: CGFloat?
    @State private var submitting = false
    @ScaledMetric(relativeTo: .body) private var dropdownRowHeight: CGFloat = 30
    @FocusState private var focus: Field?
    private enum Field: Hashable { case title, date, start, end, calendar, notes }

    private struct DropdownAnchors: PreferenceKey {
        static let defaultValue: [Field: Anchor<CGRect>] = [:]

        static func reduce(value: inout [Field: Anchor<CGRect>], nextValue: () -> [Field: Anchor<CGRect>]) {
            value.merge(nextValue(), uniquingKeysWith: { _, next in next })
        }
    }

    var body: some View {
        let heightLimit = topInset.map { max(0, visibleHeight - $0 - 16) } ?? .infinity
        ZStack(alignment: topInset == nil ? .center : .top) {
            modalOverlayColor.ignoresSafeArea().onTapGesture(perform: cancel)
                .accessibilityHidden(true)
            ScrollView {
                editorContent
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        if height > 0 { contentHeight = height }
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxWidth: 420, maxHeight: min(contentHeight ?? .infinity, heightLimit))
            .background(surfaceColor, in: RoundedRectangle(cornerRadius: 8))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .shadow(color: eventShadowColor, radius: 28, y: 12)
            .padding(.horizontal, 16)
            .padding(.top, topInset ?? 16)
            .padding(.bottom, 16)
        }
        .overlayPreferenceValue(DropdownAnchors.self) { anchors in
            if let picker, let anchor = anchors[picker] {
                if picker == .date {
                    CalendarDatePicker(anchor: anchor, selectedDate: draft.event.date, visibleHeight: visibleHeight,
                                       dismiss: { self.picker = nil }) { day in
                        draft.event.date = day
                        self.picker = nil
                    }
                } else {
                    let isCalendar = picker == .calendar
                    let size = isCalendar
                        ? CGSize(width: 156, height: CGFloat(EventCalendar.allCases.count) * dropdownRowHeight + 14)
                        : CGSize(width: 104, height: 180)
                    let passthrough = isCalendar ? [] : [Field.start, .end].compactMap { anchors[$0] }
                    CalendarDropdown(anchor: anchor, size: size, visibleHeight: visibleHeight,
                                     passthrough: passthrough, dismiss: { self.picker = nil }) {
                        dropdown(picker)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Edit event")
        .accessibilityAddTraits(.isModal)
        .disabled(submitting)
        .buttonStyle(.plain).textFieldStyle(.plain).foregroundStyle(muted)
        .font(.custom("Mulish", size: 12, relativeTo: .body).weight(.medium))
        .onAppear {
            syncTimes()
            if !compact { focus = .title }
        }
        .onChange(of: focus) { previous, next in
            if previous == .start || previous == .end { commitTime(previous) }
            if next == .start || next == .end { picker = next }
            else if picker == .start || picker == .end { picker = nil }
        }
    }

    private var editorContent: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                TextField("Event title", text: $draft.event.title)
                    .font(calendarHeadingFont)
                    .foregroundStyle(textStrong)
                    .focused($focus, equals: .title).submitLabel(.done).onSubmit(saveDraft)
                    .padding(.top, 28).padding(.bottom, 16)
                    .padding(.horizontal, compact ? 24 : 28)
                HStack(spacing: compact ? 9 : 10) {
                    Button {
                        focus = nil
                        picker = picker == .date ? nil : .date
                    } label: {
                        HStack(spacing: 12) {
                            CalendarIcon(.calendarDays, size: 16)
                                .foregroundStyle(placeholderColor)
                            Text(dateLabel(draft.event.date, "MM.dd.yyyy")).monospacedDigit()
                        }
                    }.buttonStyle(IconButtonStyle()).accessibilityLabel("Date, \(dateLabel(draft.event.date, "MMMM d, yyyy"))")
                        .frame(idealWidth: 140, alignment: .leading)
                        .frame(maxWidth: 140, alignment: .leading)
                        .lineLimit(1)
                        .anchorPreference(key: DropdownAnchors.self, value: .bounds) { [.date: $0] }
                    if !draft.event.allDay {
                        HStack(spacing: 2) {
                            timeField(.start, text: $startText, label: "Start time")
                            Text("–").foregroundStyle(placeholderColor)
                            timeField(.end, text: $endText, label: "End time")
                        }.fixedSize(horizontal: true, vertical: false)
                    }
                }.frame(minHeight: 32).padding(.horizontal, compact ? 22 : 28)
                Button {
                    draft.event.allDay.toggle()
                    picker = nil
                } label: {
                    HStack(spacing: 14) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(draft.event.allDay ? accent : clearColor)
                            .frame(width: 16, height: 16)
                            .overlay {
                                if draft.event.allDay {
                                    CalendarIcon(.check, size: 12)
                                        .foregroundStyle(textOnSolid)
                                } else {
                                    CalendarIcon(.square, size: 16)
                                        .foregroundStyle(muted)
                                }
                            }.accessibilityHidden(true)
                        Text("All day")
                    }.frame(minHeight: 32)
                }.buttonStyle(IconButtonStyle()).accessibilityAddTraits(draft.event.allDay ? .isSelected : [])
                .padding(.horizontal, compact ? 22 : 28)
                Button {
                    picker = picker == .calendar ? nil : .calendar
                } label: {
                    HStack(spacing: 10) {
                        swatch(draft.event.calendar)
                        Text(draft.event.calendar.label)
                        CalendarIcon(.chevronDown, size: 13).foregroundStyle(placeholderColor).padding(.leading, -6)
                    }.frame(minHeight: 32)
                }.buttonStyle(IconButtonStyle()).accessibilityLabel("Calendar, \(draft.event.calendar.label)")
                    .anchorPreference(key: DropdownAnchors.self, value: .bounds) { [.calendar: $0] }
                    .padding(.horizontal, compact ? 22 : 28).padding(.top, 4)
                TextField("Add description...", text: $draft.event.notes, axis: .vertical)
                    .lineLimit(3...5).focused($focus, equals: .notes).accessibilityLabel("Description")
                    .frame(minHeight: 67, alignment: .topLeading)
                    .padding(.top, 18).padding(.bottom, 12).padding(.horizontal, compact ? 22 : 28)
                if let message { Text(message).foregroundStyle(errorColor).padding(.bottom, 8).padding(.horizontal, compact ? 22 : 28) }
            }
            HStack(spacing: 10) {
                if draft.existing {
                    Button {
                        submit(delete)
                    } label: {
                        CalendarActionLabel(title: "Delete")
                    }.focusEffectDisabled().accessibilityLabel("Delete event")
                }
                Spacer()
                Button {
                    if picker == .date { picker = nil } else { cancel() }
                } label: {
                    CalendarActionLabel(title: "Cancel")
                }
                    .focusEffectDisabled()
                    .keyboardShortcut(.cancelAction)
                Button(action: saveDraft) {
                    Text("Save").foregroundStyle(textOnSolid).padding(.horizontal, 12).frame(minHeight: 32)
                        .background(textStrong, in: RoundedRectangle(cornerRadius: 6))
                        .modifier(CalendarControlFocus(radius: 6))
                }.focusEffectDisabled().keyboardShortcut(.defaultAction)
            }.font(.custom("Mulish", size: 13).weight(.semibold))
                .padding(.horizontal, 16).padding(.vertical, 10)
        }
    }

    private func timeField(_ field: Field, text: Binding<String>, label: String) -> some View {
        TextField(label, text: text).monospacedDigit().multilineTextAlignment(.center)
            .keyboardType(.numbersAndPunctuation).focused($focus, equals: field)
            .submitLabel(.done).onSubmit { commitTime(field); focus = nil }
            .frame(width: 42)
            .simultaneousGesture(TapGesture().onEnded { picker = field })
        .anchorPreference(key: DropdownAnchors.self, value: .bounds) { [field: $0] }
    }

    private func dropdown(_ field: Field) -> some View {
        let isTime = field == .start || field == .end
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    if field == .calendar {
                        ForEach(EventCalendar.allCases, id: \.self) { calendar in
                            dropdownOption(calendar.label, selected: calendar == draft.event.calendar, calendar: calendar) {
                                draft.event.calendar = calendar
                                picker = nil
                            }
                        }
                    } else {
                        let selection = field == .start ? draft.event.start : draft.event.end
                        ForEach(0..<48) { index in
                            let minute = index * 30
                            dropdownOption(clockLabel(minute), selected: minute == selection) {
                                if field == .start {
                                    startText = clockLabel(minute)
                                } else {
                                    endText = clockLabel(minute)
                                }
                                commitTime(field)
                                picker = nil
                            }
                            .id(index)
                        }
                    }
                }
                .padding(field == .calendar ? 7 : 0)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onAppear {
                if isTime {
                    let selection = field == .start ? draft.event.start : draft.event.end
                    proxy.scrollTo(min(47, selection / 30), anchor: .top)
                }
            }
        }
        .padding(isTime ? 7 : 0)
        .id(field)
    }

    private func dropdownOption(
        _ label: String, selected: Bool, calendar: EventCalendar? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let calendar { swatch(calendar, size: 14).accessibilityHidden(true) }
                Text(label).monospacedDigit()
            }
            .font(.custom("Mulish", size: 12).weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? textStrong : textSecondary)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: dropdownRowHeight, alignment: .leading)
            .background(selected ? hoverColor : clearColor, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func swatch(_ calendar: EventCalendar, size: CGFloat = 16) -> some View {
        RoundedRectangle(cornerRadius: size == 16 ? 6 : 5)
            .fill(Color(rgb: calendar.rgb)).frame(width: size, height: size)
    }
    private func syncTimes() {
        startText = clockLabel(draft.event.start)
        endText = clockLabel(draft.event.end)
    }
    private func commitTime(_ field: Field?) {
        if field == .start, let start = parseMinute(startText) { draft.event.setTime(start, draft.event.end) }
        if field == .end, let end = parseMinute(endText) { draft.event.setTime(draft.event.start, end) }
        syncTimes()
    }
    private func saveDraft() {
        if !draft.event.allDay { commitTime(focus) }
        let event = draft.event
        submit(closeOnSuccess: false) { await save(event) }
    }

    private func submit(closeOnSuccess: Bool = true, _ operation: @escaping () async -> Bool) {
        guard !submitting else { return }
        submitting = true
        Task {
            defer { submitting = false }
            if await operation() { if closeOnSuccess { cancel() } } else { message = error() }
        }
    }
}
