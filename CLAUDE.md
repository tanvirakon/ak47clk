# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Android alarm clock (alarms, interval alarms, timer, stopwatch) built with Flutter UI + native Kotlin. Only Android is a real target; the other platform folders are Flutter scaffolding. Must work on **Android 5 (API 21) → 15** — every new platform API call needs a `Build.VERSION.SDK_INT` guard (see `missingPermissions()` in `MainActivity.kt` for the pattern).

## Commands

```bash
flutter pub get
flutter run                      # or --release
flutter build apk --debug        # then: adb install -r build/app/outputs/flutter-apk/app-debug.apk
flutter analyze                  # lints: flutter_lints via analysis_options.yaml
flutter test                     # Dart tests in test/ (models, NativeApi with mocked channel, stats engine, smoke)
flutter test test/widget_test.dart --plain-name "App starts with the tab bar"
cd android; ./gradlew :app:testDebugUnitTest   # JUnit: scheduling math (android/app/src/test)
```

Kotlin changes need a full rebuild/reinstall — hot reload only applies Dart. Release builds use R8 minify + resource shrinking (`android/app/proguard-rules.pro`), signed with the debug key.

## Architecture

**Native owns all state that must survive the app being closed.** Alarms, timer, stopwatch, snoozes, ringtone, and button prefs are stored and scheduled in Kotlin (SharedPreferences/JSON). Dart is a UI layer that reads/writes through one MethodChannel; it never schedules anything itself. Only theme/accent settings live in Dart (`shared_preferences` + `provider` in `theme_provider.dart`).

- **Channel** `com.example.ak47clk/alarm`. Dart: `lib/platform/native_api.dart` (`NativeApi`) is the **only** place that touches the channel. It has typed methods plus native→Dart events as `ValueNotifier`s (`clockChanged`, `statsChanged`, `openTab`). Pages never create a `MethodChannel`.
  - Kotlin: `MainActivity` chains the `ChannelHandler`s in the `channel/` package: `AlarmChannel` (alarms, test alarm, ring log), `ClockChannel` (timer, stopwatch, tick), `SettingsChannel` (ringtone/video/image pickers, buttons, `resetSettings`; also gets `onActivityResult`), `PermissionChannel`.
  - Adding a feature: a case in the right handler (business logic goes in a store, not the handler) + a typed method in `NativeApi`.
