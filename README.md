# Calendar for iPhone and iPad

Open `Calendar.xcodeproj` in Xcode and run the **Calendar** scheme. Requires iOS/iPadOS 17 or later. Run `xcodegen generate` after changing `project.yml` or adding source files.

Select **Continue with Google** to open the same calendar as the web app. The calendar syncs automatically. Use the account menu to sign out.

Create or reuse an **iOS** OAuth client for `dev.calendar.mobile.ios` in the same Google Cloud project as the calendar web client. Set the following in the ignored `Local.xcconfig`. Copy the URL scheme from the iOS client settings in Google Cloud. The shared app is preconfigured for the production web client and services.

```xcconfig
GOOGLE_IOS_CLIENT_ID = YOUR_IOS_CLIENT_ID.apps.googleusercontent.com
GOOGLE_IOS_URL_SCHEME = com.googleusercontent.apps.YOUR_IOS_CLIENT_ID
```

Tap an open slot to create an event, or tap an event to edit it. Touch and hold an event to move it. Swipe horizontally in Day view to navigate. Wider layouts show the 3-day and Week controls.

In the Home Screen widget gallery, select **Calendar**, then **Month & Agenda**. The medium widget shows the current month and up to three events from the next seven days. The app updates the widget when the signed-in calendar syncs.

Debug builds on a physical iPhone or iPad share the widget’s event cache through a device-local Keychain access group. For Release device builds, register the `group.dev.calendar.mobile.ios` App Group and enable it for both bundle IDs (`dev.calendar.mobile.ios` and `dev.calendar.mobile.ios.widget`).

## CI checks

GitHub Actions runs `swiftlint lint --strict --no-cache` and builds the app, model tests and UI tests for a generic iOS Simulator with warnings treated as errors. Install SwiftLint with Homebrew for the same local lint check. Tests are compiled by this job. Run the sign-in gate test on a signed-out simulator. For the calendar interaction tests, sign in to a disposable account and set `CALENDAR_UI_TEST_ACCOUNT_EMAIL` in the test runner’s environment to its email address.

The icon catalog and license are bundled in `assets/icons`, so this repository builds without sibling directories.

Signed-in calendars update automatically through the server’s authenticated event stream. Create, edit, delete, and undo changes propagate across devices on the same account. Reconnect refreshes changes missed while offline. Mobile clients reconnect on foreground; background APNs/FCM notifications and offline writes are not implemented. Server setup requires the notification migration and direct database URL described in [shared backend setup](../shared/BACKEND.md).
