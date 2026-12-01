package dev.abdullah.vaultkey.fill

import android.os.SystemClock

/**
 * The entry a "Change password" from Vault Health set out to repair.
 *
 * The save request for the changed password is answered by a fresh
 * activity and Flutter engine, so the target is held here, in the process
 * that receives the request, and travels to the save screen with the
 * captured login. Memory only: process death ends it, like [FillSession].
 */
object FixTarget {
    /** How long after "Change password" a submitted login still counts as that fix. */
    const val LIFETIME_MS = 15 * 60_000L

    var clock: () -> Long = { SystemClock.elapsedRealtime() }

    private class Target(val entryId: String, val scope: SessionScope, val expiresAt: Long)

    @Volatile private var current: Target? = null

    fun start(entryId: String, scope: SessionScope) {
        current = Target(entryId, scope, clock() + LIFETIME_MS)
    }

    /** The entry being fixed when [target] is its site and the fix has not expired. */
    fun entryFor(target: RequestTarget): String? {
        val t = current ?: return null
        if (clock() >= t.expiresAt) {
            end()
            return null
        }
        return t.entryId.takeIf { t.scope.covers(target) }
    }

    fun end() {
        current = null
    }
}
