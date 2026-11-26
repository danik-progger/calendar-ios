import GoogleSignIn
import SwiftUI

@main struct CalendarApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var account = CalendarAccount()
    @State private var datePickerSelection: Date?
    var body: some Scene {
        WindowGroup {
            Group {
                if let shared = account.store {
                    CalendarHome(store: shared, datePickerSelection: $datePickerSelection,
                                 email: account.email, accountAction: { await account.signOut() })
                        .task(id: scenePhase) {
                            if scenePhase == .active { await shared.synchronize() }
                        }
                } else {
                    signInScreen
                }
            }
                .task { await account.restore() }
                .onOpenURL { url in
                    if url == WidgetSnapshot.datePickerURL {
                        datePickerSelection = gregorian.startOfDay(for: .now)
                    } else {
                        _ = GIDSignIn.sharedInstance.handle(url)
                    }
                }
                .background(surfaceColor)
                .font(.custom("Mulish", size: 17, relativeTo: .body))
                .tint(controlFocus)
                .preferredColorScheme(.light)
        }
    }

    private var signInScreen: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    if account.operation == .restoring {
                        Text("Checking your session…")
                    } else {
                        Text("Sign in to Calendar")
                            .font(calendarHeadingFont)
                            .accessibilityAddTraits(.isHeader)
                        Button { Task { await account.signIn() } } label: {
                            let title: LocalizedStringKey = account.operation == .signingIn
                                ? "Connecting…" : "Continue with Google"
                            Text(title)
                                .fontWeight(.semibold)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(hoverColor, in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(Rectangle())
                                .modifier(CalendarControlFocus(radius: 6))
                        }
                        .opacity(account.busy ? 0.5 : 1)
                        .padding(.top, 20)
                        if let error = account.error {
                            Text(error).foregroundStyle(errorColor).padding(.top, 8)
                            if error.hasPrefix("Couldn’t check") {
                                Button { Task { await account.restore() } } label: {
                                    CalendarActionLabel(title: "Retry session", minHeight: 44)
                                }
                            }
                        }
                    }
                }
                .font(.custom("Mulish", size: 13, relativeTo: .body))
                .foregroundStyle(textStrong)
                .multilineTextAlignment(.center)
                .buttonStyle(.plain)
                .disabled(account.busy)
                .padding(28)
                .frame(maxWidth: 360)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
        }
    }
}

let calendarHeadingFont = Font.custom("Mulish", size: 20, relativeTo: .title3).weight(.bold)
let textOnSolid = surfaceColor
let clearColor = Color.clear
let errorColor = Color(rgb: 0xa83926)
let muted = Color(rgb: 0x737780)
let hoverColor = Color(rgb: 0xf5f5f5)
let controlFocus = textStrong
let eventShadowColor = Color(rgb: 0x3b3429).opacity(32.0 / 255)
let modalOverlayColor = Color(rgb: 0x303640).opacity(0.30)
let placeholderColor = Color(rgb: 0xa0a5ae)
let outsideMonthColor = Color(rgb: 0xaeb3bb)
