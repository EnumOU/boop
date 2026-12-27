<img src="Boop/Assets.xcassets/AppIcon.appiconset/Boop.png" width="80" height="80" alt="">

# Boop

Boop is a timer you can start with the tip of your nose. Use it on iPhone or Apple Watch when your hands are full, wet or covered in flour.

On iPhone, tap a preset to start it immediately. On Apple Watch, tap anywhere to cycle through durations. Stop tapping and the countdown starts after two seconds. The watch works on its own and syncs with a paired iPhone.

| While the timer runs | What happens |
|---|---|
| Tap once | Pause or resume |
| Tap twice | Add a minute by default |
| Hold for 1.2 seconds | Cancel |

When the timer rings with Boop open, tap anywhere in the large red area to **Stop** or the yellow area to **Snooze**.

With alarm access enabled, iPhone uses the system alarm while the screen is locked. Tap the red **Boop to Stop** button once to silence it without opening Boop. The system Stop control also works. To snooze, open Boop while the timer is ringing. If alarm access is off, expand the timer notification for Stop and Snooze.

Apple Watch can also receive the iPhone system alarm. Its layout is controlled by watchOS. Boop’s own expanded Watch notification has the large red and yellow controls when the Watch is unlocked.

You can adjust the presets, timing, voice feedback and appearance in Settings. On the watch, hold the idle screen to change the theme.

## Help and feedback

[Get help](https://enum.ee/support.html?app=boop) · [Send feedback privately](https://enum.ee/feedback.html?app=boop) · [Support our work](https://enum.ee/contribute.html)

You can also send feedback in Settings. Leave out passwords, recovery phrases and other sensitive information.

## Run locally

Open [Boop.xcodeproj](Boop.xcodeproj) in Xcode 26 or newer. Install the iOS and watchOS SDKs. Choose the **Boop** scheme and an iPhone simulator running iOS 26 or newer. For the watch, choose **BoopWatch** and a watchOS 26 or newer simulator.

The project has no external package dependencies. Spoken feedback uses the system voice when optional recordings are absent. Simulator builds share settings with the widgets through an App Group.

For physical devices, select your own development team and set the project-level `BOOP_APP_ID` to a unique reverse-domain identifier. The watch and widget identifiers derive from it. Device builds use local settings by default. To share data with widgets, enable App Groups on all four targets, register `group.<your-app-id>.shared` and set `BOOP_USE_GROUP` to `YES`.

## Test

Run the shared timer, synchronization and speech tests on a Mac.

```sh
swift test --package-path Packages/BoopCore
```

To test the alarm buttons, run the app in Xcode with normal simulator signing and allow alarms. Start **Quick**, lock the simulator, then tap **Boop to Stop** when it rings. The phone should stay locked. Reopen Boop and check that it shows the idle screen.

The unsigned builds below check compilation only.

```sh
xcodebuild -project Boop.xcodeproj -scheme Boop \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Boop.xcodeproj -scheme BoopWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## Explore the code

- [BoopCore](Packages/BoopCore) contains the timer engine, presets, persistence and shared SwiftUI views.
- [Boop](Boop) and [BoopWatch](BoopWatch) connect the engine to each device's alarms, haptics, speech and connectivity.
- [BoopWidgets](BoopWidgets) and [BoopWatchWidgets](BoopWatchWidgets) provide the widgets, Live Activity and complications.

For a bug report, include the device, OS version and steps to reproduce it. Please remove personal information from screenshots and logs. For a behavior change, add a focused test when possible.

## License

The source code is available under the [MIT License](LICENSE). The app icons, illustrations and branding have [separate terms](ARTWORK.md).
