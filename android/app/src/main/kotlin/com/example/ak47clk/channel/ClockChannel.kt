package com.example.ak47clk.channel

import android.content.Context
import com.example.ak47clk.StopwatchStore
import com.example.ak47clk.TickSound
import com.example.ak47clk.TimerStore
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Countdown timer, stopwatch, wheel tick sound. */
class ClockChannel(private val c: Context) : ChannelHandler {
    override fun handle(call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            "getTimer" -> result.success(TimerStore.getJson(c))
            "setTimer" -> {
                TimerStore.set(c, call.long("end"), call.long("left"), call.long("total"))
                result.success(true)
            }

            "getStopwatch" -> result.success(StopwatchStore.getJson(c))
            "setStopwatch" -> {
                val laps = (call.argument<List<Number>>("laps") ?: emptyList()).map { it.toLong() }
                StopwatchStore.set(c, StopwatchStore.State(
                    call.argument<Boolean>("running") ?: false, call.long("start"), call.long("acc"), laps))
                result.success(true)
            }

            "wheelTick" -> { TickSound.play(); result.success(null) }

            else -> return false
        }
        return true
    }
}
