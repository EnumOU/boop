import Foundation
import Testing
@testable import BoopCore

@Suite("BoopTimerEngine")
struct BoopTimerEngineTests {

    @Test("Boop-to-step cycles presets and auto-starts after delay")
    func boopToStepAndAutoStart() {
        var engine = BoopTimerEngine(origin: .appleWatch)
        let t0 = Date(timeIntervalSince1970: 1_000)

        let e1 = engine.boopToStep(now: t0)
        #expect(e1 == .stepPreset(BoopPreset.defaultStepPresets[0]))
        #expect(engine.snapshot.isArming)
        #expect(engine.snapshot.remainingTime(at: t0) == 60)

        // Boop again 0.8s later -> advances to 3m (index 1) and resets 2.0s auto-start
        let t1 = t0.addingTimeInterval(0.8)
        let e2 = engine.boopToStep(now: t1)
        #expect(e2 == .stepPreset(BoopPreset.defaultStepPresets[1]))
        #expect(engine.snapshot.remainingTime(at: t1) == 180)
        #expect(engine.snapshot.armingRemaining(at: t1) == 2.0)

        // Not started yet at 1.9s after t1
        #expect(engine.tick(now: t1.addingTimeInterval(1.9)) == nil)
        #expect(engine.snapshot.isArming)

        // Auto-starts at 2.0s after t1
        let tStart = t1.addingTimeInterval(2.0)
        let startedEvent = engine.tick(now: tStart)
        #expect(startedEvent == .timerStarted(duration: 180, label: "Eggs"))
        #expect(engine.snapshot.isRunning)
        #expect(engine.snapshot.remainingTime(at: tStart) == 180)
    }

    @Test("Boop-to-step wraps around back to first preset")
    func boopToStepWraps() {
        var engine = BoopTimerEngine(origin: .appleWatch)
        let base = Date(timeIntervalSince1970: 5_000)
        let count = engine.settings.stepPresets.count

        for i in 0..<(count + 1) {
            let event = engine.boopToStep(now: base.addingTimeInterval(Double(i) * 0.2))
            let expected = engine.settings.stepPresets[i % count]
            #expect(event == .stepPreset(expected))
        }
    }

    @Test("Pause, resume, double-boop +1m, and cancel transitions")
    func activeTimerControls() {
        var engine = BoopTimerEngine(origin: .iPhone)
        let t0 = Date(timeIntervalSince1970: 10_000)

        engine.startImmediate(duration: 300, label: "Tea", now: t0)
        #expect(engine.snapshot.isRunning)

        // Pause after 45s -> 255s remaining
        let t1 = t0.addingTimeInterval(45)
        #expect(engine.togglePauseResume(now: t1) == .paused)
        #expect(engine.snapshot.isPaused)
        #expect(engine.snapshot.remainingTime(at: t1.addingTimeInterval(20)) == 255)

        // Double-boop while paused adds +60s -> 315s remaining and grows totalDuration
        let t2 = t1.addingTimeInterval(20)
        #expect(engine.addTime(now: t2) == .addedTime(delta: 60, remaining: 315))
        #expect(engine.snapshot.remainingTime(at: t2) == 315)
        #expect(engine.snapshot.progress(at: t2) == 1.0)

        // Resume -> running with 315s remaining
        #expect(engine.togglePauseResume(now: t2) == .resumed)
        #expect(engine.snapshot.isRunning)
        #expect(engine.snapshot.remainingTime(at: t2.addingTimeInterval(15)) == 300)

        // Cancel -> idle
        #expect(engine.cancel(now: t2.addingTimeInterval(16)) == .cancelled)
        #expect(engine.snapshot.isIdle)
    }

    @Test("Expiration enters ringing; snooze restarts for 1m; stop returns to idle")
    func ringingSnoozeAndStop() {
        var engine = BoopTimerEngine(origin: .appleWatch)
        let t0 = Date(timeIntervalSince1970: 20_000)

        engine.startImmediate(duration: 60, label: "Quick", now: t0)
        let tRing = t0.addingTimeInterval(60)
        #expect(engine.tick(now: tRing) == .ringingStarted(label: "Quick"))
        #expect(engine.snapshot.isRinging)

        // Snooze +1m
        let tSnooze = tRing.addingTimeInterval(3)
        #expect(engine.snooze(now: tSnooze) == .snoozed(duration: 60))
        #expect(engine.snapshot.isRunning)
        #expect(engine.snapshot.displayLabel == "Snooze +1m")
        #expect(engine.snapshot.remainingTime(at: tSnooze) == 60)

        // Ring again & stop
        let tRing2 = tSnooze.addingTimeInterval(60)
        #expect(engine.tick(now: tRing2) == .ringingStarted(label: "Snooze +1m"))
        #expect(engine.stopRinging(now: tRing2.addingTimeInterval(2)) == .stopped)
        #expect(engine.snapshot.isIdle)
    }

