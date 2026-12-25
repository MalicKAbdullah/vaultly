package dev.abdullah.vaultkey.fill

import android.os.SystemClock

/**
 * The last page step Vaultly filled. Asking again for the same step means
 * the user wants another account, so the sheet then shows the list even
 * when only one entry matches. Holds no account and no secret; memory only.
 */
object RecentFill {
    var clock: () -> Long = { SystemClock.elapsedRealtime() }

    private class Step(val key: String, val expiresAt: Long)

    @Volatile private var last: Step? = null

    fun mark(target: RequestTarget, fields: LoginFields<*>) {
        last = Step(key(target, fields), clock() + FillSession.LIFETIME_MS)
    }

    fun covers(target: RequestTarget, fields: LoginFields<*>): Boolean =
        last?.let { it.key == key(target, fields) && clock() < it.expiresAt } == true

    /** The email step and the password step of one sign-in are different steps. */
    private fun key(target: RequestTarget, fields: LoginFields<*>) =
        RememberedChoices.identity(target) +
            "|${fields.usernames.isNotEmpty()}|${fields.passwords.isNotEmpty()}|${fields.codes.isNotEmpty()}"
}
