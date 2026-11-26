import XCTest
@testable import Calendar

final class WidgetSnapshotTests: XCTestCase {
    func testFinishedEventsFreeAgendaRows() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let morning = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 24, hour: 9)))
        let today = WidgetSnapshot.dayKey(morning, calendar: calendar)
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: morning))
        let tomorrowKey = WidgetSnapshot.dayKey(tomorrow, calendar: calendar)
        let snapshot = WidgetSnapshot(through: tomorrowKey, events: [
            WidgetEvent(id: "all-day", title: "All day", day: today, color: 0, start: nil, end: nil),
            WidgetEvent(id: "first", title: "First meeting", day: today, color: 0, start: 540, end: 585),
            WidgetEvent(id: "second", title: "Second meeting", day: today, color: 0, start: 570, end: 615),
            WidgetEvent(id: "next", title: "Tomorrow's meeting", day: tomorrowKey, color: 0, start: 540, end: 585),
        ])
        let firstEnd = morning.addingTimeInterval(45 * 60)
        let secondEnd = morning.addingTimeInterval(75 * 60)
        XCTAssertEqual(snapshot.timedEventEnds(on: morning, calendar: calendar), [firstEnd, secondEnd])
        XCTAssertEqual(snapshot.upcoming(from: morning, calendar: calendar).map(\.id), ["all-day", "first", "second"])
        XCTAssertEqual(snapshot.upcoming(from: firstEnd, calendar: calendar).map(\.id), ["all-day", "second", "next"])
        XCTAssertEqual(snapshot.upcoming(from: secondEnd, calendar: calendar).map(\.id), ["all-day", "next"])
        XCTAssertEqual(snapshot.upcoming(from: tomorrow, calendar: calendar).map(\.id), ["next"])
    }
}
