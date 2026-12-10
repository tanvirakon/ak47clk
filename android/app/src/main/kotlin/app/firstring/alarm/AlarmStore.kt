package app.firstring.alarm

import android.content.Context
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject

/**
 * Single source of truth for all alarms (native side, JSON in SharedPreferences).
 *
 * Every alarm has its own unique [Alarm.id] which is also its AlarmManager request code,
 * so two groups can contain the same time without clashing.
 *
 * Every load -> change -> save operation is @Synchronized, so a ring (AlarmReceiver) and an edit
 * from the app can never overwrite each other, even if one of them moves off the main thread.
 */
object AlarmStore {
    private const val PREFS = "alarm_store"
    private const val KEY_GROUPS = "groups"
    private const val KEY_NEXT_ID = "next_id"
    private const val KEY_MIGRATED = "migrated_v1"
    private const val TAG = "AlarmStore"

    /** IDs start high so they never collide with the old hour*100+minute request codes (max 2359). */
    private const val FIRST_ID = RequestCodes.FIRST_ID

    data class Alarm(val id: Int, val hour: Int, val minute: Int)

    /**
     * Per-alarm ring options. Saved with the group; missing keys (alarms saved before options existed)
     * fall back to these defaults, which match how the app behaved before.
     */
    data class Opts(
        /** Ringtone uri; null = the default tone from Settings. */
        val tone: String? = null,
        /** Loud mode: alarm volume 1..100 % while ringing (restored after); null = phone's alarm volume. */
        val volume: Int? = null,
        /** Seconds for the tone to rise from quiet to full (0 = full at once). */
        val fadeInSec: Int = 0,
        /** null = vibration setting from Settings. */
        val vibrate: Boolean? = null,
        /** Snooze length in minutes; 0 = no snooze. */
        val snoozeMin: Int = 10,
        /** Snoozes allowed per run; 0 = unlimited. */
        val maxSnoozes: Int = 0,
        /** Tasks to finish before OFF (morning alarms). */
        val barriers: List<Barrier> = emptyList(),
        /** "Still up?" check this many minutes after OFF; 0 = off. */
        val wakeCheckMin: Int = 0,
        /** Good-morning screen asks for today's plan. */
        val askIntention: Boolean = false,
        /** Once alarm that removes itself after ringing (naps). */
        val deleteAfterRing: Boolean = false,
    ) {
        fun toJson(): JSONObject = JSONObject().apply {
            tone?.let { put("tone", it) }
            volume?.let { put("volume", it) }
            put("fadeInSec", fadeInSec)
            vibrate?.let { put("vibrate", it) }
            put("snoozeMin", snoozeMin)
            put("maxSnoozes", maxSnoozes)
            if (barriers.isNotEmpty()) put("barriers", JSONArray().apply {
                barriers.forEach { b ->
                    put(JSONObject().put("type", b.type).put("count", b.count).apply { b.phrase?.let { put("phrase", it) } })
                }
            })
            put("wakeCheckMin", wakeCheckMin)
            if (askIntention) put("askIntention", true)
            if (deleteAfterRing) put("deleteAfterRing", true)
        }

        companion object {
            /** Parses options from Dart / storage; unknown or broken values fall back to defaults. */
            fun fromJson(o: JSONObject?): Opts {
                if (o == null) return Opts()
                val d = Opts()
                val barriers = mutableListOf<Barrier>()
                o.optJSONArray("barriers")?.let { arr ->
                    for (i in 0 until minOf(arr.length(), 4)) {
                        val b = arr.optJSONObject(i) ?: continue
                        when (val type = b.optString("type")) {
                            Barrier.MATH -> barriers.add(Barrier(type, count = b.optInt("count", 3).coerceIn(1, 5)))
                            Barrier.TYPE -> barriers.add(
                                Barrier(type, phrase = b.optString("phrase", "").trim().take(120).ifEmpty { null })
                            )
                        }
                    }
                }
                return Opts(
                    tone = o.optString("tone", "").ifEmpty { null },
                    volume = if (o.has("volume") && !o.isNull("volume")) o.getInt("volume").coerceIn(1, 100) else null,
                    fadeInSec = o.optInt("fadeInSec", d.fadeInSec).coerceIn(0, 600),
                    vibrate = if (o.has("vibrate") && !o.isNull("vibrate")) o.getBoolean("vibrate") else null,
                    snoozeMin = o.optInt("snoozeMin", d.snoozeMin).coerceIn(0, 60),
                    maxSnoozes = o.optInt("maxSnoozes", d.maxSnoozes).coerceIn(0, 10),
                    barriers = barriers,
                    wakeCheckMin = o.optInt("wakeCheckMin", 0).coerceIn(0, 30),
                    askIntention = o.optBoolean("askIntention", false),
                    deleteAfterRing = o.optBoolean("deleteAfterRing", false),
                )
            }

            fun parse(json: String?): Opts = try {
                if (json.isNullOrBlank()) Opts() else fromJson(JSONObject(json))
            } catch (e: Exception) {
                Log.e(TAG, "Bad alarm options, using defaults", e)
                Opts()
            }
        }
    }