    @Test("Foreground controls take over at expiry and release on pause, extension, snooze or stop")
    func foregroundAlarmWindow() {
        var phone = BoopTimerEngine(origin: .iPhone)
        let start = Date(timeIntervalSince1970: 22_000)
        phone.startImmediate(duration: 60, label: "Quick", now: start)
        let nearEnd = start.addingTimeInterval(58)
        #expect(!phone.snapshot.needsForegroundAlarm(at: start))
        #expect(phone.snapshot.needsForegroundAlarm(at: nearEnd))
        phone.togglePauseResume(now: nearEnd)
        #expect(!phone.snapshot.needsForegroundAlarm(at: nearEnd))
        phone.togglePauseResume(now: nearEnd)
        phone.addTime(now: nearEnd)
        #expect(!phone.snapshot.needsForegroundAlarm(at: nearEnd))
        let end = start.addingTimeInterval(120)
        phone.tick(now: end)
        #expect(phone.snapshot.needsForegroundAlarm(at: end))
        var snoozed = phone
        snoozed.snooze(now: end)
        #expect(!snoozed.snapshot.needsForegroundAlarm(at: end))
        phone.stopRinging(now: end)
        #expect(!phone.snapshot.needsForegroundAlarm(at: end))
    }

    @Test("An alarm action can arrive before the first tick after suspension")
    func actionBeforeTick() {
        var watch = BoopTimerEngine(origin: .appleWatch)
        let start = Date(timeIntervalSince1970: 24_000)
        watch.startImmediate(duration: 60, label: "Quick", now: start)
        let id = watch.snapshot.timerID
        let end = start.addingTimeInterval(60)
        #expect(watch.stopRinging(now: start) == nil)
        #expect(watch.snooze(now: start) == nil)
        var phone = watch
        #expect(watch.stopRinging(now: end) == .stopped)
        #expect(watch.snapshot.isIdle)
        #expect(phone.snooze(now: end) == .snoozed(duration: 60))
        #expect(phone.snapshot.timerID != id)
        #expect(phone.snapshot.remainingTime(at: end) == 60)
    }

    @Test("A locked-screen action only targets the expired timer that produced it")
    func lockedAlarmAction() {
        var engine = BoopTimerEngine(origin: .iPhone)
        let start = Date(timeIntervalSince1970: 24_500)
        let end = start.addingTimeInterval(60)
        engine.startImmediate(duration: 60, label: "Quick", now: start)
        let id = engine.snapshot.timerID.uuidString
        #expect(!engine.snapshot.acceptsAlarmAction(timerID: id, at: start))
        #expect(engine.snapshot.acceptsAlarmAction(timerID: id, at: end))
        engine.tick(now: end)
        #expect(engine.snapshot.acceptsAlarmAction(timerID: id, at: end))
        #expect(!engine.snapshot.acceptsAlarmAction(timerID: "invalid", at: end))
        engine.snooze(now: end)
        let next = end.addingTimeInterval(engine.settings.snoozeDuration)
        engine.tick(now: next)
        #expect(!engine.snapshot.acceptsAlarmAction(timerID: id, at: next))
        let snoozedID = engine.snapshot.timerID.uuidString
        engine.stopRinging(now: next)
        #expect(!engine.snapshot.acceptsAlarmAction(timerID: snoozedID, at: next))
    }

    @Test("Waking after a companion Stop does not restart the alarm", arguments: [60.0, 61.0])
    func lateWakeAfterStop(stopTime: TimeInterval) {
        var watch = BoopTimerEngine(origin: .appleWatch)
        let start = Date(timeIntervalSince1970: 25_000)
        watch.startImmediate(duration: 60, label: "Quick", now: start)
        var phone = BoopTimerEngine(origin: .iPhone, snapshot: watch.snapshot)
        watch.stopRinging(now: start.addingTimeInterval(stopTime))
        let wake = start.addingTimeInterval(70)
        phone.reconcile(now: wake)
        #expect(watch.applyRemoteSnapshot(phone.snapshot, now: wake) == false)
        #expect(phone.applyRemoteSnapshot(watch.snapshot, now: wake) == true)
        #expect(phone.snapshot.isIdle)
    }

