package dev.abdullah.vaultkey.fill

import android.content.Context
import java.security.MessageDigest

/**
 * The entry last picked for an exact target, kept on this device so the
 * fill list can put it first. It never fills by itself. The stored key is
 * a hash of the target and the value a random entry id, so the file names
 * neither a site nor an account. An app's key includes its signing
 * certificate: a repackaged app does not inherit it.
 */
class RememberedChoices(context: Context) {
    private val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    init {
        // Version 1.11.0 filled its stored pick without a list, which could
        // lock a site to the wrong account; those picks are dropped, not
        // reinterpreted.
        context.deleteSharedPreferences(LEGACY_PREFS)
    }

    fun get(target: RequestTarget): String? = prefs.getString(hash(target), null)

    fun put(target: RequestTarget, entryId: String) {
        prefs.edit().putString(hash(target), entryId).apply()
    }

    fun clear() {
        prefs.edit().clear().apply()
    }

    companion object {
        private const val PREFS = "vaultly_last_used"
        private const val LEGACY_PREFS = "vaultly_remembered_choices"

        /** Stable text identity of a target. */
        fun identity(target: RequestTarget): String = when (target) {
            is RequestTarget.Web -> "web:${target.host}"
            is RequestTarget.App -> "app:${target.packageName}:${target.certSha256}"
        }

        fun hash(target: RequestTarget): String =
            MessageDigest.getInstance("SHA-256").digest(identity(target).toByteArray())
                .joinToString("") { "%02x".format(it) }
    }
}
