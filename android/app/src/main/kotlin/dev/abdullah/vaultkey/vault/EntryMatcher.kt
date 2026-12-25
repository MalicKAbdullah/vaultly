package dev.abdullah.vaultkey.vault

import java.net.URI
import java.net.URISyntaxException

/** Why an entry belongs to a page or app. Declared best first: the order entries are listed in. */
enum class Match {
    /** Saved for exactly this host. */
    SAME_HOST,

    /** The user chose this entry here before. */
    LINKED,

    /** Saved for this app, as `androidapp://<package>`. */
    SAME_APP,

    /** Saved for another host of the same site (`google.com` on `accounts.google.com`). */
    SAME_SITE,

    /** Saved for a website that Android verified as this app's own. */
    APP_SITE,

    /** Saved for a site that signs in with the same accounts (`youtube.com` on `accounts.google.com`). */
    SISTER_SITE,
}

/**
 * What is known for certain about the page or app asking for a login. A
 * request names a web [host] (trusted browsers only) or an app
 * [packageName], never both.
 */
data class MatchTarget(
    val host: String?,
    val packageName: String?,
    /** Hosts whose Digital Asset Links Android verified against the app's signing certificate. */
    val appHosts: Set<String> = emptySet(),
    /** Entries the user chose here before. */
    val linkedIds: Set<String> = emptySet(),
    /**
     * The page an app's views say they show. Any app can say anything, so it
     * never adds an entry, only rules out those saved for somewhere else.
     */
    val claimedHost: String? = null,
    /** An `http` page: only entries saved for `http`, or chosen here, belong on it. */
    val cleartext: Boolean = false,
)

/** The parts of an entry that say where it belongs. */
interface Matchable {
    val id: String
    val title: String
    val url: String
}

/**
 * Decides which entries belong to a page or app, only from facts that a
 * third party cannot forge: the entry's saved address, the host a trusted
 * browser reports, the websites Android verified for an app, and the
 * user's own earlier choice. Titles, app names and package-name
 * conventions are never evidence: anyone can publish `com.github.anything`
 * or call a page's host `mail`.
 */
class EntryMatcher(private val sites: Sites) {

    /** How [entry] belongs to [target], or null when it does not. */
    fun match(entry: Matchable, target: MatchTarget): Match? {
        val linked = if (entry.id in target.linkedIds) Match.LINKED else null
        return listOfNotNull(matchAddress(entry, target), linked).minOrNull()
    }

    /**
     * How the address [entry] is saved for belongs to [target], leaving the
     * user's choices aside. Null means a login typed at [target] may be
     * another account's: it must not change [entry].
     */
    fun matchAddress(entry: Matchable, target: MatchTarget): Match? {
        if (target.cleartext && !isCleartext(entry.url)) return null
        val entryHost = normalizeHost(entry.url)
        return when {
            target.host != null -> matchHost(entryHost, normalizeHost(target.host))
            target.packageName != null -> matchApp(entry, entryHost, target)
            else -> null
        }
    }

    private fun matchHost(entryHost: String, host: String): Match? = when {
        entryHost.isEmpty() || host.isEmpty() -> null
        entryHost == host -> Match.SAME_HOST
        sites.siteOf(entryHost) == sites.siteOf(host) -> Match.SAME_SITE
        sites.siteOf(entryHost) in sites.sharingAccountsWith(host) -> Match.SISTER_SITE
        else -> null
    }

    private fun matchApp(entry: Matchable, entryHost: String, target: MatchTarget): Match? {
        val claimed = target.claimedHost?.let(::normalizeHost)
        if (appPackage(entry.url) == target.packageName!!.lowercase()) {
            // The app's login is for its own screens and its own site's pages.
            val own = claimed == null || target.appHosts.any { matchHost(normalizeHost(it), claimed) != null }
            return if (own) Match.SAME_APP else null
        }
        if (claimed != null && matchHost(entryHost, claimed) == null) return null
        val best = target.appHosts.mapNotNull { matchHost(entryHost, normalizeHost(it)) }.minOrNull() ?: return null
        return if (best == Match.SISTER_SITE) Match.SISTER_SITE else Match.APP_SITE
    }

    /** The entries that belong to [target], best first, ties by title. */
    fun <E : Matchable> rank(entries: List<E>, target: MatchTarget): List<Pair<E, Match>> =
        entries
            .mapNotNull { entry -> match(entry, target)?.let { entry to it } }
            .sortedWith(compareBy({ it.second }, { it.first.title.lowercase() }))

    companion object {
        /** The URL scheme an entry saved for an Android app carries. */
        const val APP_SCHEME = "androidapp://"

        /** Whether an entry is saved for an unencrypted site. An address without a scheme is taken as `https`. */
        fun isCleartext(url: String): Boolean = url.trim().startsWith("http://", ignoreCase = true)

        /** The package of an entry saved for an app, or null for any other URL. */
        fun appPackage(url: String): String? {
            val value = url.trim().lowercase()
            if (!value.startsWith(APP_SCHEME)) return null
            return value.substring(APP_SCHEME.length).substringBefore('/').ifEmpty { null }
        }

        /** Lower-cased host without scheme, path, port, or a leading `www.`; empty for an app entry. */
        fun normalizeHost(raw: String): String {
            var value = raw.trim().lowercase()
            if (value.isEmpty() || value.startsWith(APP_SCHEME)) return ""
            if (!value.contains("://")) value = "https://$value"
            val host = try {
                URI(value).host
            } catch (_: URISyntaxException) {
                null
            } ?: return ""
            return host.removePrefix("www.").removeSuffix(".")
        }
    }
}
