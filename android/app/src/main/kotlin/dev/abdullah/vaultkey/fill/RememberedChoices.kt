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
 * It also includes the page the app says it shows: a choice in a browser
 * that is not on the trusted list holds for that page only.
 */
class RememberedChoices(context: Context) {
    private val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    init {
        // A link lets its entry fill here, so only a choice made as a link is
        // one. These files hold picks that meant something else.
        NOT_LINKS.forEach(context::deleteSharedPreferences)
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
        private const val PREFS = "vaultly_links"
        private val NOT_LINKS = listOf("vaultly_remembered_choices", "vaultly_last_used")

        /** Entry ids are UUIDs, which hold no space. */
        private const val SEPARATOR = " "

        /** Stable text identity of a target. */
        fun identity(target: RequestTarget): String = when (target) {
            is RequestTarget.Web -> "web:${page(target.host, target.cleartext)}"
            is RequestTarget.App ->
                "app:${target.packageName}:${target.certSha256}" +
                    target.claimedPage?.let { "|${page(it.host, it.cleartext)}" }.orEmpty()
        }

        /** A choice on an encrypted page says nothing about the unencrypted one. */
        private fun page(host: String, cleartext: Boolean) = if (cleartext) "http://$host" else host

        fun hash(target: RequestTarget): String =
            MessageDigest.getInstance("SHA-256").digest(identity(target).toByteArray())
                .joinToString("") { "%02x".format(it) }
    }
}