    @Test("Companion sync uses last-write-wins and catches up expired remote timers")
    func companionSyncMerge() {
        var watchEngine = BoopTimerEngine(origin: .appleWatch)
        var phoneEngine = BoopTimerEngine(origin: .iPhone)
        let t0 = Date(timeIntervalSince1970: 30_000)

        // Phone starts a 5m timer
        phoneEngine.startImmediate(duration: 300, label: "Tea", now: t0)
        #expect(watchEngine.applyRemoteSnapshot(phoneEngine.snapshot, now: t0.addingTimeInterval(1)) == true)
        #expect(watchEngine.snapshot.isRunning)
        #expect(watchEngine.snapshot.displayLabel == "Tea")

        // Stale older snapshot is ignored
        let olderIdle = BoopTimerSnapshot.idle(origin: .iPhone, at: t0.addingTimeInterval(-10))
        #expect(watchEngine.applyRemoteSnapshot(olderIdle, now: t0.addingTimeInterval(2)) == false)
        #expect(watchEngine.snapshot.isRunning)

        // Watch pauses at t0 + 10s, syncs back to phone
        watchEngine.togglePauseResume(now: t0.addingTimeInterval(10))
        #expect(phoneEngine.applyRemoteSnapshot(watchEngine.snapshot, now: t0.addingTimeInterval(11)) == true)
        #expect(phoneEngine.snapshot.isPaused)
    }

    @Test("Time formatting uses ceiling seconds and natural spoken phrases")
    func formatting() {
        #expect(BoopTimeFormatter.formatClock(0) == "00:00")
        #expect(BoopTimeFormatter.formatClock(0.2) == "00:01")
        #expect(BoopTimeFormatter.formatClock(60) == "01:00")
        #expect(BoopTimeFormatter.formatClock(3661) == "1:01:01")

        #expect(BoopTimeFormatter.formatShortPreset(45) == "45s")
        #expect(BoopTimeFormatter.formatShortPreset(300) == "5m")
        #expect(BoopTimeFormatter.formatShortPreset(3600) == "1h")
        #expect(BoopTimeFormatter.formatShortPreset(5400) == "1h 30m")

        #expect(BoopTimeFormatter.spokenDuration(60) == "1 minute")
        #expect(BoopTimeFormatter.spokenDuration(300) == "5 minutes")
    }
}

@Suite("Themes")
struct BoopThemeTests {
    @Test("Legacy settings retain their customized timers and launch mode")
    func legacySettings() throws {
        let custom = BoopSettings(autoStartDelay: 3.5, iPhoneIdleMode: .boopToStep)
        let legacy = try JSONEncoder().encode(custom)
        let keys = try #require(JSONSerialization.jsonObject(with: legacy) as? [String: Any])
        #expect(keys["selectedTheme"] == nil)
        #expect(keys["savedModes"] == nil)
        let loaded = try JSONDecoder().decode(BoopSettings.self, from: legacy)
        #expect(loaded.theme == .pop)
        #expect(loaded.iPhoneIdleMode == .boopToStep)
        #expect(loaded.autoStartDelay == 3.5)
    }

    @Test("Theme modes are independent and survive relaunch")
    func remembersModes() throws {
        let suite = "BoopThemeTests.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        var settings = BoopSettings.default
        #expect(settings.theme == .pop)
        #expect(settings.iPhoneIdleMode == .presetGrid)
        settings.iPhoneIdleMode = .boopToStep
        settings.theme = .orbit
        #expect(settings.iPhoneIdleMode == .boopToStep)
        settings.iPhoneIdleMode = .presetGrid
        settings.theme = .paper
        #expect(settings.iPhoneIdleMode == .presetGrid)
        #expect(settings.theme.presetLayout == "Rows")
        BoopSharedStore(suiteName: suite).saveSettings(settings)
        var loaded = BoopSharedStore(suiteName: suite).loadSettings()
        #expect(loaded == settings)
        loaded.theme = .pop
        #expect(loaded.iPhoneIdleMode == .boopToStep)
        loaded.theme = .orbit
        #expect(loaded.iPhoneIdleMode == .presetGrid)
        #expect(loaded.gridPresets == settings.gridPresets)
        #expect(loaded.stepPresets == settings.stepPresets)
    }

    @Test("A watch theme change syncs without touching the active phone timer")
    func remoteTheme() throws {
        let now = Date(timeIntervalSince1970: 1000)
        var phone = BoopTimerEngine(origin: .iPhone)
        var watch = BoopTimerEngine(origin: .appleWatch)
        phone.startImmediate(duration: 120, label: "Lunch", now: now)
        let timer = phone.snapshot
        var settings = watch.settings
        settings.theme = .paper
        watch.updateSettings(settings, now: now)
        let payload = BoopSyncPayload(snapshot: watch.snapshot, settings: watch.settings)
        let message = try #require(payload.toDictionary())
        let restored = try #require(BoopSyncPayload.fromDictionary(message))
        let remote = try #require(restored.settings)
        let accepted = phone.applyRemoteSettings(remote)
        #expect(accepted)
        #expect(phone.settings.theme == .paper)
        let stale = phone.applyRemoteSettings(.default)
        #expect(!stale)
        #expect(phone.snapshot == timer)
    }
}