    data class Group(
        val id: Int,
        val fromHour: Int?, val fromMinute: Int?,   // null for migrated "individual" alarms
        val toHour: Int?, val toMinute: Int?,
        val interval: Int?,
        var enabled: Boolean,
        val alarms: MutableList<Alarm>,
        val single: Boolean = false,   // normal alarm (one time) instead of an interval range
        val label: String? = null,
        /** Repeat days bitmask: bit (Calendar.DAY_OF_WEEK - 1), Sun = bit 0 .. Sat = bit 6. 0 = Once. */
        val days: Int = 0,
        /** "Skip next": rings before this time are skipped (0 = none). */
        var skipUntil: Long = 0,
        /** First ring that is being skipped (for the "Skipping Thu" note). */
        var skipAt: Long = 0,
        val opts: Opts = Opts(),
    ) {
        val repeats get() = days != 0
        /** Minutes past midnight where one "run" of this group starts. */
        val startMin get() = if (fromHour != null && fromMinute != null) fromHour * 60 + fromMinute
            else alarms.firstOrNull()?.let { it.hour * 60 + it.minute } ?: 0
        fun offsetOf(a: Alarm) = ((a.hour * 60 + a.minute) - startMin + 1440) % 1440
    }

    const val DAILY = 0x7F

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    // ---------------- read / write ----------------

    @Synchronized
    fun load(c: Context): MutableList<Group> {
        val raw = prefs(c).getString(KEY_GROUPS, null) ?: return mutableListOf()
        return try {
            val arr = JSONArray(raw)
            MutableList(arr.length()) { i -> groupFromJson(arr.getJSONObject(i)) }
        } catch (e: Exception) {
            Log.e(TAG, "Corrupt store, starting empty", e)
            mutableListOf()
        }
    }

    @Synchronized
    fun save(c: Context, groups: List<Group>) {
        val arr = JSONArray()
        groups.forEach { arr.put(groupToJson(it)) }
        prefs(c).edit().putString(KEY_GROUPS, arr.toString()).commit()
    }

    /** Reserve [n] consecutive new ids with a single disk write. */
    @Synchronized
    private fun newIds(c: Context, n: Int): Iterator<Int> {
        val p = prefs(c)
        val first = p.getInt(KEY_NEXT_ID, FIRST_ID)
        p.edit().putInt(KEY_NEXT_ID, first + n).commit()
        return (first until first + n).iterator()
    }

    private fun newId(c: Context): Int = newIds(c, 1).next()

    /**
     * JSON handed to Flutter, plus "nextAt" (next ring of enabled groups, after skips)
     * and "snoozeAt" (earliest pending snooze of any of its alarms).
     */
    fun toJsonString(c: Context, groups: List<Group>): String {
        val snoozes = AlarmScheduler.pendingSnoozes(c)
        val arr = JSONArray()
        groups.forEach { g ->
            arr.put(groupToJson(g).apply {
                if (g.enabled && g.alarms.isNotEmpty()) put("nextAt", g.alarms.minOf { AlarmScheduler.nextTrigger(g, it) })
                g.alarms.mapNotNull { snoozes[it.id] }.minOrNull()?.let { put("snoozeAt", it) }
            })
        }
        return arr.toString()
    }

