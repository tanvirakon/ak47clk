package app.firstring.alarm.channel

import android.content.Context
import app.firstring.alarm.Bedtime
import app.firstring.alarm.Intentions
import app.firstring.alarm.Io
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Today's plan (morning intention) and bedtime reminders. Dart side: NativeApi. */
class PlannerChannel(private val c: Context) : ChannelHandler {
    override fun handle(call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            // Days on/after "since" (yyyy-MM-dd) -> {day: {main, extras, status, carried}}
            "getIntentions" -> {
                val since = call.argument<String>("since") ?: Intentions.dayKey()
                Io.run({ Intentions.json(c, since) }) { r -> result.success(r.getOrDefault("{}")) }
            }

            "savePlan" -> {
                Intentions.savePlan(
                    c, call.argument<String>("main") ?: "", call.argument<List<String>>("extras") ?: emptyList(),
                    call.argument<String>("day") ?: Intentions.dayKey(),
                )
                result.success(true)
            }

            "setPlanDone" -> {
                Intentions.setDone(c, call.argument<String>("day") ?: Intentions.dayKey(), call.int("index"),
                    call.argument<Boolean>("done") ?: true)
                result.success(true)
            }

            "skipPlan" -> { Intentions.skip(c, call.argument<String>("day") ?: Intentions.dayKey()); result.success(true) }
            "carryPlan" -> { Intentions.carryOver(c, call.argument<String>("day") ?: Intentions.dayKey()); result.success(true) }
            "clearPlan" -> { Intentions.clear(c, call.argument<String>("day") ?: Intentions.dayKey()); result.success(true) }

            "getIntentionSettings" -> result.success(Intentions.settingsJson(c))
            "setIntentionSettings" -> {
                Intentions.setSettings(c, call.argument<String>("json") ?: "{}")
                result.success(true)
            }

            "getBedtime" -> result.success(Bedtime.json(c))
            "setBedtime" -> {
                Bedtime.set(c, call.argument<String>("json") ?: "{}")
                result.success(true)
            }

            else -> return false
        }
        return true
    }
}
