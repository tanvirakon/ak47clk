package app.firstring.alarm

/**
 * Every PendingIntent request code and notification id the app uses, in one place, so new features
 * can't collide with old ones (RequestCodesTest checks the ranges don't overlap).
 *
 * Request codes (AlarmReceiver / ReminderReceiver broadcasts):
 *   legacy alarms        hour*100+minute       0 .. 2_359      (migration only)
 *   intention / bedtime  97_000 ..             97_000 .. 97_049 (+ open-app taps)
 *   open tab (timer...)  OPEN_TAB + tab code   97_050 .. 97_099
 *   test alarm           TEST                  98_500
 *   timer                TIMER                 99_000 .. 99_099
 *   alarm                alarm id              100_000 .. MAX_ID
 *   snooze               -alarm id             -MAX_ID .. -100_000
 *   upcoming notice      UPCOMING + group id   500_000_000 + ids
 *   wake-up check        WAKE_CHECK + alarm id 1_000_000_000 + ids
 *   wake-check timeout   WAKE_TIMEOUT + id     1_500_000_000 + ids
 */
object RequestCodes {
    const val TEST = 98_500
    const val TIMER = 99_000
    const val TIMER_LAST = 99_099
    const val FIRST_ID = 100_000

    /** Alarm and group ids come from one counter starting at [FIRST_ID]; they must stay below this. */
    const val MAX_ID = 499_999_999

    const val INTENTION_MIDDAY = 97_000
    const val INTENTION_NIGHT = 97_001
    const val INTENTION_LATER = 97_002
    const val BEDTIME_WIND_DOWN = 97_010
    const val BEDTIME = 97_011
    /** Timer / stopwatch notification "open the app on tab N" (activity PendingIntents): + tab code (≤ 49). */
    const val OPEN_TAB = 97_050
    const val FIXED_LAST = 97_099

    private const val UPCOMING = 500_000_000
    private const val WAKE_CHECK = 1_000_000_000
    private const val WAKE_TIMEOUT = 1_500_000_000

    fun snooze(alarmId: Int) = -alarmId
    fun upcoming(groupId: Int) = UPCOMING + groupId
    fun wakeCheck(alarmId: Int) = WAKE_CHECK + alarmId
    fun wakeTimeout(alarmId: Int) = WAKE_TIMEOUT + alarmId
}

/** Notification ids. Small fixed ones for single notifications; upcoming notices use the group id (>= 100_000). */
object NotifIds {
    const val RINGING = 1 // AlarmService + the ring screen's quiet replacement
    const val TIMER = 47 // ClockNotif
    const val STOPWATCH = 48 // ClockNotif
    const val MISSED = 60
    const val WAKE_CHECK = 61
    const val INTENTION = 62
    const val BEDTIME = 63

    fun upcoming(groupId: Int) = groupId
}
