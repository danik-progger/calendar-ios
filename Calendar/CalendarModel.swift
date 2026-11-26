import Foundation
import Observation
import SwiftUI

enum EventCalendar: String, Codable, CaseIterable {
    case birthdays, personal, work, health
    var label: String { rawValue.capitalized }
    var rgb: UInt32 {
        switch self {
        case .birthdays: birthdaysRGB
        case .personal: personalRGB
        case .work: workRGB
        case .health: healthRGB
        }
    }
}

func parseMinute(_ text: String) -> Int? {
    let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":", omittingEmptySubsequences: false)
    guard parts.count == 2, (1...2).contains(parts[0].count), parts[1].count == 2,
          parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
          let hour = Int(parts[0]), let minute = Int(parts[1]),
          (0...24).contains(hour), (0...59).contains(minute), hour < 24 || minute == 0 else { return nil }
    return hour * 60 + minute
}
func snapped(_ minute: Double) -> Int { Int((minute / 5).rounded()) * 5 }

struct CalendarEvent: Identifiable, Equatable {
    var id = UUID().uuidString
    var title = ""
    var calendar = EventCalendar.work
    var notes = ""
    var date: Date
    var allDay = false
    var start = 540
    var end = 585
    var duration = 45
    var presentation: String?

    mutating func setTime(_ start: Int, _ end: Int) {
        self.end = min(1440, max(1, end, min(start, 1439) + 5))
        self.start = max(0, min(start, self.end - 5))
    }

    func moved(to date: Date, minute: Int?) -> Self {
        var next = self
        next.date = date
        next.duration = allDay ? duration : end - start
        next.allDay = minute == nil
        if let minute { next.setTime(minute, minute + next.duration) }
        return next
    }
}

enum ViewMode: Int, CaseIterable {
    case day = 1, threeDay = 3, week = 7
    var label: String { switch self { case .day: "Day"; case .threeDay: "3-day"; case .week: "Week" } }
    var step: Int { self == .week ? 7 : 1 }
    static func initial(_ width: CGFloat) -> Self { width < 960 ? .day : width < 1440 ? .threeDay : .week }
}

enum UndoNotice: String {
    case deleted = "Event deleted"
    case restoreFailed = "Couldn’t restore. Try again."
}

@MainActor @Observable final class EventStore {
    private(set) var events: [CalendarEvent]?
    private(set) var deleted: [(CalendarEvent, Int)] = []
    var error: String?
    var notice: UndoNotice?
    var busy = false
    private var noticeTask: Task<Void, Never>?
    private let service: any CalendarEventService
    private let onExpired: @MainActor () -> Void
    private let onConfirmedEvents: @MainActor ([CalendarEvent]) -> Void
    private var refreshPending = false
    private var confirmedEvents: [CalendarEvent]?
    private var pendingSaves: [(event: CalendarEvent, result: CheckedContinuation<Bool, Never>)] = []

    func synchronize() async {
        var retry: UInt64 = 1
        while !Task.isCancelled {
            do {
                try await service.watch { [weak self] in
                    retry = 1
                    await self?.load()
                }
            } catch is CancellationError { return }
            catch CalendarServiceError.expired { onExpired(); return }
            catch { }
            do { try await Task.sleep(for: .seconds(retry)) } catch { return }
            retry = min(retry * 2, 30)
        }
    }

    init(
        service: any CalendarEventService,
        onExpired: @escaping @MainActor () -> Void = {},
        onConfirmedEvents: @escaping @MainActor ([CalendarEvent]) -> Void = { _ in }
    ) {
        self.service = service
        self.onExpired = onExpired
        self.onConfirmedEvents = onConfirmedEvents
    }

    func load() async {
        guard !busy else { refreshPending = true; return }
        busy = true
        defer { finishOperation() }
        refreshPending = false
        error = nil
        do {
            let rows = try await service.load()
            try Self.validate(rows)
            acceptLoaded(rows)
        } catch CalendarServiceError.expired { onExpired() }
        catch { self.error = "Couldn’t load your calendar." }
    }