    /** Cancel every pending snooze of a group (alarm itself unchanged). */
    fun cancelSnoozes(c: Context, groupId: Int) {
        load(c).find { it.id == groupId }?.alarms?.forEach { AlarmScheduler.cancelSnooze(c, it.id) }
    }

    // ---------------- operations (each one atomic) ----------------

    /** Delete a whole group: cancel its alarms + snoozes, then remove it. */
    @Synchronized
    fun deleteGroup(c: Context, groupId: Int) {
        val groups = load(c)
        groups.find { it.id == groupId }?.alarms?.forEach {
            AlarmScheduler.cancel(c, it); AlarmScheduler.cancelSnooze(c, it.id)
        }
        groups.removeAll { it.id == groupId }
        save(c, groups)
    }

    /** Delete one alarm from its group; a group left empty is removed too. */
    @Synchronized
    fun deleteAlarm(c: Context, alarmId: Int) {
        val groups = load(c)
        groups.forEach { g ->
            g.alarms.filter { it.id == alarmId }.forEach {
                AlarmScheduler.cancel(c, it); AlarmScheduler.cancelSnooze(c, it.id)
            }
            g.alarms.removeAll { it.id == alarmId }
        }
        groups.removeAll { it.alarms.isEmpty() }
        save(c, groups)
    }

    /**
     * Times from start to end every [interval] minutes. If end < start the range wraps past
     * midnight (e.g. 23:00 -> 01:00). end == start gives a single alarm.
     */
    fun intervalTimes(fromH: Int, fromM: Int, toH: Int, toM: Int, interval: Int): List<Pair<Int, Int>> {
        require(interval > 0) { "Interval must be > 0" }
        val start = fromH * 60 + fromM
        var end = toH * 60 + toM
        if (end < start) end += 24 * 60
        val out = mutableListOf<Pair<Int, Int>>()
        var t = start
        while (t <= end) {
            val m = t % (24 * 60)
            out.add(m / 60 to m % 60)
            t += interval
        }
        return out
    }

    @Synchronized
    fun createGroup(
        c: Context, fromH: Int, fromM: Int, toH: Int, toM: Int, interval: Int, days: Int,
        label: String? = null, opts: Opts = Opts(),
    ): Group {
        val groups = load(c)
        val times = intervalTimes(fromH, fromM, toH, toM, interval)
        val ids = newIds(c, times.size + 1)
        val alarms = times.map { (h, m) -> Alarm(ids.next(), h, m) }.toMutableList()
        val g = Group(
            ids.next(), fromH, fromM, toH, toM, interval, true, alarms,
            label = cleanLabel(label), days = days and DAILY, opts = opts.copy(deleteAfterRing = false),
        )
        groups.add(g)
        save(c, groups)
        return g
    }

    /**
     * Edit an interval series: new range / interval / days / label / options. Its old rings are cancelled
     * (caller cancels them via the returned old alarms) and replaced by fresh ids; the group id stays.
     * Returns (old alarms, new group) or null if not found.
     */
    @Synchronized
    fun updateGroup(
        c: Context, groupId: Int, fromH: Int, fromM: Int, toH: Int, toM: Int, interval: Int, days: Int,
        label: String?, opts: Opts,
    ): Pair<List<Alarm>, Group>? {
        val groups = load(c)
        val i = groups.indexOfFirst { it.id == groupId && !it.single }
        if (i < 0) return null
        val old = groups[i]
        val times = intervalTimes(fromH, fromM, toH, toM, interval)
        val ids = newIds(c, times.size)
        val g = old.copy(
            fromHour = fromH, fromMinute = fromM, toHour = toH, toMinute = toM, interval = interval,
            enabled = true, alarms = times.map { (h, m) -> Alarm(ids.next(), h, m) }.toMutableList(),
            label = cleanLabel(label), days = days and DAILY, skipUntil = 0, skipAt = 0,
            opts = opts.copy(deleteAfterRing = false),
        )
        groups[i] = g
        save(c, groups)
        return old.alarms.toList() to g
    }

