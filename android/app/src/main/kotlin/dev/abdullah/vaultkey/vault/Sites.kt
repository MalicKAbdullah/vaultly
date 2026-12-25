package dev.abdullah.vaultkey.vault

import android.content.Context
import dev.abdullah.vaultkey.fill.EquivalentDomains

/** Which hosts belong together: by owner ([PublicSuffixes]) or by a shared account system ([EquivalentDomains]). */
class Sites(private val suffixes: PublicSuffixes, private val equivalents: EquivalentDomains) {

    fun siteOf(host: String): String = suffixes.siteOf(host)

    /** The site of [host] and every site that signs in with the same accounts. */
    fun sharingAccountsWith(host: String): Set<String> = equivalents.expand(siteOf(host))

    companion object {
        /** Parsed once per process. Reads resources: keep it off the main thread. */
        fun get(context: Context): Sites = Sites(PublicSuffixes.get(context), EquivalentDomains.get(context))
    }
}
