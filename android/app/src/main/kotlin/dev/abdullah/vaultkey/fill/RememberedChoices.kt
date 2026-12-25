package dev.abdullah.vaultkey.fill

import android.content.Context
import java.security.MessageDigest

/**
 * The entries the user chose for an exact page host or app, newest first,
 * kept on this device. A choice makes its entry belong there: it is listed
 * from then on, and the user can take it back ([forget]).
 *
 * The stored key is a hash of the target and the values random entry ids,
 * so the file names neither a site nor an account. An app's key includes
 * its signing certificate: a repackaged app does not inherit the choices.
 */
class RememberedChoices(context: Context) {
    private val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    init {
        // Version 1.11.0 filled its stored pick without a list, which could
        // lock a site to the wrong account; those picks are dropped, not
        // reinterpreted.
        context.deleteSharedPreferences(LEGACY_PREFS)
    }

    /** The entries chosen for [target], newest first. */
    fun of(target: RequestTarget): List<String> =
        prefs.getString(hash(target), null)?.split(SEPARATOR).orEmpty()

    /** Records [entryId] as the newest choice for [target]. */
    fun put(target: RequestTarget, entryId: String) = store(target, listOf(entryId) + (of(target) - entryId))

    fun forget(target: RequestTarget, entryId: String) = store(target, of(target) - entryId)

    fun clear() {
        prefs.edit().clear().apply()
    }

    private fun store(target: RequestTarget, ids: List<String>) {
        val edit = prefs.edit()
        if (ids.isEmpty()) edit.remove(hash(target)) else edit.putString(hash(target), ids.joinToString(SEPARATOR))
        edit.apply()
    }

    companion object {
        private const val PREFS = "vaultly_last_used"
        private const val LEGACY_PREFS = "vaultly_remembered_choices"

        /** Entry ids are UUIDs, which hold no space. A value with one id is what earlier versions stored. */
        private const val SEPARATOR = " "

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
