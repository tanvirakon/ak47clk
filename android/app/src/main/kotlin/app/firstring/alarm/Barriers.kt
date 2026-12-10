package app.firstring.alarm

import kotlin.random.Random

/**
 * Wake-up barriers: tasks to finish before a morning alarm can be turned off.
 * Pure logic (no Android), unit-tested in BarriersTest. The ring screen shows them in order.
 */
data class Barrier(
    /** [MATH] or [TYPE]. */
    val type: String,
    /** Math: how many sums (1..5). */
    val count: Int = 3,
    /** Typing: the user's own phrase; null = a random quote each time. */
    val phrase: String? = null,
) {
    companion object {
        const val MATH = "math"
        const val TYPE = "type"
    }
}

/** Random + / − with 4-digit numbers; a subtraction never goes below zero. */
object MathBarrier {
    data class Sum(val a: Int, val b: Int, val plus: Boolean) {
        val answer get() = if (plus) a + b else a - b
        val text get() = "$a ${if (plus) "+" else "−"} $b"
    }

    fun next(rnd: Random = Random.Default): Sum {
        val x = rnd.nextInt(1000, 10_000)
        val y = rnd.nextInt(1000, 10_000)
        val plus = rnd.nextBoolean()
        return if (plus) Sum(x, y, true) else Sum(maxOf(x, y), minOf(x, y), false)
    }

    /** Typed answer (digits only, spaces ignored) equals the result. */
    fun isRight(s: Sum, typed: String): Boolean = typed.filter { !it.isWhitespace() }.toIntOrNull() == s.answer
}

/** Retype a phrase: the user's own, or a random motivational line. */
object PhraseBarrier {
    val quotes = listOf(
        "Let's do it",
        "I am the GOAT",
        "I'm going to be the first millionaire of my family",
        "Today I win the morning",
        "Small steps every single day",
        "I don't snooze on my dreams",
        "Get up, show up, never give up",
        "Discipline beats motivation",
        "One more day to get better",
        "Done is better than perfect",
        "My future self will thank me",
        "Rise and grind",
    )

    fun pick(rnd: Random = Random.Default): String = quotes[rnd.nextInt(quotes.size)]

    /** Lowercase, straight apostrophes, single spaces, no punctuation at the ends. */
    fun normalize(s: String): String = s
        .lowercase()
        .replace('’', '\'')
        .replace('‘', '\'')
        .trim()
        .replace(Regex("\\s+"), " ")
        .trim { it.isWhitespace() || it in ".,!?;:\"" }

    fun matches(target: String, typed: String) = normalize(target) == normalize(typed)
}
