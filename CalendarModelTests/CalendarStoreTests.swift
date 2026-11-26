import XCTest
@testable import Calendar

final class CalendarStoreTests: XCTestCase {
    func testSharedEventKeepsDateMidnightAndMetadata() throws {
        let day = try XCTUnwrap(gregorian.date(from: DateComponents(year: 2026, month: 7, day: 16)))
        for allDay in [false, true] {
            let original = CalendarEvent(id: UUID().uuidString.lowercased(), title: "Shared event",
                                         calendar: .health, notes: "Shared note", date: day, allDay: allDay,
                                         start: allDay ? 540 : 1380, end: allDay ? 585 : 1440,
                                         duration: 60, presentation: "focus")
            let bytes = try JSONEncoder().encode(RemoteEvent(original))
            let decoded = try JSONDecoder().decode(RemoteEvent.self, from: bytes).event()
            XCTAssertEqual(decoded, original)
            if allDay {
                let wire = String(decoding: bytes, as: UTF8.self)
                XCTAssertTrue(wire.contains("2026-07-16T00:00:00Z"))
                XCTAssertTrue(wire.contains("2026-07-17T00:00:00Z"))
            }
        }
    }

    @MainActor func testInvalidSavesLeaveTheDeletedEventAvailableToUndo() async {
        let original = CalendarEvent(title: "Original", date: Date(timeIntervalSince1970: 0))
        let removed = CalendarEvent(title: "Removed", date: original.date)
        let service = EventServiceStub()
        service.onLoad = { [original, removed] }
        let store = EventStore(service: service)
        await store.load()
        let deleted = await store.delete(removed.id)
        XCTAssertTrue(deleted)
        let invalid: [(inout CalendarEvent) -> Void] = [
            { $0.id = "" }, { $0.title = "  " }, { $0.duration = 0 },
            { $0.start = -1 }, { $0.start = Int.max }, { $0.end = 1441 },
            { $0.end = Int.min }, { $0.end = $0.start }
        ]
        for invalidate in invalid {
            var event = original
            invalidate(&event)
            let saved = await store.save(event)
            XCTAssertFalse(saved)
            XCTAssertEqual(store.events, [original])
        }
        XCTAssertEqual(service.requests, [.load, .delete(removed.id)])
        await store.undo()
        XCTAssertEqual(store.events, [original, removed])
        XCTAssertEqual(service.requests, [.load, .delete(removed.id), .save(removed, existing: false)])
    }

    @MainActor func testSuccessfulSaveSurvivesReload() async {
        let service = EventServiceStub()
        var serverEvents: [CalendarEvent] = []
        service.onLoad = { serverEvents }
        service.onSave = { event in serverEvents.append(event) }
        let store = EventStore(service: service)
        await store.load()
        var event = CalendarEvent(title: " Last slot ", date: Date(timeIntervalSince1970: 0))
        event.setTime(1440, 1485)
        let saved = await store.save(event)
        XCTAssertTrue(saved)
        event.title = "Last slot"
        await store.load()
        XCTAssertEqual(store.events, [event])
        XCTAssertEqual(service.requests, [.load, .save(event, existing: false), .load])
    }

    @MainActor func testInvalidServerEventsFailLoad() async {
        let service = EventServiceStub()
        service.onLoad = { [CalendarEvent(date: Date())] }
        let store = EventStore(service: service)
        await store.load()
        XCTAssertNil(store.events)
        XCTAssertNotNil(store.error)
    }
}
