import Observation
import XCTest
@testable import Calendar

final class CalendarSynchronizationTests: XCTestCase {
    @MainActor func testOptimisticSaveSurvivesAnInFlightLoad() async throws {
        let original = CalendarEvent(title: "Original", date: Date(timeIntervalSince1970: 0))
        let moved = original.moved(to: addingDays(1, to: original.date), minute: 660)
        let addedOnServer = CalendarEvent(title: "Added on server", date: original.date)
        let service = EventServiceStub()
        service.onLoad = { [original] }
        let store = EventStore(service: service)
        await store.load()

        let loadStarted = XCTestExpectation(description: "Reload requested")
        let reloadGate = AsyncStream<Void>.makeStream()
        defer { reloadGate.continuation.finish() }
        service.onLoad = {
            loadStarted.fulfill()
            for await _ in reloadGate.stream { }
            return [original, addedOnServer]
        }
        let reload = Task { await store.load() }
        try await waitForSignal(loadStarted)

        let edited = nextEventChange(in: store)
        let save = Task { await store.save(moved) }
        try await waitForSignal(edited)
        XCTAssertEqual(store.events, [moved])
        XCTAssertEqual(service.requests, [.load, .load])

        reloadGate.continuation.finish()
        await reload.value
        let saved = await save.value
        XCTAssertTrue(saved)
        XCTAssertEqual(store.events, [moved, addedOnServer])
        XCTAssertEqual(service.requests, [.load, .load, .save(moved, existing: true)])
    }

    @MainActor func testFailedSaveKeepsQueuedEditAndDefersStreamRefresh() async throws {
        let original = CalendarEvent(title: "Original", date: Date(timeIntervalSince1970: 0))
        let moved = original.moved(to: addingDays(1, to: original.date), minute: 660)
        let added = CalendarEvent(title: "New event", date: original.date)
        let service = EventServiceStub()
        service.onLoad = { [original] }
        let store = EventStore(service: service)
        await store.load()

        let watchStarted = XCTestExpectation(description: "Watch started")
        let invalidationHandled = XCTestExpectation(description: "Invalidation handled")
        let changes = AsyncStream<Void>.makeStream()
        service.onWatch = { onChange in
            watchStarted.fulfill()
            for await _ in changes.stream {
                await onChange()
                invalidationHandled.fulfill()
            }
        }
        let watch = Task { await store.synchronize() }
        defer {
            watch.cancel()
            changes.continuation.finish()
        }
        try await waitForSignal(watchStarted)

        let firstStarted = XCTestExpectation(description: "First write requested")
        let secondStarted = XCTestExpectation(description: "Second write requested")
        let firstGate = AsyncStream<Void>.makeStream()
        let secondGate = AsyncStream<Void>.makeStream()
        defer {
            firstGate.continuation.finish()
            secondGate.continuation.finish()
        }
        service.onSave = { event in
            if event.id == moved.id {
                firstStarted.fulfill()
                for await _ in firstGate.stream { }
                throw CalendarServiceError.invalidResponse
            }
            secondStarted.fulfill()
            for await _ in secondGate.stream { }
        }
        let first = Task { await store.save(moved) }
        try await waitForSignal(firstStarted)
        XCTAssertEqual(store.events, [moved])

        let queued = nextEventChange(in: store)
        let second = Task { await store.save(added) }
        try await waitForSignal(queued)
        _ = changes.continuation.yield(())
        try await waitForSignal(invalidationHandled)
        XCTAssertEqual(store.events, [moved, added])

        let initialRequests: [EventServiceStub.Request] = [.load, .watch, .save(moved, existing: true)]
        XCTAssertEqual(service.requests, initialRequests)
        firstGate.continuation.finish()
        try await waitForSignal(secondStarted)
        let savedFirst = await first.value
        XCTAssertFalse(savedFirst)
        XCTAssertEqual(store.events, [original, added])
        XCTAssertEqual(service.requests, initialRequests + [.save(added, existing: false)])

        let refreshed = XCTestExpectation(description: "Deferred refresh requested")
        service.onLoad = {
            refreshed.fulfill()
            return [original, added]
        }
        secondGate.continuation.finish()
        let savedSecond = await second.value
        XCTAssertTrue(savedSecond)
        try await waitForSignal(refreshed)
        XCTAssertEqual(store.events, [original, added])

        watch.cancel()
        await watch.value
        XCTAssertEqual(service.requests, initialRequests + [.save(added, existing: false), .load])
    }

    @MainActor func testExpiredStreamNotifiesAccountAndStopsWatching() async throws {
        let service = EventServiceStub()
        service.onWatch = { _ in throw CalendarServiceError.expired }
        var expiryCount = 0
        let store = EventStore(service: service, onExpired: { expiryCount += 1 })
        let watchStopped = XCTestExpectation(description: "Expired watch stopped")
        let watch = Task {
            await store.synchronize()
            watchStopped.fulfill()
        }
        defer { watch.cancel() }
        try await waitForSignal(watchStopped)
        XCTAssertEqual(expiryCount, 1)
        XCTAssertEqual(service.requests, [.watch])
    }

    @MainActor private func nextEventChange(in store: EventStore) -> XCTestExpectation {
        let changed = XCTestExpectation(description: "Calendar events changed")
        withObservationTracking { _ = store.events } onChange: { changed.fulfill() }
        return changed
    }

    @MainActor private func waitForSignal(_ signal: XCTestExpectation) async throws {
        let result = await XCTWaiter.fulfillment(of: [signal], timeout: 5)
        guard result == .completed else { throw SignalTimeout(name: signal.expectationDescription) }
    }

    private struct SignalTimeout: LocalizedError {
        let name: String
        var errorDescription: String? { "Timed out waiting for \(name)." }
    }
}

@MainActor final class EventServiceStub: CalendarEventService {
    enum Request: Equatable {
        case load, save(CalendarEvent, existing: Bool), delete(String), watch
    }

    private(set) var requests: [Request] = []
    var onLoad: @MainActor () async throws -> [CalendarEvent] = { [] }
    var onSave: @MainActor (CalendarEvent) async throws -> Void = { _ in }
    var onWatch: @MainActor (@MainActor () async -> Void) async throws -> Void = { _ in }

    func load() async throws -> [CalendarEvent] {
        requests.append(.load)
        return try await onLoad()
    }

    func save(_ event: CalendarEvent, existing: Bool) async throws {
        requests.append(.save(event, existing: existing))
        try await onSave(event)
    }

    func delete(_ id: String) async throws {
        requests.append(.delete(id))
    }

    func watch(onChange: @MainActor () async -> Void) async throws {
        requests.append(.watch)
        try await onWatch(onChange)
    }
}
