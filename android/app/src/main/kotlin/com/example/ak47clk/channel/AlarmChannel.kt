package com.example.ak47clk.channel

import android.content.Context
import com.example.ak47clk.AlarmScheduler
import com.example.ak47clk.AlarmStore
import com.example.ak47clk.Io
import com.example.ak47clk.RingLog
import com.example.ak47clk.Ringing
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Alarms, test alarm and the stats ring log. Dart side: NativeApi (lib/platform/native_api.dart). */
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
                )
                g.alarms.forEach { AlarmScheduler.schedule(c, g, it) }
                result.success(g.alarms.size)
            }

            "createSingle" -> {
                val g = AlarmStore.createSingle(
                    c, call.int("hour"), call.int("minute"),
                    call.argument<String>("label"), call.argument<Int>("days") ?: 0,
                )
                g.alarms.forEach { AlarmScheduler.schedule(c, g, it) }
                result.success(g.id)
            }

            "updateSingle" -> {
                val g = AlarmStore.updateSingle(
                    c, call.int("groupId"), call.int("hour"), call.int("minute"),
                    call.argument<String>("label"), call.argument<Int>("days") ?: 0,
                )
                // Same id = same PendingIntent, so this replaces the old trigger time.
                g?.alarms?.forEach { AlarmScheduler.schedule(c, g, it); AlarmScheduler.cancelSnooze(c, it.id) }
                result.success(g != null)
            }

            "setGroupEnabled" -> {
                val enabled = call.argument<Boolean>("enabled")!!
                // Off in the app = stop it now too, including a ring that's going on (the app is where a series is stopped).
                if (!enabled) Ringing.stopIfInGroup(c, call.int("groupId"))
                AlarmStore.setEnabled(c, call.int("groupId"), enabled)
                result.success(true)
            }

            // "Alarm ringing" banner in the app.
            "getRinging" -> result.success(Ringing.infoJson(c))

            "stopRinging" -> {
                Ringing.stop(c)
                result.success(true)
            }

            "skipNext" -> result.success(AlarmStore.skipNext(c, call.int("groupId")))

            "deleteGroup" -> {
                Ringing.stopIfInGroup(c, call.int("groupId")) // before deleting: needs the group to match
                AlarmStore.deleteGroup(c, call.int("groupId"))
                result.success(true)
            }

            "deleteAlarm" -> {
                Ringing.stopIfAlarm(c, call.int("alarmId"))
                AlarmStore.deleteAlarm(c, call.int("alarmId"))
                result.success(true)
            }

            "testAlarm" -> {
                AlarmScheduler.scheduleTest(c, call.argument<Int>("seconds") ?: 10)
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
}