    private fun cleanLabel(label: String?) = label?.trim()?.take(60)?.ifEmpty { null }

    /** Normal alarm (one time). */
    @Synchronized
    fun createSingle(c: Context, h: Int, m: Int, label: String?, days: Int, opts: Opts = Opts()): Group {
        val groups = load(c)
        val ids = newIds(c, 2)
        val g = Group(
            id = ids.next(), fromHour = null, fromMinute = null, toHour = null, toMinute = null,
            interval = null, enabled = true, alarms = mutableListOf(Alarm(ids.next(), h, m)),
            single = true, label = cleanLabel(label), days = days and DAILY,
            opts = if (days and DAILY != 0) opts.copy(deleteAfterRing = false) else opts,
        )
        groups.add(g)
        save(c, groups)
        return g
    }

    /** Change time/label/days/options of a single alarm. Keeps its alarm id; turns it back on, clears skip. */
    @Synchronized
    fun updateSingle(c: Context, groupId: Int, h: Int, m: Int, label: String?, days: Int, opts: Opts? = null): Group? {
        val groups = load(c)
        val i = groups.indexOfFirst { it.id == groupId && it.single }
        if (i < 0) return null
        val old = groups[i]
        val alarm = Alarm(old.alarms.firstOrNull()?.id ?: newId(c), h, m)
        val newOpts = opts ?: old.opts
        val g = old.copy(
            enabled = true, alarms = mutableListOf(alarm), label = cleanLabel(label),
            days = days and DAILY, skipUntil = 0, skipAt = 0,
            opts = if (days and DAILY != 0) newOpts.copy(deleteAfterRing = false) else newOpts,
        )
        groups[i] = g
        save(c, groups)
        return g
    }

    /** One-off nap: rings once [minutes] from now (rounded up to the next whole minute), then deletes itself. */
    fun createNap(c: Context, minutes: Int, base: Opts): Group {
        val at = java.util.Calendar.getInstance().apply {
            add(java.util.Calendar.MINUTE, minutes)
            if (get(java.util.Calendar.SECOND) > 0) add(java.util.Calendar.MINUTE, 1)
        }
        return createSingle(
            c, at.get(java.util.Calendar.HOUR_OF_DAY), at.get(java.util.Calendar.MINUTE),
            "Nap", 0, base.copy(deleteAfterRing = true, barriers = emptyList(), wakeCheckMin = 0, askIntention = false),
        )
    }

    /**
     * Vacation: skip every ring of every enabled repeating group until [until] (ms).
     * Once alarms are left alone. Returns the groups to reschedule.
     */
    @Synchronized
    fun pauseAll(c: Context, until: Long): List<Group> {
        val groups = load(c)
        val now = System.currentTimeMillis()
        val changed = groups.filter { it.enabled && it.repeats && it.alarms.isNotEmpty() }
        changed.forEach { g ->
            g.skipAt = g.alarms.minOf { AlarmScheduler.nextTrigger(g, it, now) }
            g.skipUntil = until
        }
        save(c, groups)
        return changed
    }

    /** End a vacation / every "skip next". Returns the groups to reschedule. */
    @Synchronized
    fun resumeAll(c: Context): List<Group> {
        val groups = load(c)
        val changed = groups.filter { it.skipUntil > 0 }
        changed.forEach { it.skipUntil = 0; it.skipAt = 0 }
        save(c, groups)
        return changed.filter { it.enabled }
    }

    /**
     * After a ring of [alarmId] ended (OFF / auto-silence): a "delete after ring" alarm that is off now
     * and has no snooze waiting removes itself. Returns true if it was deleted.
     */
    @Synchronized
    fun deleteIfOneShot(c: Context, alarmId: Int): Boolean {
        val g = findByAlarmId(c, alarmId) ?: return false
        if (!g.opts.deleteAfterRing || g.enabled || g.repeats) return false
        if (g.alarms.any { AlarmScheduler.pendingSnoozes(c).containsKey(it.id) }) return false
        deleteGroup(c, g.id)
        return true
    }

