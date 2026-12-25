package dev.abdullah.vaultkey.fill

import dev.abdullah.vaultkey.vault.EntryMatcher
import dev.abdullah.vaultkey.vault.Sites

/**
 * Where a fill session may be used: the same site or app it began on.
 *
 * Web: the picked page's site, the entry's own site, and the sites that
 * sign in with the same accounts. App: the same package with the same
 * signing certificate; a session begun in an app also covers the entry's
 * own site, so a sign-in that moves into a browser continues. A session
 * begun on the web is never offered to an app.
 */
class SessionScope private constructor(
    private val sites: Sites,
    private val covered: Set<String>,
    private val appPackage: String?,
    private val appCert: String?,
) {
    fun covers(target: RequestTarget): Boolean = when (target) {
        is RequestTarget.Web -> sites.siteOf(target.host) in covered
        is RequestTarget.App -> appPackage == target.packageName && appCert == target.certSha256
    }

    companion object {
        fun begunOn(target: RequestTarget, entryUrl: String, sites: Sites): SessionScope {
            val covered = LinkedHashSet(accountSites(entryUrl, sites))
            return when (target) {
                is RequestTarget.Web -> {
                    covered.add(sites.siteOf(target.host))
                    SessionScope(sites, covered, null, null)
                }
                is RequestTarget.App -> SessionScope(sites, covered, target.packageName, target.certSha256)
            }
        }

        /** For a session started from the app itself ("Sign in" on an entry): the entry's site. */
        fun forSite(entryUrl: String, sites: Sites): SessionScope =
            SessionScope(sites, accountSites(entryUrl, sites), null, null)

        private fun accountSites(entryUrl: String, sites: Sites): Set<String> {
            val host = EntryMatcher.normalizeHost(entryUrl)
            return if (host.isEmpty()) emptySet() else sites.sharingAccountsWith(host)
        }
    }
}
