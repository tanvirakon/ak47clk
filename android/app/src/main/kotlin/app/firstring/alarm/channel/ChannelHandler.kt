package app.firstring.alarm.channel

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * One feature area of the `app.firstring.alarm/alarm` channel. MainActivity asks each handler in turn;
 * the first that knows the method answers. Adding a feature = a new case in the right handler
 * (or a new handler) + a typed method in lib/platform/native_api.dart.
 */
interface ChannelHandler {
    /** Returns false if this handler doesn't know [call].method. */
    fun handle(call: MethodCall, result: MethodChannel.Result): Boolean
}

/** Required Int argument (throws if missing, which the channel turns into a Dart error). */
internal fun MethodCall.int(key: String): Int = argument<Int>(key)!!

internal fun MethodCall.long(key: String): Long = (argument<Number>(key) ?: 0).toLong()
