import Foundation

enum CalendarServiceError: Error {
    case expired, invalidResponse, unsupportedEvent
}

struct CalendarAPI: CalendarEventService {
    private static let auth = URL(string: "https://calendar-bff.vercel.app")!
    private static let events = URL(string: "https://calendar-server-eta.vercel.app/api/v1/events")!
    private static let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)

    let token: String

    func watch(onChange: @MainActor () async -> Void) async throws {
        var request = URLRequest(url: Self.events.appending(path: "stream"),
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 75)
        request.httpShouldHandleCookies = false
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await Self.session.bytes(for: request)
        defer { bytes.task.cancel() }
        guard let http = response as? HTTPURLResponse else { throw CalendarServiceError.invalidResponse }
        if http.statusCode == 401 { throw CalendarServiceError.expired }
        guard http.statusCode == 200,
              http.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("text/event-stream") == true else {
            throw CalendarServiceError.invalidResponse
        }
        for try await line in bytes.lines {
            try Task.checkCancellation()
            if line == "data: {}" { await onChange() }
        }
    }

    static func signIn(idToken: String, nonce: String) async throws -> CalendarAPI {
        struct SignIn: Encodable {
            struct IDToken: Encodable { let token: String; let nonce: String }
            let provider = "google"
            let idToken: IDToken
        }
        let body = try JSONEncoder().encode(SignIn(idToken: .init(token: idToken, nonce: nonce)))
        let (_, response) = try await request(auth.appending(path: "/api/auth/sign-in/social"), method: "POST", body: body)
        guard let token = response.value(forHTTPHeaderField: "set-auth-token"), !token.isEmpty else {
            throw CalendarServiceError.invalidResponse
        }
        return CalendarAPI(token: token)
    }

    func email() async throws -> String {
        struct Session: Decodable {
            struct User: Decodable { let email: String }
            let user: User
        }
        let url = Self.auth.appending(path: "/api/auth/get-session")
            .appending(queryItems: [.init(name: "disableCookieCache", value: "true")])
        let (data, _) = try await Self.request(url, token: token)
        guard let session = try JSONDecoder().decode(Session?.self, from: data) else { throw CalendarServiceError.expired }
        return session.user.email
    }

    func signOut() async throws {
        _ = try await Self.request(Self.auth.appending(path: "/api/auth/sign-out"), method: "POST",
                                   token: token, body: Data("{}".utf8))
    }

    func load() async throws -> [CalendarEvent] {
        var events: [CalendarEvent] = []
        let limit = 1000
        while true {
            let url = Self.events.appending(queryItems: [.init(name: "limit", value: String(limit)),
                                                        .init(name: "offset", value: String(events.count))])
            let (data, _) = try await Self.request(url, token: token)
            let rows = try JSONDecoder().decode([RemoteEvent].self, from: data)
            events += try rows.map { try $0.event() }
            if rows.count < limit { return events }
        }
    }

    func save(_ event: CalendarEvent, existing: Bool) async throws {
        let row = try RemoteEvent(event)
        let url = existing ? Self.events.appending(path: row.id) : Self.events
        _ = try await Self.request(url, method: existing ? "PUT" : "POST", token: token,
                                   body: JSONEncoder().encode(row))
    }

    func delete(_ id: String) async throws {
        guard let uuid = UUID(uuidString: id) else { throw CalendarServiceError.unsupportedEvent }
        _ = try await Self.request(Self.events.appending(path: uuid.uuidString), method: "DELETE", token: token,
                                   allowMissing: true)
    }

    private static func request(
        _ url: URL, method: String = "GET", token: String? = nil, body: Data? = nil, allowMissing: Bool = false
    ) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = method
        request.httpShouldHandleCookies = false
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw CalendarServiceError.invalidResponse }
        if http.statusCode == 401 { throw CalendarServiceError.expired }
        guard (200..<300).contains(http.statusCode) || (allowMissing && http.statusCode == 404) else {
            throw CalendarServiceError.invalidResponse
        }
        return (data, http)
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

