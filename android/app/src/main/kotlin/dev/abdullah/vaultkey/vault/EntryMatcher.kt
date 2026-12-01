package dev.abdullah.vaultkey.vault

import java.net.URI
import java.net.URISyntaxException

/**
 * Ranks vault entries against a fill target by what each entry is saved
 * for, never by its title or by guessing from names: a web [domain]
 * (trusted browsers only) matches an entry for the same host or a parent or
 * child of it; an app [packageName] matches an entry saved for that app as
 * `androidapp://<package>`. A port of Dart's `AutofillMatcher`, held to the
 * same vectors (`test/fixtures/contract/matcher_vectors.json`). A request
 * carries a web domain or an app package, never both.
 */
object EntryMatcher {

    const val EXACT_HOST = 100
    const val RELATED_HOST = 80
    const val SAME_APP = 100

    /** The URL scheme an entry saved for an Android app carries. */
    const val APP_SCHEME = "androidapp://"

    /** How well [entry] matches the request. 0 means no match. */
    fun score(entry: VaultRecord, domain: String?, packageName: String?): Int {
        if (domain != null) {
            val host = normalizeHost(domain)
            val entryHost = normalizeHost(entry.url)
            if (host.isEmpty() || entryHost.isEmpty()) return 0
            if (entryHost == host) return EXACT_HOST
            if (host.endsWith(".$entryHost") || entryHost.endsWith(".$host")) return RELATED_HOST
            return 0
        }
        if (packageName != null && appPackage(entry.url) == packageName.lowercase()) return SAME_APP
        return 0
    }

    /** Entries that match, best first (ties by title, case-insensitive). */
    fun rank(entries: List<VaultRecord>, domain: String?, packageName: String?): List<VaultRecord> =
        entries
            .map { it to score(it, domain, packageName) }
            .filter { it.second > 0 }
            .sortedWith(compareByDescending<Pair<VaultRecord, Int>> { it.second }.thenBy { it.first.title.lowercase() })
            .map { it.first }

    /**
     * The one entry that may be filled without showing a list, or null.
     *
     * That needs exactly one entry with any signal for the target, and that
     * entry saved for the page host exactly ([domain] is only ever a trusted
     * browser's page). Any second candidate, however weak its match, means
     * the user has a choice to make; a title or subdomain match is no
     * evidence about the site, and one fingerprint must never send a
     * password to a look-alike. An app has no host, so it always gets the
     * list.
     */
    fun confirmed(entries: List<VaultRecord>, domain: String?, packageName: String?): VaultRecord? {
        if (domain == null) return null
        val candidates = entries.filter { !it.hasPasskey && score(it, domain, packageName) > 0 }
        val only = candidates.singleOrNull() ?: return null
        return only.takeIf { score(it, domain, null) == EXACT_HOST }
    }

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
        return host.removePrefix("www.")
    }
}
