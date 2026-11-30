package com.example.ak47clk

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import android.util.Log

/** AlarmManager fired: update the store (Once -> off, repeat -> next), log it, start AlarmService. */
class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Log.d("AlarmReceiver", "Alarm received!")
        
        val hour = intent.getIntExtra("HOUR", 0)
        val minute = intent.getIntExtra("MINUTE", 0)
        val alarmId = intent.getIntExtra(AlarmScheduler.EXTRA_ID, -1)
        val fromSnooze = intent.getBooleanExtra(AlarmScheduler.EXTRA_SNOOZE, false)

        // Stats history (skips timer / test inside).
        RingLog.log(context, "ring", alarmId) { it.put("snz", fromSnooze) }

        // A single (one-time) alarm switches itself off once it rings.
        if (alarmId == AlarmScheduler.TIMER_ID) {
            try { TimerStore.onRang(context) } catch (e: Exception) {
                Log.e("AlarmReceiver", "Timer onRang failed", e)
            }
        } else if (alarmId == AlarmScheduler.TEST_ID) {
            // Test alarm from Settings: nothing to update, just ring.
        } else if (fromSnooze) {
            AlarmScheduler.snoozeRang(context, alarmId) // snoozed ring: don't touch the group
        } else if (alarmId != -1) {
            try { AlarmStore.onFired(context, alarmId) } catch (e: Exception) {
                Log.e("AlarmReceiver", "onFired failed", e)
            }
        }

        // Get a WakeLock to ensure the device wakes up
        val powerManager = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        val wakeLock = powerManager.newWakeLock(
            PowerManager.FULL_WAKE_LOCK or 
            PowerManager.ACQUIRE_CAUSES_WAKEUP,
            "AK47Clock:AlarmReceiverWakeLock"
        )
        wakeLock.acquire(5 * 1000L) // 5 seconds
        
        try {
            // Create service intent
            val serviceIntent = Intent(context, AlarmService::class.java).apply {
                putExtra("HOUR", hour)
                putExtra("MINUTE", minute)
                putExtra(AlarmScheduler.EXTRA_ID, alarmId)
            }
            
            // Start the foreground service (this will handle launching the activity)
            Log.d("AlarmReceiver", "Starting AlarmService")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(serviceIntent)
            } else {
                context.startService(serviceIntent)
            }
            
        } catch (e: Exception) {
            Log.e("AlarmReceiver", "Failed to start service: ${e.message}", e)
        } finally {
            // Release the wake lock
            if (wakeLock.isHeld) {
                wakeLock.release()
            }
        }
    }
}