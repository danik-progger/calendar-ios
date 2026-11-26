import GoogleSignIn
import Security
import SwiftUI

@MainActor @Observable final class CalendarAccount {
    enum Operation {
        case restoring, signingIn, signingOut
    }

    private(set) var store: EventStore?
    private(set) var email: String?
    private(set) var operation: Operation? = .restoring
    private(set) var error: String?
    private var api: CalendarAPI?

    var busy: Bool { operation != nil }

    func restore() async {
        operation = .restoring
        error = nil
        defer { operation = nil }
        do {
            guard let token = try Self.readToken() else {
                CalendarWidgetSync.clear()
                return
            }
            try await connect(CalendarAPI(token: token), persist: false)
        } catch CalendarServiceError.expired {
            expire()
        } catch {
            self.error = "Couldn’t check your session. Try again."
        }
    }

    func signIn() async {
        guard !busy else { return }
        error = nil
        guard let client = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String,
              let web = Bundle.main.object(forInfoDictionaryKey: "GIDServerClientID") as? String,
              client.hasSuffix(".apps.googleusercontent.com"), web.hasSuffix(".apps.googleusercontent.com"),
              let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]],
              types.contains(where: {
                  ($0["CFBundleURLSchemes"] as? [String])?.contains(client.split(separator: ".").reversed().joined(separator: ".")) == true
              }) else {
            error = "Google sign-in isn’t configured for this build."
            return
        }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard var presenter = windows.first(where: \.isKeyWindow)?.rootViewController else { return }
        while let presented = presenter.presentedViewController { presenter = presented }
        operation = .signingIn
        defer { operation = nil }
        let signIn = GIDSignIn.sharedInstance
        signIn.configuration = GIDConfiguration(clientID: client, serverClientID: web)
        do {
            let nonce = UUID().uuidString
            let result = try await signIn.signIn(withPresenting: presenter, hint: nil, additionalScopes: nil, nonce: nonce)
            defer { signIn.signOut() }
            guard let idToken = result.user.idToken?.tokenString else { throw CalendarServiceError.invalidResponse }
            let api = try await CalendarAPI.signIn(idToken: idToken, nonce: nonce)
            do { try await connect(api, persist: true) }
            catch {
                try? await api.signOut()
                throw error
            }
        } catch let error as GIDSignInError where error.code == .canceled {
            return
        } catch {
            self.error = "Couldn’t sign in with Google. Try again."
        }
    }

    func signOut() async {
        guard !busy, let api, store?.busy == false else { return }
        operation = .signingOut
        defer { operation = nil }
        store?.busy = true
        defer { store?.busy = false }
        do {
            try await api.signOut()
            expire(message: nil)
        } catch CalendarServiceError.expired {
            expire(message: nil)
        } catch {
            store?.error = "Couldn’t sign out. Try again."
        }
    }

    private func connect(_ api: CalendarAPI, persist: Bool) async throws {
        let email = try await api.email()
        if persist {
            try Self.writeToken(api.token)
            CalendarWidgetSync.clear()
        }
        self.email = email
        self.api = api
        store = EventStore(
            service: api,
            onExpired: { [weak self] in
                guard self?.api?.token == api.token else { return }
                self?.expire()
            },
            onConfirmedEvents: { [weak self] events in
                guard self?.api?.token == api.token else { return }
                CalendarWidgetSync.publish(events)
            }
        )
    }

    private func expire(message: String? = "Session expired. Sign in again.") {
        api = nil
        store = nil
        email = nil
        CalendarWidgetSync.clear()
        error = message
        let status = SecItemDelete(Self.keychain as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            error = "Couldn’t remove the saved session."
        }
    }

    private static var keychain: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "dev.calendar.mobile.ios.shared",
         kSecAttrAccount as String: "better-auth"]
    }

    private static func readToken() throws -> String? {
        var query = keychain
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data, let token = String(data: data, encoding: .utf8) else {
            throw CalendarServiceError.invalidResponse
        }
        return token
    }

    private static func writeToken(_ token: String) throws {
        let data = Data(token.utf8)
        let value = [kSecValueData as String: data]
        var status = SecItemUpdate(keychain as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            var item = keychain
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw CalendarServiceError.invalidResponse }
    }
}
