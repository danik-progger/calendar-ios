import Foundation
import Security

struct WidgetEvent: Codable, Equatable, Identifiable {
    let id: String
    let title: String
    let day: String
    let color: UInt32
    let start: Int?
    let end: Int?
}

struct WidgetSnapshot: Codable, Equatable {
    static let kind = "CalendarAgendaWidget"
    static let datePickerURL = URL(string: "dev.calendar.mobile.ios://date-picker")
    static let agendaDays = 7
    static let eventLimit = 3
    static let cacheDays = 14

    let through: String
    let events: [WidgetEvent]

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .autoupdatingCurrent
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }

    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        String(format: "%04d-%02d-%02d", calendar.component(.year, from: date),
               calendar.component(.month, from: date), calendar.component(.day, from: date))
    }

    func upcoming(from date: Date, calendar: Calendar) -> [WidgetEvent] {
        let today = Self.dayKey(date, calendar: calendar)
        let lastDay = calendar.date(byAdding: .day, value: Self.agendaDays - 1, to: date) ?? date
        let range = today...Self.dayKey(lastDay, calendar: calendar)
        let minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        return Array(events.lazy.filter { event in
            range.contains(event.day) && (event.day != today || (event.end ?? 1440) > minute)
        }.prefix(Self.eventLimit))
    }

    func timedEventEnds(on day: Date, calendar: Calendar) -> [Date] {
        let key = Self.dayKey(day, calendar: calendar)
        let ends = events.compactMap { event -> Date? in
            guard event.day == key, let end = event.end, (0..<1440).contains(end) else { return nil }
            return calendar.date(bySettingHour: end / 60, minute: end % 60, second: 0, of: day, matchingPolicy: .strict)
        }
        return Set(ends).filter { calendar.isDate($0, inSameDayAs: day) }.sorted()
    }

    private static var file: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.dev.calendar.mobile.ios")?
            .appending(path: "Library/Caches/calendar-widget.json")
    }

    private static var keychainQuery: [String: Any]? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "CalendarWidgetKeychainGroup") as? String,
              !group.isEmpty else { return nil }
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "dev.calendar.mobile.ios.widget",
            kSecAttrAccount as String: "agenda",
            kSecAttrAccessGroup as String: group,
        ]
    }

    static func load() -> Self? {
        if var query = keychainQuery {
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
                  let data = result as? Data else { return nil }
            return try? JSONDecoder().decode(Self.self, from: data)
        }
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func saveIfChanged() -> Bool {
        guard self != Self.load(), let data = try? JSONEncoder().encode(self) else { return false }
        if var query = Self.keychainQuery {
            let attributes = [kSecValueData as String: data]
            let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            if status != errSecItemNotFound { return status == errSecSuccess }
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
        }

        guard let file = Self.file else { return false }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    static func clear() {
        if let query = keychainQuery {
            _ = SecItemDelete(query as CFDictionary)
            return
        }
        if let file { try? FileManager.default.removeItem(at: file) }
    }
}
