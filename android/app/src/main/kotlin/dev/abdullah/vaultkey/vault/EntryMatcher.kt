package dev.abdullah.vaultkey.vault

import java.net.URI
import java.net.URISyntaxException

/**
 * Ranks vault entries against a fill target from the entry's own data and
 * the structure of hosts and package names; no word lists. A port of Dart's
 * `AutofillMatcher`, held to the same vectors
 * (`test/fixtures/contract/matcher_vectors.json`), plus the app's label,
 * which only the device can read:
 *
 * - a web [domain] (trusted browsers only) matches an entry for the same
 *   host, a parent or child of it, or one whose title holds a label of the
 *   host as a whole word (the last label, the top-level domain, is not
 *   compared);
 * - an app [packageName] matches an entry saved as `androidapp://<package>`,
 *   an entry for the domain the package declares by the reverse-domain
 *   convention or a subdomain of it, or an entry whose title holds the
 *   app's label as whole words.
 *
 * A request carries a web domain or an app package, never both.
 */
object EntryMatcher {

    const val EXACT_HOST = 100
    const val RELATED_HOST = 80
    const val SAME_APP = 100
    const val PACKAGE_DOMAIN = 60
    const val TITLE_LABEL = 40
    const val TITLE_APP_LABEL = 30

    /** The URL scheme an entry saved for an Android app carries. */
    const val APP_SCHEME = "androidapp://"

    private val nonWord = Regex("[^\\p{L}\\p{N}]+")

    /**
     * How well [entry] matches the request. 0 means no match. [appLabel] is
     * the requesting app's label, when the request is an app's.
     */
    fun score(entry: VaultRecord, domain: String?, packageName: String?, appLabel: String?): Int {
        val entryHost = normalizeHost(entry.url)
        if (domain != null) {
            val host = normalizeHost(domain)
            if (host.isEmpty()) return 0
            if (entryHost.isNotEmpty()) {
                if (entryHost == host) return EXACT_HOST
                if (host.endsWith(".$entryHost") || entryHost.endsWith(".$host")) return RELATED_HOST
            }
            return if (titleNamesHost(entry.title, host)) TITLE_LABEL else 0
        }
        if (packageName == null) return 0
        val pkg = packageName.lowercase()
        if (appPackage(entry.url) == pkg) return SAME_APP
        if (entryHost.isNotEmpty() && packageDomains(pkg).any { entryHost == it || entryHost.endsWith(".$it") }) {
            return PACKAGE_DOMAIN
        }
        if (appLabel != null && titleHoldsLabel(entry.title, appLabel)) return TITLE_APP_LABEL
        return 0
    }

    /**
     * The domains a package declares by the reverse-domain convention: its
     * first two labels reversed (`com.github.android` → github.com) and its
     * first three (`uk.co.bank.app` → bank.co.uk).
     */
    fun packageDomains(packageName: String): List<String> {
        val labels = packageName.split('.')
        return listOf(2, 3).filter { labels.size >= it }.map { labels.take(it).reversed().joinToString(".") }
    }

    /** Whether [title] holds, as a whole word, a label of [host] other than the last (the top-level domain). */
    fun titleNamesHost(title: String, host: String): Boolean {
        val words = words(title).toSet()
        return host.split('.').dropLast(1).any { it.isNotEmpty() && it in words }
    }

    /** Whether [title] holds every word of [label], in order and side by side. */
    fun titleHoldsLabel(title: String, label: String): Boolean {
        val labelWords = words(label)
        if (labelWords.isEmpty()) return false
        val titleWords = words(title)
        return titleWords.windowed(labelWords.size).any { it == labelWords }
    }

    private fun words(text: String): List<String> = text.lowercase().split(nonWord).filter { it.isNotEmpty() }

    /** Entries that match, best first (ties by title, case-insensitive). */
    fun rank(entries: List<VaultRecord>, domain: String?, packageName: String?, appLabel: String?): List<VaultRecord> =
        entries
            .map { it to score(it, domain, packageName, appLabel) }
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
        val candidates = entries.filter { !it.hasPasskey && score(it, domain, packageName, appLabel = null) > 0 }
        val only = candidates.singleOrNull() ?: return null
        return only.takeIf { score(it, domain, null, appLabel = null) == EXACT_HOST }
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