    @discardableResult func save(_ event: CalendarEvent, animated: Bool = true) async -> Bool {
        guard var events else { return false }
        var event = event
        event.title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !event.title.isEmpty else { error = "Add a title to save this event."; return false }
        let index = events.firstIndex(where: { $0.id == event.id })
        if let index { events[index] = event }
        else { events.append(event) }
        do { try Self.validate(events) }
        catch { self.error = "Couldn’t save this event. Check its date and times."; return false }
        if confirmedEvents == nil { confirmedEvents = self.events }
        if animated {
            self.events = events
        } else {
            withTransaction(\.disablesAnimations, true) { self.events = events }
        }
        error = nil
        return await withCheckedContinuation { result in
            pendingSaves.append((event, result))
            startNextSave()
        }
    }

    private func acceptLoaded(_ rows: [CalendarEvent]) {
        onConfirmedEvents(rows)
        if confirmedEvents != nil { confirmedEvents = rows; publishSaves() }
        else { events = rows }
    }

    private func publishSaves() {
        guard var next = confirmedEvents else { return }
        for (event, _) in pendingSaves {
            if let index = next.firstIndex(where: { $0.id == event.id }) { next[index] = event }
            else { next.append(event) }
        }
        events = next
    }

    private func startNextSave() {
        guard !busy, let pending = pendingSaves.first, var next = confirmedEvents else { return }
        busy = true
        let index = next.firstIndex(where: { $0.id == pending.event.id })
        if let index { next[index] = pending.event } else { next.append(pending.event) }
        Task {
            var saved = false
            do {
                try await service.save(pending.event, existing: index != nil)
                confirmedEvents = next
                onConfirmedEvents(next)
                saved = true
            } catch CalendarServiceError.expired { onExpired() }
            catch { self.error = "Couldn’t save your changes. Try again." }
            pendingSaves.removeFirst()
            publishSaves()
            if pendingSaves.isEmpty { confirmedEvents = nil }
            pending.result.resume(returning: saved)
            finishOperation()
        }
    }

    func delete(_ id: String) async -> Bool {
        guard !busy, var events, let index = events.firstIndex(where: { $0.id == id }) else { return false }
        let event = events.remove(at: index)
        guard await commit(events, remote: { try await $0.delete(id) }) else { return false }
        deleted.append((event, index))
        notice = .deleted
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { notice = nil }
        }
        return true
    }

    func undo() async {
        guard !busy, var events, let (event, index) = deleted.last else { return }
        events.insert(event, at: min(index, events.count))
        noticeTask?.cancel()
        guard await commit(events, remote: { try await $0.save(event, existing: false) }) else {
            error = nil
            notice = .restoreFailed
            return
        }
        deleted.removeLast()
        notice = nil
    }

    private func commit(_ next: [CalendarEvent], remote: (any CalendarEventService) async throws -> Void) async -> Bool {
        busy = true
        defer { finishOperation() }
        do {
            try Self.validate(next)
            try await remote(service)
            acceptLoaded(next)
            error = nil
            return true
        } catch CalendarServiceError.expired {
            onExpired()
        } catch CalendarServiceError.unsupportedEvent {
            error = "Couldn’t save this event. Check its date and times."
        } catch {
            self.error = "Couldn’t save your changes. Try again."
        }
        return false
    }

    private func finishOperation() {
        busy = false
        startNextSave()
        if !busy && refreshPending {
            Task { [weak self] in await self?.load() }
        }
    }

    private static func validate(_ events: [CalendarEvent]) throws {
        guard Set(events.map(\.id)).count == events.count, events.allSatisfy({
            !$0.id.isEmpty && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            (1...1440).contains($0.duration) && (0..<1440).contains($0.start) &&
            $0.end <= 1440 && $0.end > $0.start
        }) else { throw CalendarServiceError.invalidResponse }
    }
}