- **Dart layout**: `lib/models/` (`AlarmGroup`, `Alarm`), `lib/alarm/` (page, card, editor sheet + `AlarmDraft`, permission banner, FAB), and the other tabs as single files in `lib/`. The interval editor's `IntervalStepper` lives in `lib/alarm/interval_widgets.dart`. Shared styles: `accentOf` / `dimOf` / `softSurfaceOf` / `capsLabel` in `clock_widgets.dart` (don't inline `isDark ? …`). Fire-and-forget futures are wrapped in `unawaited(...)` (lint).
- **Alarm model** (`AlarmStore.kt`; every load→change→save operation is `@Synchronized`, so keep new ones that way): a *Group* (single alarm, or interval series from→to every N min, with `days` bitmask, `enabled`, `skipUntil`) containing *Alarms*, each with a unique id ≥ 100_000. The alarm id is the `PendingIntent` request code, so rescheduling with the same id replaces the old trigger. Snoozes use request code `-alarmId`. Reserved ids: `TIMER_ID = 99_000`, `TEST_ID = 98_500` (check with `AlarmScheduler.isUserAlarm(id)`; ring text via `ringLabel`); legacy alarms used `hour*100+minute` (migration in `AlarmStore.migrateIfNeeded`). Don't collide with these ranges.
- **Scheduling** (`AlarmScheduler.kt`): `setAlarmClock` when exact alarms are allowed, else `setAndAllowWhileIdle`. Repeat days apply to the day an interval run *starts* (an 11 PM–1 AM Friday run rings 1 AM Saturday). `rescheduleAll` restores alarms, snoozes, timer and stopwatch — called from `BootReceiver` (boot, app update, time/timezone change).
- **Background work**: use `Io.kt` (`Io.run`, `Io.run(work) { onMain }`, `Io.async(receiver)` = goAsync) — never raw `Thread {}`. Receivers do disk I/O through `Io.async`.
- **Ring path**: `AlarmReceiver` (starts the service first, then store/log bookkeeping via `Io.async`) → `AlarmService` (always calls `startForeground` first in `onStartCommand`; a new ring replaces the current one; `requestStop(alarmId)` only stops if that alarm is still the one ringing; use `ServiceCompat` for API 21 safety) (foreground service: tone/vibration/notification, full-screen intent) → `AlarmActivity` (native, non-Flutter ring screen over the lock screen; swipe up = off, drag down = snooze; optional looping video with 4 s fallback to tone (and if its picture never renders in 3 s, e.g. AV1 with only a software decoder, the normal look is shown while the video's sound keeps playing; at pick time `RingtoneStore.checkVideo` sends every non-H.264 video through `VideoConverter` (Media3 Transformer, software decoders first → H.264/AAC MP4, ≤720p short side; progress via the `videoProgress` event) and rejects formats with no decoder. Don't trust the decoder list: a listed hardware VP9 decoder (MediaTek) failed on real files); optional background image from `RingtoneStore.imageFile`, used only in tone mode — a video overrides it; hardware button actions from `ButtonPrefs`). Tone + vibration come from `RingPlayer` (the service plays them; the activity only does if the service isn't running). Timer expiry and the Settings "Test alarm" go through the same path using the reserved ids.
- **Stopping a ring from outside the ring screen** (`Ringing.kt`): the ring screen is hidden from Recents, so there must always be another way to stop it. The ringing notification opens the screen on tap and has a "Turn off" button (handled in `ClockActionReceiver`). The Alarm tab shows `RingingBanner` (`getRinging`/`stopRinging`, refreshed by the `ringChanged` event). Turning a group off or deleting it in the app also stops its active ring. All of these = OFF for this ring only (logged). The power-button action only counts while the ring screen is in front (a screen timeout in the background must not snooze / turn off).
- **Timer/stopwatch notifications**: `ClockNotif.kt` builds them, `ClockActionReceiver.kt` handles their buttons, then calls `MainActivity.notifyClockChanged()` so the Flutter UI reloads.
- **Permissions**: no popups on launch; `missingPermissions` returns keys shown as tappable banners on the Alarm page, `openPermission(key)` opens the right settings screen. MIUI lock-screen permission handling is in `MiuiPermissions.kt`.

- **Stats** (4th tab): `RingLog.kt` appends one JSON line per `ring` / `snooze` / `off` to `filesDir/ring_log.jsonl` (timer/test never logged), keyed by group id + `run` (start of that run/morning). Hooks live in `AlarmReceiver` and `AlarmActivity`. Dart reads it via `getRingLog` and `lib/stats/stats_engine.dart` (pure, unit-tested) builds sessions → days → score/XP/streak/badges. "Slept through" = single alarm snoozed, or interval run that snoozed / had a later alarm ring. A series counts as woken on the first ring only if you turn the group off in the app before its next alarm (by design: no stop-series control on the ring screen). No negative/"shame" badges.
  - Streak = clean days in a row (days without alarms skipped). **Grace day**: one non-clean day per 7 days doesn't break a running streak (`Stats._walk`).
  - **Good-morning screen**: after OFF, `AlarmActivity.showGreetingThenFinish` shows a ~2.6 s greeting with an always-positive line and a bottom stats row (ALARM = run start, UP AT, STREAK only when this morning keeps it; no snooze counts). Native can't run the stats engine, so Dart's `loadStats()` (Stats tab + `HomeShell` start/resume) pushes `{today, tomorrow: streak if that day ends clean}` via `setStreakCache` → `RingLog.streakIfCleanToday`. Missing/stale cache = no streak number shown.

`minSdk` is pinned to 21 in `android/app/build.gradle.kts` (don't switch back to `flutter.minSdkVersion`; newer Flutter raises it).

## Future ideas (not built yet)

- Google login + cloud sync (e.g. Firebase) for the stats history; for now history stays on the phone and moves via Android Auto Backup.
- Leaderboards / friend challenges built on the same session → day → score model.
- Direct boot: alarms after an overnight reboot only ring after first unlock (needs device-protected storage + `LOCKED_BOOT_COMPLETED`).