struct RemoteEvent: Codable {
    private struct Metadata: Codable {
        let calendarId: EventCalendar
        let presentation: String
        let durationMinute: Int?
    }

    let id: String
    private let title: String
    private let description: String?
    private let startAt: String
    private let endAt: String
    private let allDay: Bool
    private let metadata: Metadata

    private static var utc: Calendar {
        var calendar = gregorian
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }

    init(_ event: CalendarEvent) throws {
        guard let uuid = UUID(uuidString: event.id) else { throw CalendarServiceError.unsupportedEvent }
        let day = gregorian.startOfDay(for: event.date)
        let start: Date
        let end: Date
        if event.allDay {
            guard let midnight = Self.utc.date(from: gregorian.dateComponents([.year, .month, .day], from: day)),
                  let next = Self.utc.date(byAdding: .day, value: 1, to: midnight) else {
                throw CalendarServiceError.unsupportedEvent
            }
            start = midnight
            end = next
        } else {
            start = try Self.instant(day, minute: event.start)
            end = try Self.instant(day, minute: event.end)
        }
        guard end > start else { throw CalendarServiceError.unsupportedEvent }
        let formatter = ISO8601DateFormatter()
        id = uuid.uuidString.lowercased()
        title = event.title
        description = event.notes
        startAt = formatter.string(from: start)
        endAt = formatter.string(from: end)
        allDay = event.allDay
        metadata = Metadata(calendarId: event.calendar, presentation: event.presentation ?? "standard",
                            durationMinute: event.duration)
    }

    func event() throws -> CalendarEvent {
        guard let uuid = UUID(uuidString: id), let start = Self.parse(startAt), let end = Self.parse(endAt),
              end > start, ["standard", "focus", "call"].contains(metadata.presentation) else {
            throw CalendarServiceError.unsupportedEvent
        }
        let day: Date
        let first: Int
        let last: Int
        if allDay {
            guard start == Self.utc.startOfDay(for: start), end.timeIntervalSince(start) == 86_400,
                  let date = gregorian.date(from: Self.utc.dateComponents([.year, .month, .day], from: start)) else {
                throw CalendarServiceError.unsupportedEvent
            }
            day = date
            first = 540
            last = 585
        } else {
            day = gregorian.startOfDay(for: start)
            first = Self.minute(start)
            if gregorian.isDate(end, inSameDayAs: day) { last = Self.minute(end) }
            else if end == gregorian.startOfDay(for: addingDays(1, to: day)) { last = 1440 }
            else { throw CalendarServiceError.unsupportedEvent }
            guard try Self.instant(day, minute: first) == start, try Self.instant(day, minute: last) == end else {
                throw CalendarServiceError.unsupportedEvent
            }
        }
        return CalendarEvent(id: uuid.uuidString.lowercased(), title: title, calendar: metadata.calendarId,
                             notes: description ?? "", date: day, allDay: allDay, start: first, end: last,
                             duration: metadata.durationMinute ?? (last - first), presentation: metadata.presentation)
    }

    private static func parse(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: value)
    }

    private static func minute(_ date: Date) -> Int {
        gregorian.component(.hour, from: date) * 60 + gregorian.component(.minute, from: date)
    }

    private static func instant(_ day: Date, minute: Int) throws -> Date {
        guard (0...1440).contains(minute) else { throw CalendarServiceError.unsupportedEvent }
        let date = minute == 1440 ? addingDays(1, to: day) : day
        var parts = gregorian.dateComponents([.year, .month, .day], from: date)
        parts.hour = (minute % 1440) / 60
        parts.minute = minute % 60
        parts.second = 0
        let before = gregorian.startOfDay(for: date).addingTimeInterval(-1)
        guard let first = gregorian.nextDate(after: before, matching: parts, matchingPolicy: .strict,
                                             repeatedTimePolicy: .first),
              first == gregorian.nextDate(after: before, matching: parts, matchingPolicy: .strict,
                                          repeatedTimePolicy: .last) else { throw CalendarServiceError.unsupportedEvent }
        return first
    }
}
