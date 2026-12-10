package app.firstring.alarm.channel

import android.content.Context
import app.firstring.alarm.AlarmActivity
import app.firstring.alarm.AlarmPrefs
import app.firstring.alarm.AlarmScheduler
import app.firstring.alarm.AlarmStore
import app.firstring.alarm.Io
import app.firstring.alarm.RingLog
import app.firstring.alarm.Ringing
import app.firstring.alarm.Upcoming
import app.firstring.alarm.WakeCheck
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Alarms, test alarm, ring log, alarm defaults. Dart side: NativeApi (lib/platform/native_api.dart). */
class AlarmChannel(private val c: Context) : ChannelHandler {
    override fun handle(call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            "getGroups" -> result.success(AlarmStore.toJsonString(c, AlarmStore.load(c)))

            "cancelSnooze" -> {
                AlarmStore.cancelSnoozes(c, call.int("groupId"))
                result.success(true)
            }

            "createGroup" -> {
                val g = AlarmStore.createGroup(
                    c,
                    call.int("fromHour"), call.int("fromMinute"),
                    call.int("toHour"), call.int("toMinute"),
                    call.int("interval"),
                    call.argument<Int>("days") ?: 0,
                    call.argument<String>("label"),
                    opts(call),
                )
                g.alarms.forEach { AlarmScheduler.schedule(c, g, it) }
                Upcoming.refresh(c, g.id)
                result.success(g.alarms.size)
            }

            "updateGroup" -> {
                val r = AlarmStore.updateGroup(
                    c, call.int("groupId"),
                    call.int("fromHour"), call.int("fromMinute"),
                    call.int("toHour"), call.int("toMinute"),
                    call.int("interval"),
                    call.argument<Int>("days") ?: 0,
                    call.argument<String>("label"),
                    opts(call),
                )
                if (r != null) {
                    val (old, g) = r
                    old.forEach { AlarmScheduler.cancel(c, it); AlarmScheduler.cancelSnooze(c, it.id); WakeCheck.cancel(c, it.id) }
                    g.alarms.forEach { AlarmScheduler.schedule(c, g, it) }
                    Upcoming.refresh(c, g.id)
                }
                result.success(r?.second?.alarms?.size ?: 0)
            }

            "createSingle" -> {
                val g = AlarmStore.createSingle(
                    c, call.int("hour"), call.int("minute"),
                    call.argument<String>("label"), call.argument<Int>("days") ?: 0,
                    opts(call),
                )
                g.alarms.forEach { AlarmScheduler.schedule(c, g, it) }
                Upcoming.refresh(c, g.id)
                result.success(g.id)
            }

            "updateSingle" -> {
                val g = AlarmStore.updateSingle(
                    c, call.int("groupId"), call.int("hour"), call.int("minute"),
                    call.argument<String>("label"), call.argument<Int>("days") ?: 0,
                    if (call.hasArgument("opts")) opts(call) else null,
                )
                // Same id = same PendingIntent, so this replaces the old trigger time.
                g?.alarms?.forEach { AlarmScheduler.schedule(c, g, it); AlarmScheduler.cancelSnooze(c, it.id) }
                g?.let { Upcoming.refresh(c, it.id) }
                result.success(g != null)
            }

            "createNap" -> {
                val d = AlarmPrefs.get(c)
                val g = AlarmStore.createNap(
                    c, call.int("minutes").coerceIn(1, 180),
                    AlarmStore.Opts(snoozeMin = d.snoozeMin, maxSnoozes = d.maxSnoozes, fadeInSec = d.fadeInSec, volume = d.volume),
                )
                g.alarms.forEach { AlarmScheduler.schedule(c, g, it) }
                result.success(g.id)
            }

            "setGroupEnabled" -> {
                val enabled = call.argument<Boolean>("enabled")!!
                val groupId = call.int("groupId")
                // Off in the app = stop it now too, including a ring that's going on (the app is where a series is stopped).
                if (!enabled) Ringing.stopIfInGroup(c, groupId)
                AlarmStore.setEnabled(c, groupId, enabled)
                Upcoming.refresh(c, groupId)
                result.success(true)
            }

            // "Alarm ringing" banner in the app.
            "getRinging" -> result.success(Ringing.infoJson(c))

            // false = it has wake-up tasks: the ring screen was opened instead.
            "stopRinging" -> result.success(Ringing.stop(c))

            "skipNext" -> {
                val ok = AlarmStore.skipNext(c, call.int("groupId"))
                Upcoming.refresh(c, call.int("groupId"))
                result.success(ok)
            }

            "pauseAll" -> {
                val until = (call.argument<Number>("until") ?: 0).toLong()
                AlarmStore.pauseAll(c, until).forEach { g ->
                    g.alarms.forEach { AlarmScheduler.schedule(c, g, it); AlarmScheduler.cancelSnooze(c, it.id) }
                    Upcoming.refresh(c, g.id)
                }
                result.success(true)
            }

            "resumeAll" -> {
                AlarmStore.resumeAll(c).forEach { g ->
                    g.alarms.forEach { AlarmScheduler.schedule(c, g, it) }
                    Upcoming.refresh(c, g.id)
                }
                result.success(true)
            }

            "deleteGroup" -> {
                val groupId = call.int("groupId")
                Ringing.stopIfInGroup(c, groupId) // before deleting: needs the group to match
                AlarmStore.load(c).find { it.id == groupId }?.alarms?.forEach { WakeCheck.cancel(c, it.id) }
                AlarmStore.deleteGroup(c, groupId)
                Upcoming.clear(c, groupId)
                result.success(true)
            }

            "deleteAlarm" -> {
                val alarmId = call.int("alarmId")
                val groupId = AlarmStore.findByAlarmId(c, alarmId)?.id
                Ringing.stopIfAlarm(c, alarmId)
                WakeCheck.cancel(c, alarmId)
                AlarmStore.deleteAlarm(c, alarmId)
                groupId?.let { Upcoming.refresh(c, it) }
                result.success(true)
            }

            "testAlarm" -> {
                AlarmScheduler.scheduleTest(c, call.argument<Int>("seconds") ?: 5)
                result.success(true)
            }

            // Editor "Try it": the wake-up tasks on the real ring screen, silently.
            "previewBarriers" -> {
                c.startActivity(AlarmActivity.previewIntent(c, call.argument<String>("barriers") ?: "[]"))
                result.success(true)
            }

            "getAlarmDefaults" -> result.success(AlarmPrefs.toJson(AlarmPrefs.get(c)))
            "setAlarmDefaults" -> {
                val before = AlarmPrefs.get(c).upcomingMin
                AlarmPrefs.set(c, call.argument<String>("json") ?: "{}")
                if (AlarmPrefs.get(c).upcomingMin != before) Io.run { Upcoming.refreshAll(c) }
                result.success(true)
            }

            "getRingLog" -> {
                // File read + JSON off the main thread; reply on it.
                val since = (call.argument<Number>("since") ?: 0).toLong()
                Io.run({ RingLog.readJson(c, since) }) { r -> result.success(r.getOrDefault("[]")) }
            }

            else -> return false
        }
        return true
    }

    /** Per-alarm options sent by the editor as a JSON string ("opts"); missing = defaults. */
    private fun opts(call: MethodCall) = AlarmStore.Opts.parse(call.argument<String>("opts"))
}
