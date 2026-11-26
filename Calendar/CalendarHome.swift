import SwiftUI

struct CalendarHome: View {
    private enum AccountFocus { case trigger, email }
    private static let toolbarHeight: CGFloat = 56
    private static let toolbarTrailingInset: CGFloat = 12

    private struct DatePickerAnchor: PreferenceKey {
        static let defaultValue: Anchor<CGRect>? = nil

        static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
            value = nextValue() ?? value
        }
    }

    @Bindable var store: EventStore
    @Binding var datePickerSelection: Date?
    var email: String?
    var accountAction: (() async -> Void)?
    @State private var now = Date()
    @State private var anchor = gregorian.startOfDay(for: Date())
    @State private var mode = ViewMode.day
    @State private var editor: EditorDraft?
    @State private var editorRevision = 0
    @State private var accountHovered = false
    @State private var accountMenuOpen = false
    @AccessibilityFocusState private var accountFocus: AccountFocus?

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            VStack(spacing: 0) {
                toolbar(compact: width < 720)
                if let events = store.events {
                    CalendarBoard(events: events, days: (0..<mode.rawValue).map { addingDays($0, to: anchor) },
                                  current: now, open: open, create: create,
                                  move: { event in Task { await store.save(event, animated: false) } },
                                  change: { event in Task { await store.save(event) } }, shift: shift)
                } else {
                    VStack(spacing: 12) {
                        if let error = store.error {
                            Text(error).foregroundStyle(errorColor)
                            Button("Try again") { Task { await store.load() } }
                        } else {
                            Text("Loading your calendar…")
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .accessibilityHidden(editor != nil || accountMenuOpen || datePickerSelection != nil)
            .overlay(alignment: .bottomTrailing) {
                if let notice = store.notice {
                    HStack(spacing: 24) {
                        Text(notice.rawValue).fontWeight(.medium)
                            .foregroundStyle(notice == .restoreFailed ? errorColor : textStrong)
                        Button { Task { await store.undo() } } label: {
                            CalendarActionLabel(title: "Undo")
                        }.focusEffectDisabled().disabled(store.busy)
                    }
                    .buttonStyle(.plain).foregroundStyle(textStrong)
                    .padding(.leading, 17).padding(.trailing, 13).padding(.vertical, 11)
                    .background(surfaceColor, in: RoundedRectangle(cornerRadius: 8))
                    .shadow(color: eventShadowColor, radius: 12, y: 8).padding(20)
                }
            }
            .onChange(of: store.notice) { _, notice in
                if let notice { AccessibilityNotification.Announcement(notice.rawValue).post() }
            }
            .overlay(alignment: .topTrailing) {
                if accountMenuOpen, let email, let accountAction {
                    accountMenu(email: email, signOut: accountAction)
                        .accessibilityHidden(datePickerSelection != nil)
                }
            }
            .onChange(of: accountMenuOpen) { _, open in
                accountFocus = open ? .email : .trigger
            }
            .overlay {
                if let editor {
                    let isPhone = UIDevice.current.userInterfaceIdiom == .phone
                    GeometryReader { screen in
                        EventEditor(draft: editor, compact: width <= 560,
                                    topInset: isPhone ? screen.size.height * 0.14 : nil,
                                    visibleHeight: geometry.size.height, cancel: { editorRevision += 1; self.editor = nil },
                                    save: { event in
                                        let revision = editorRevision
                                        self.editor = nil
                                        let saved = await store.save(event)
                                        if !saved && self.editor == nil && editorRevision == revision {
                                            self.editor = EditorDraft(event: event, existing: editor.existing)
                                        }
                                        return saved
                                    }, delete: { await store.delete(editor.event.id) },
                                    error: { store.error }).id(editor.event.id)
                    }
                    .ignoresSafeArea(isPhone ? .keyboard : [], edges: .bottom)
                    .accessibilityHidden(datePickerSelection != nil)
                }
            }
            .overlayPreferenceValue(DatePickerAnchor.self) { trigger in
                if let trigger, let datePickerSelection {
                    CalendarDatePicker(anchor: trigger, selectedDate: datePickerSelection,
                                       dismiss: { self.datePickerSelection = nil }) { date in
                        anchor = mode == .week ? monday(date) : date
                        self.datePickerSelection = nil
                    }
                    .id(datePickerSelection)
                }
            }
            .alert(store.error ?? "Calendar unavailable", isPresented: Binding(
                get: { editor == nil && store.events != nil && store.error != nil },
                set: { if !$0 { store.error = nil } }
            )) { Button("OK", role: .cancel) {} }
            .onAppear {
                mode = ViewMode.initial(width)
                goToday()
            }
            .task { if store.events == nil { await store.load() } }
            .onChange(of: width) { _, next in
                if next < 720 { mode = .day }
                else if mode == .day && next >= 1440 { setMode(.week) }
            }
        }
        .font(.custom("Mulish", size: 13, relativeTo: .body))
        .foregroundStyle(textStrong)
        .task {
            while !Task.isCancelled {
                now = Date()
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .background {
            if datePickerSelection != nil {
                Button("Dismiss date picker") { datePickerSelection = nil }
                    .keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
            } else if editor == nil, !accountMenuOpen, !store.deleted.isEmpty {
                Button("Undo deletion") { Task { await store.undo() } }.keyboardShortcut("z", modifiers: .command)
                    .opacity(0).accessibilityHidden(true)
            }
        }
    }

    private func toolbar(compact: Bool) -> some View {
        HStack(spacing: 12) {
            Button { datePickerSelection = anchor } label: {
                Text(dateLabel(anchor, "MMM yyyy")).font(.custom("Mulish", size: 14)).fixedSize()
                    .frame(minHeight: 44).contentShape(Rectangle())
                    .modifier(CalendarControlFocus())
            }
            .accessibilityHint("Choose a date")
            .anchorPreference(key: DatePickerAnchor.self, value: .bounds) { $0 }
            HStack(spacing: 4) {
                arrow(.chevronLeft, label: "Previous period") { shift(-mode.step) }
                Button(action: goToday) {
                    Text("Today").padding(.horizontal, 6).frame(minHeight: 32)
                        .modifier(CalendarControlFocus())
                }.focusEffectDisabled()
                arrow(.chevronRight, label: "Next period") { shift(mode.step) }
            }.foregroundStyle(textSecondary)
            Spacer(minLength: 4)
            if !compact {
                HStack(spacing: 0) {
                    ForEach([ViewMode.threeDay, .week], id: \.self) { option in
                        Button { setMode(option) } label: {
                            Text(option.label).frame(minWidth: 52, minHeight: 26)
                                .background(mode == option ? surfaceColor : clearColor, in: RoundedRectangle(cornerRadius: 6))
                                .foregroundStyle(mode == option ? textStrong : muted)
                                .modifier(CalendarControlFocus(radius: 6))
                        }.focusEffectDisabled().accessibilityAddTraits(mode == option ? .isSelected : [])
                    }
                }.padding(2).background(hoverColor, in: RoundedRectangle(cornerRadius: 7))
            }
            if email != nil, accountAction != nil {
                let active = accountHovered || accountMenuOpen
                Button { accountMenuOpen.toggle() } label: {
                    CalendarIcon(.userRound, size: 17)
                        .foregroundStyle(active ? textStrong : muted)
                        .frame(width: 28, height: 28)
                        .background(hoverColor, in: Circle())
                        .modifier(CalendarControlFocus(radius: 14))
                        .frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle())
                }
                .onHover { accountHovered = $0 }
                .focusEffectDisabled().buttonStyle(IconButtonStyle()).disabled(store.busy)
                .accessibilityLabel("Calendar account")
                .accessibilityFocused($accountFocus, equals: .trigger)
            }
        }
        .buttonStyle(.plain).font(.custom("Mulish", size: 12))
        .padding(.leading, 20).padding(.trailing, Self.toolbarTrailingInset).frame(height: Self.toolbarHeight)
    }

    private func accountMenu(email: String, signOut: @escaping () async -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        return ZStack(alignment: .topTrailing) {
            clearColor.contentShape(Rectangle()).ignoresSafeArea()
                .onTapGesture { accountMenuOpen = false }
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                accountRow(Text(verbatim: email), icon: .mail, minHeight: 36)
                    .accessibilityFocused($accountFocus, equals: .email)
                Button {
                    accountMenuOpen = false
                    Task { await signOut() }
                } label: {
                    accountRow(Text("Log out"), icon: .logOut, minHeight: 44)
                        .modifier(CalendarControlFocus(radius: 6))
                }
                .focusEffectDisabled().disabled(store.busy)
                .opacity(store.busy ? 0.5 : 1)
            }
            .buttonStyle(.plain)
            .padding(4)
            .frame(maxWidth: 200)
            .background { shape.fill(surfaceColor).onTapGesture {} }
            .shadow(color: eventShadowColor, radius: 12, y: 4)
            .accessibilityElement(children: .contain)
            .accessibilityAction(.escape) { accountMenuOpen = false }
            .padding(.horizontal, Self.toolbarTrailingInset)
            .padding(.top, Self.toolbarHeight)
        }
        .background {
            Button("Dismiss account menu") { accountMenuOpen = false }
                .keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
        }
    }

    private func accountRow(_ title: Text, icon: IconName, minHeight: CGFloat) -> some View {
        HStack(spacing: 8) {
            CalendarIcon(icon, size: 16)
            title.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func arrow(_ icon: IconName, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            CalendarIcon(icon, size: 17)
                .frame(width: 24, height: 36).contentShape(Rectangle())
                .modifier(CalendarControlFocus())
        }.focusEffectDisabled().buttonStyle(IconButtonStyle()).accessibilityLabel(label)
    }

    private func setMode(_ next: ViewMode) {
        if next == .week && mode != .week { anchor = monday(anchor) }
        mode = next
    }
    private func shift(_ count: Int) { anchor = addingDays(count, to: anchor) }
    private func goToday() {
        let today = gregorian.startOfDay(for: Date())
        anchor = mode == .week ? monday(today) : today
    }
    private func open(_ event: CalendarEvent) {
        editorRevision += 1
        store.error = nil
        editor = EditorDraft(event: event, existing: true)
    }
    private func create(_ date: Date, _ minute: Int?) {
        editorRevision += 1
        store.error = nil
        var event = CalendarEvent(date: date, allDay: minute == nil)
        if let minute { event.setTime(minute, minute + 45) }
        editor = EditorDraft(event: event, existing: false)
    }
}
