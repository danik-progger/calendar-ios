protocol CalendarEventService: Sendable {
    func load() async throws -> [CalendarEvent]
    func save(_ event: CalendarEvent, existing: Bool) async throws
    func delete(_ id: String) async throws
    func watch(onChange: @MainActor () async -> Void) async throws
}
