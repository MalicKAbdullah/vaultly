package dev.abdullah.vaultkey.fill

import android.content.Context

/**
 * The exact sites and apps the user told Vaultly never to offer on, kept on
 * this device. They are stored readable, because Settings lists them.
 *
 * A site is one host, not its whole domain. An app entry covers everything
 * the app shows; one made while an app showed a page covers that page in
 * that app. Autofill asked for from a field's own menu is still answered:
 * the user is asking, Vaultly is not offering.
 */
class NeverOffer(context: Context) {
    private val prefs = context.getSharedPreferences("vaultly_never_offer", Context.MODE_PRIVATE)

    /** One listed place. [key] identifies it for [remove]. */
    data class Place(val key: String, val host: String?, val packageName: String?)

    fun covers(target: RequestTarget): Boolean {
        val listed = keys()
        return key(target) in listed || (target is RequestTarget.App && "$APP${target.packageName}" in listed)
    }

    fun add(target: RequestTarget) = store(keys() + key(target))

    fun remove(key: String) = store(keys() - key)

    fun clear() {
        prefs.edit().clear().apply()
    }

    fun places(): List<Place> = keys().sorted().map { key ->
        if (key.startsWith(WEB)) {
            Place(key, key.removePrefix(WEB), null)
        } else {
            val parts = key.removePrefix(APP).split(SEPARATOR, limit = 2)
            Place(key, parts.getOrNull(1), parts[0])
        }
    }

    private fun keys(): Set<String> = prefs.getStringSet(KEY, emptySet())!!.toSet()

    private fun store(keys: Set<String>) {
        prefs.edit().putStringSet(KEY, keys).apply()
    }

    private fun key(target: RequestTarget): String = when (target) {
        is RequestTarget.Web -> "$WEB${target.host}"
        is RequestTarget.App ->
            "$APP${target.packageName}" + target.claimedPage?.let { "$SEPARATOR${it.host}" }.orEmpty()
    }

    private companion object {
        const val KEY = "places"
        const val WEB = "web:"
        const val APP = "app:"

        /** Neither a package name nor a host holds one. */
        const val SEPARATOR = '|'
    }
}
