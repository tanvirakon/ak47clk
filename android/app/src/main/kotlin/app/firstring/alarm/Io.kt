package app.firstring.alarm

import android.content.BroadcastReceiver
import android.os.Handler
import android.os.Looper
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Shared background threads for disk work (file copies, ring log, store updates from receivers).
 * Cached pool: a long video copy never delays a ring's bookkeeping; idle threads are reclaimed.
 */
object Io {
    private val pool: ExecutorService = Executors.newCachedThreadPool { r ->
        Thread(r, "firstring-io").apply { isDaemon = true }
    }
    private val main = Handler(Looper.getMainLooper())

    fun run(work: () -> Unit) {
        pool.execute(work)
    }

    /** Run [work] in the background, deliver its result on the main thread. */
    fun <T> run(work: () -> T, onMain: (Result<T>) -> Unit) {
        pool.execute {
            val r = runCatching(work)
            main.post { onMain(r) }
        }
    }

    /** Receiver work off the main thread; keeps the receiver (and its wake lock) alive until done. */
    fun async(receiver: BroadcastReceiver, work: () -> Unit) {
        val pending = receiver.goAsync()
        pool.execute {
            try { work() } finally { pending.finish() }
        }
    }
}
