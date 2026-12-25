package dev.abdullah.vaultkey.vault

import android.content.Context
import dev.abdullah.vaultkey.R

/**
 * The Public Suffix List: which domains anyone can register under
 * (`com`, `co.uk`, `github.io`). It tells one owner's hosts apart from two
 * owners' hosts that merely share an ending.
 *
 * Bundled as `res/raw/public_suffix_list.txt`, refreshed with
 * `tool/update_public_suffix_list.py`. The algorithm is the one published
 * at https://publicsuffix.org/list/.
 */
class PublicSuffixes private constructor(
    private val rules: Set<String>,
    /** Parents of a `*.` rule: every direct child is a public suffix. */
    private val wildcards: Set<String>,
    /** Children of a wildcard that are not public suffixes. */
    private val exceptions: Set<String>,
) {
    /**
     * The site [host] belongs to: the public suffix plus one label
     * (`accounts.google.com` → `google.com`). Hosts with one site have one
     * owner. A host that has no registrable domain (an IP address,
     * `localhost`, or a public suffix itself) is a site of its own.
     */
    fun siteOf(host: String): String {
        if (isIpAddress(host)) return host
        val labels = host.split('.')
        val suffix = suffixLabels(labels)
        return if (labels.size <= suffix) host else labels.takeLast(suffix + 1).joinToString(".")
    }

    /** Whether anyone can register names under [host], so nothing may be shared across it. */
    fun isPublicSuffix(host: String): Boolean {
        if (isIpAddress(host)) return false
        val labels = host.split('.')
        return labels.size == suffixLabels(labels)
    }

    /** How many trailing labels form the public suffix; an unlisted top-level domain counts as one. */
    private fun suffixLabels(labels: List<String>): Int {
        for (start in labels.indices) {
            val name = labels.subList(start, labels.size).joinToString(".")
            val size = labels.size - start
            if (name in exceptions) return size - 1
            if (name in rules) return size
            if (size > 1 && name.substringAfter('.') in wildcards) return size
        }
        return 1
    }

    private fun isIpAddress(host: String): Boolean =
        host.contains(':') || host.substringAfterLast('.').let { it.isNotEmpty() && it.all(Char::isDigit) }

    companion object {
        @Volatile private var loaded: PublicSuffixes? = null

        /** Parsed once per process. Reads a resource: keep it off the main thread. */
        fun get(context: Context): PublicSuffixes =
            loaded ?: synchronized(this) {
                loaded ?: context.resources.openRawResource(R.raw.public_suffix_list)
                    .bufferedReader().useLines(::parse)
                    .also { loaded = it }
            }

        fun parse(lines: Sequence<String>): PublicSuffixes {
            val rules = HashSet<String>()
            val wildcards = HashSet<String>()
            val exceptions = HashSet<String>()
            for (line in lines) {
                when {
                    line.isEmpty() || line.startsWith("//") -> Unit
                    line.startsWith("!") -> exceptions.add(line.substring(1))
                    line.startsWith("*.") -> wildcards.add(line.substring(2))
                    else -> rules.add(line)
                }
            }
            return PublicSuffixes(rules, wildcards, exceptions)
        }
    }
}
