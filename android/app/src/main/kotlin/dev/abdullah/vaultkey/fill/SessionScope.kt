package dev.abdullah.vaultkey.fill

import dev.abdullah.vaultkey.vault.EntryMatcher
import dev.abdullah.vaultkey.vault.Sites

/**
 * Where a fill session may be used: the same site or app it began on.
 *
 * Web: the picked page's site, the entry's own site, and the sites that
 * sign in with the same accounts. App: the same package with the same
 * signing certificate; a session begun in an app also covers the website
 * of an entry that has one, so a sign-in that moves into a browser
 * continues. A session begun on the web is never offered to an app. See
 * [begunOn] for an entry with several websites.
 *
 * A page an app says it shows is covered when it is the one the session
 * began on or the entry's own site; the app's login never reaches another
 * page inside it. An unencrypted page is covered only when the session
 * began on that site unencrypted, or the entry is saved for it so.
 */
class SessionScope private constructor(
    private val sites: Sites,
    private val covered: Set<String>,
    private val appPackage: String?,
    private val appCert: String?,
    /** The site of the page the app said it showed when the session began in it. */
    private val claimedSite: String?,
    private val cleartextSites: Set<String>,
) {
    fun covers(target: RequestTarget): Boolean = when (target) {
        is RequestTarget.Web -> coversPage(WebPage(target.host, target.cleartext), covered)
        is RequestTarget.App -> appPackage == target.packageName && appCert == target.certSha256 &&
            if (target.claimedPage == null) claimedSite == null
            else coversPage(target.claimedPage, covered + setOfNotNull(claimedSite))
    }

    private fun coversPage(page: WebPage, allowed: Set<String>): Boolean {
        val site = sites.siteOf(page.host)
        return site in allowed && (!page.cleartext || site in cleartextSites)
    }

    companion object {
        /**
         * The scope of a pick made on [target] of an entry saved for
         * [entryUrls]. It reaches the addresses that are about that page: the
         * entry's only website, or those of the page's site. An entry's other
         * websites and apps take a pick of their own.
         */
        fun begunOn(target: RequestTarget, entryUrls: List<String>, sites: Sites): SessionScope {
            val page = when (target) {
                is RequestTarget.Web -> target.host
                is RequestTarget.App -> target.claimedPage?.host
            }
            val websites = entryUrls.filter { EntryMatcher.normalizeHost(it).isNotEmpty() }
            val reached = if (websites.size <= 1 || page == null) {
                websites.singleOrNull()?.let(::listOf).orEmpty()
            } else {
                websites.filter { sites.siteOf(page) in accountSites(it, sites) }
            }
            val covered = reached.flatMapTo(LinkedHashSet()) { accountSites(it, sites) }
            val cleartext = reached.flatMapTo(LinkedHashSet()) { cleartextSite(it, sites) }
            return when (target) {
                is RequestTarget.Web -> {
                    val site = sites.siteOf(target.host)
                    covered.add(site)
                    if (target.cleartext) cleartext.add(site)
                    SessionScope(sites, covered, null, null, null, cleartext)
                }
                is RequestTarget.App -> {
                    val claimed = target.claimedPage?.let { sites.siteOf(it.host) }
                    if (claimed != null && target.cleartext) cleartext.add(claimed)
                    SessionScope(sites, covered, target.packageName, target.certSha256, claimed, cleartext)
                }
            }
        }

        /** For a session started from the app itself ("Sign in" on an entry): the site it opens. */
        fun forSite(entryUrl: String, sites: Sites): SessionScope =
            SessionScope(sites, accountSites(entryUrl, sites), null, null, null, cleartextSite(entryUrl, sites))

        private fun cleartextSite(entryUrl: String, sites: Sites): Set<String> =
            if (EntryMatcher.isCleartext(entryUrl)) setOf(sites.siteOf(EntryMatcher.normalizeHost(entryUrl))) else emptySet()

        private fun accountSites(entryUrl: String, sites: Sites): Set<String> {
            val host = EntryMatcher.normalizeHost(entryUrl)
            return if (host.isEmpty()) emptySet() else sites.sharingAccountsWith(host)
        }
    }
}