    /** Options of the group [alarmId] belongs to, or null (timer / test / unknown). */
    fun optsFor(c: Context, alarmId: Int): Opts? =
        if (!AlarmScheduler.isUserAlarm(alarmId)) null else findByAlarmId(c, alarmId)?.opts

    /**
     * An alarm rang. Once: a single alarm switches off; an interval group switches off after its
     * last time. Repeating: schedule this alarm's next ring.
     */
    @Synchronized
    fun onFired(c: Context, alarmId: Int): Group? {
        val groups = load(c)
        val g = groups.find { gr -> gr.alarms.any { it.id == alarmId } } ?: return null
        val a = g.alarms.first { it.id == alarmId }
        if (!g.enabled) return g
        if (g.repeats) {
            AlarmScheduler.schedule(c, g, a, System.currentTimeMillis() + 60_000)
        } else if (g.single || g.offsetOf(a) == g.alarms.maxOf { g.offsetOf(it) }) {
            g.enabled = false
            g.alarms.forEach { if (it.id != alarmId) AlarmScheduler.cancel(c, it) }
            save(c, groups)
        }
        return g
    }

    /** Skip the next ring (whole next run for interval groups). Returns false if not repeating. */
    @Synchronized
    fun skipNext(c: Context, groupId: Int): Boolean {
        val groups = load(c)
        val g = groups.find { it.id == groupId } ?: return false
        if (!g.repeats || g.alarms.isEmpty()) return false
        val now = System.currentTimeMillis()
        val first = g.alarms.minBy { AlarmScheduler.nextTrigger(g, it, now) }
        val t0 = AlarmScheduler.nextTrigger(g, first, now)
        val runStart = t0 - g.offsetOf(first) * 60_000L
        val runEnd = runStart + g.alarms.maxOf { g.offsetOf(it) } * 60_000L
        g.enabled = true
        g.skipAt = t0
        g.skipUntil = runEnd + 1
        save(c, groups)
        g.alarms.forEach { AlarmScheduler.schedule(c, g, it); AlarmScheduler.cancelSnooze(c, it.id) }
        return true
    }

    /** Turn a group on/off. Clears any skip; off also cancels snoozes. */
    @Synchronized
    fun setEnabled(c: Context, groupId: Int, enabled: Boolean) {
        val groups = load(c)
        val g = groups.find { it.id == groupId } ?: return
        g.enabled = enabled
        g.skipUntil = 0
        g.skipAt = 0
        save(c, groups)
        g.alarms.forEach {
            if (enabled) AlarmScheduler.schedule(c, g, it)
            else { AlarmScheduler.cancel(c, it); AlarmScheduler.cancelSnooze(c, it.id) }
        }
    }

    fun findByAlarmId(c: Context, alarmId: Int): Group? =
        load(c).find { gr -> gr.alarms.any { it.id == alarmId } }

    // ---------------- JSON ----------------

    private fun groupToJson(g: Group) = JSONObject().apply {
        put("id", g.id)
        g.fromHour?.let { put("fromHour", it) }
        g.fromMinute?.let { put("fromMinute", it) }
        g.toHour?.let { put("toHour", it) }
        g.toMinute?.let { put("toMinute", it) }
        g.interval?.let { put("interval", it) }
        put("enabled", g.enabled)
        if (g.single) put("single", true)
        g.label?.let { put("label", it) }
        put("days", g.days)
        if (g.skipUntil > 0) put("skipUntil", g.skipUntil).put("skipAt", g.skipAt)
        put("opts", g.opts.toJson())
        put("alarms", JSONArray().apply {
            g.alarms.forEach { a ->
                put(JSONObject().put("id", a.id).put("hour", a.hour).put("minute", a.minute))
            }
        })
    }