@Suite("VoicePacks")
struct BoopVoicePackTests {
    @Test("Without recordings each event has a spoken fallback")
    func systemSpeech() {
        let events: [BoopFeedbackEvent] = [
            .stepPreset(BoopPreset.defaultStepPresets[0]), .timerStarted(duration: 60, label: "Tea"),
            .paused, .resumed, .addedTime(delta: 60, remaining: 90), .cancelled,
            .ringingStarted(label: "Tea"), .snoozed(duration: 60), .stopped
        ]
        for event in events {
            #expect(BoopVoiceClips.fallbackPhrase(for: event)?.isEmpty == false)
            for pack in BoopVoicePack.allCases where !BoopVoiceClips.availablePacks.contains(pack) {
                #expect(BoopVoiceClips.candidateClips(for: event, pack: pack) == nil)
            }
        }
    }

    @Test("Bundled packs include previews, default presets, actions and ringing callouts")
    func bundledClipsExist() {
        for pack in BoopVoiceClips.availablePacks {
            #expect(BoopVoiceClips.clipURL(named: "preview", pack: pack) != nil)

            for preset in BoopPreset.defaultStepPresets + BoopPreset.defaultGridPresets {
                let stepClips = BoopVoiceClips.candidateClips(for: .stepPreset(preset), pack: pack)
                #expect(stepClips?.count == 1)

                let startClips = BoopVoiceClips.candidateClips(
                    for: .timerStarted(duration: preset.durationSeconds, label: preset.label),
                    pack: pack
                )
                #expect(startClips?.count == 1)
            }

            for delta: TimeInterval in [30, 60, 120, 300] {
                let clips = BoopVoiceClips.candidateClips(for: .addedTime(delta: delta, remaining: 300), pack: pack)
                #expect(clips?.count == 1)
            }

            for snooze: TimeInterval in [60, 120, 300] {
                let clips = BoopVoiceClips.candidateClips(for: .snoozed(duration: snooze), pack: pack)
                #expect(clips?.count == 1)
            }

            for event: BoopFeedbackEvent in [.paused, .resumed, .cancelled, .stopped, .ringingStarted(label: "Tea")] {
                let clips = BoopVoiceClips.candidateClips(for: event, pack: pack)
                #expect((clips?.count ?? 0) >= 2)
            }
        }
    }

    @Test("Custom unbundled durations fall back to spoken phrase while intermediate durations use generic start")
    func customDurationFallback() {
        let sevenMin = BoopPreset(durationSeconds: 420, label: "Custom")
        #expect(BoopVoiceClips.fallbackPhrase(for: .stepPreset(sevenMin)) == "7 minutes")
        for pack in BoopVoiceClips.availablePacks {
            #expect(BoopVoiceClips.candidateClips(for: .stepPreset(sevenMin), pack: pack) == ["dur_7m"])
            #expect(
                BoopVoiceClips.candidateClips(for: .timerStarted(duration: 420, label: "Custom"), pack: pack)
                    == ["started_generic"]
            )
        }

        let seventeenMin = BoopPreset(durationSeconds: 1020, label: "Bread")
        #expect(BoopVoiceClips.candidateClips(for: .stepPreset(seventeenMin), pack: .butler) == nil)
        #expect(BoopVoiceClips.fallbackPhrase(for: .stepPreset(seventeenMin)) == "17 minutes")
        #expect(
            BoopVoiceClips.candidateClips(for: .timerStarted(duration: 1020, label: "Bread"), pack: .butler) == nil
        )
        #expect(
            BoopVoiceClips.fallbackPhrase(for: .timerStarted(duration: 1020, label: "Bread")) == "Started 17 minutes"
        )
    }

    @Test("Legacy settings default to playful voice and voice selection syncs via payload")
    func voicePackPersistenceAndSync() throws {
        let legacyData = try JSONEncoder().encode(BoopSettings.default)
        let decoded = try JSONDecoder().decode(BoopSettings.self, from: legacyData)
        #expect(decoded.voicePack == .playful)

        var settings = BoopSettings.default
        settings.voicePack = .butler
        let payload = BoopSyncPayload(snapshot: .idle(origin: .appleWatch), settings: settings)
        let dict = try #require(payload.toDictionary())
        let restored = try #require(BoopSyncPayload.fromDictionary(dict))
        #expect(restored.settings?.voicePack == .butler)
    }
}
