# Calendar for iPhone and iPad architecture

`Calendar` is the SwiftUI app target. It depends on GoogleSignIn. The `CalendarModelTests` and `CalendarTests` targets depend on the app and cover model behavior and UI flows, respectively. `project.yml` defines all three targets.

`CalendarApp` owns `CalendarAccount` and starts the signed-in event stream while the scene is active. `CalendarAccount` handles sign-in, Keychain token storage and session expiry. It creates an `EventStore` for each session. `CalendarHome`, the board and the editor present events and route edits to the store.

`EventStore` owns observable state and coordinates optimistic saves, write ordering, rollback, deferred refresh and undo on the main actor. It requires a `CalendarEventService`. `CalendarAPI` implements that interface using async `URLSession` and converts server payloads through `RemoteEvent`. The account uses the concrete `CalendarAPI` for session operations and checks the token before acting on expiry.

`CalendarSynchronizationTests` supplies an event service adapter that holds requests and emits stream invalidations on demand. This lets tests verify the order of requests and the visible event state through the same `EventStore` methods the app uses.