    private fun groupFromJson(o: JSONObject): Group {
        fun optInt(k: String) = if (o.has(k)) o.getInt(k) else null
        val arr = o.getJSONArray("alarms")
        val single = o.optBoolean("single", false)
        return Group(
            id = o.getInt("id"),
            fromHour = optInt("fromHour"), fromMinute = optInt("fromMinute"),
            toHour = optInt("toHour"), toMinute = optInt("toMinute"),
            interval = optInt("interval"),
            enabled = o.optBoolean("enabled", true),
            alarms = MutableList(arr.length()) { i ->
                val a = arr.getJSONObject(i)
                Alarm(a.getInt("id"), a.getInt("hour"), a.getInt("minute"))
            },
            single = single,
            label = if (o.has("label")) o.getString("label") else null,
            // Saved before repeat days existed: singles were Once, interval groups meant Daily.
            days = if (o.has("days")) o.getInt("days") else if (single) 0 else DAILY,
            skipUntil = o.optLong("skipUntil", 0),
            skipAt = o.optLong("skipAt", 0),
            opts = Opts.fromJson(o.optJSONObject("opts")),
        )
    }

    // ---------------- one-time migration from the old format ----------------

    /**
     * Old app kept groups in Flutter prefs ("groupId|h:m,h:m;...", groupId = "fh:fm-th:tm-interval"
     * or "single") and scheduled alarms with request code hour*100+minute.
     * Import those groups, cancel every old-style pending alarm, and let the caller reschedule.
     * Returns true if a migration ran.
     */
    @Synchronized
    fun migrateIfNeeded(c: Context): Boolean {
        val p = prefs(c)
        if (p.getBoolean(KEY_MIGRATED, false)) return false

        val flutter = c.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val raw = flutter.getString("flutter.stored_alarm_groups", null)
        val oldNative = c.getSharedPreferences("alarm_prefs", Context.MODE_PRIVATE)
        val groups = load(c)
        val oldTimes = mutableSetOf<Pair<Int, Int>>()

        try {
            raw?.split(';')?.filter { it.isNotBlank() }?.forEach { gs ->
                val parts = gs.split('|')
                if (parts.size != 2 || parts[1].isBlank()) return@forEach
                val oldId = parts[0]
                val times = parts[1].split(',').mapNotNull { t ->
                    val hm = t.split(':')
                    if (hm.size == 2) hm[0].trim().toIntOrNull()?.let { h ->
                        hm[1].trim().toIntOrNull()?.let { m -> h to m }
                    } else null
                }
                if (times.isEmpty()) return@forEach
                oldTimes.addAll(times)

                val meta = oldId.split('-')
                val from = meta.getOrNull(0)?.split(':')
                val to = meta.getOrNull(1)?.split(':')
                val isInterval = oldId != "single" && meta.size == 3 && from?.size == 2 && to?.size == 2
                val enabled = flutter.getBoolean("flutter.alarm_group_enabled_$oldId", true)

                groups.add(
                    Group(
                        id = newId(c),
                        fromHour = if (isInterval) from!![0].toIntOrNull() else null,
                        fromMinute = if (isInterval) from!![1].toIntOrNull() else null,
                        toHour = if (isInterval) to!![0].toIntOrNull() else null,
                        toMinute = if (isInterval) to!![1].toIntOrNull() else null,
                        interval = if (isInterval) meta[2].toIntOrNull() else null,
                        enabled = enabled,
                        alarms = times.map { (h, m) -> Alarm(newId(c), h, m) }.toMutableList(),
                    )
                )
            }
        } catch (e: Exception) {
            Log.e(TAG, "Migration parse failed (continuing)", e)
        }

        // Also collect any times the old native side had scheduled.
        oldNative.all.forEach { (k, v) ->
            if (k.startsWith("alarm_") && k != "alarm_list" && v is String) {
                val hm = v.split(':')
                if (hm.size == 2) {
                    val h = hm[0].toIntOrNull(); val m = hm[1].toIntOrNull()
                    if (h != null && m != null) oldTimes.add(h to m)
                }
            }
        }
        oldTimes.forEach { (h, m) -> AlarmScheduler.cancelLegacy(c, h, m) }

        save(c, groups)
        oldNative.edit().clear().commit()
        p.edit().putBoolean(KEY_MIGRATED, true).commit()
        Log.d(TAG, "Migrated ${groups.size} groups, cancelled ${oldTimes.size} legacy alarms")
        return true
    }
}
