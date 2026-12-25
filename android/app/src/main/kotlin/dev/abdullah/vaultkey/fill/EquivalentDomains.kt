package dev.abdullah.vaultkey.fill

import android.content.Context
import dev.abdullah.vaultkey.R
import org.json.JSONObject

/**
 * Sites that sign in with the same accounts, such as `gmail.com` and
 * `google.com`. A group belongs in the bundled table only when one account
 * works on every member (not merely one owner: Facebook and Instagram
 * accounts are different accounts) and no member serves pages written by
 * its users.
 */
class EquivalentDomains(private val groups: List<Set<String>>) {

    /** [site] itself plus every member of each group it belongs to. */
    fun expand(site: String): Set<String> =
        groups.filter { site in it }.fold(linkedSetOf(site)) { all, group -> all.apply { addAll(group) } }

    companion object {
        @Volatile private var loaded: EquivalentDomains? = null

        /** Parsed once per process. Reads a resource: keep it off the main thread. */
        fun get(context: Context): EquivalentDomains =
            loaded ?: synchronized(this) {
                loaded ?: parse(
                    context.resources.openRawResource(R.raw.equivalent_domains)
                        .bufferedReader().use { it.readText() },
                ).also { loaded = it }
            }

        fun parse(json: String): EquivalentDomains {
            val groups = JSONObject(json).getJSONArray("groups")
            return EquivalentDomains(
                List(groups.length()) { i ->
                    val g = groups.getJSONArray(i)
                    List(g.length()) { g.getString(it) }.toSet()
                },
            )
        }
    }
}
