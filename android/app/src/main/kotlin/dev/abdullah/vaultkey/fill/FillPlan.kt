package dev.abdullah.vaultkey.fill

import dev.abdullah.vaultkey.vault.EntryMatcher
import dev.abdullah.vaultkey.vault.VaultRecord

/** What to do with the unlocked vault for one fill request. */
sealed class FillPlan {
    /** The only login for the target: fill it without asking. */
    data class Fill(val record: VaultRecord) : FillPlan()

    /** Show [ranked] first, the whole vault behind the search box. */
    data class Choose(val ranked: List<VaultRecord>) : FillPlan()

    companion object {
        /**
         * [lastUsedId] only orders the list: the entry picked here before
         * comes first. It never fills by itself, so another account on the
         * same site is always one tap away.
         *
         * [sisterHosts] are the domains that share the page's sign-in (from
         * [EquivalentDomains]): an account saved under gmail.com is a real
         * candidate on accounts.google.com, so it is listed and it rules out
         * filling any single entry without the list.
         */
        fun of(
            records: List<VaultRecord>,
            target: RequestTarget,
            /** The app's label for an app target, null for a web page. */
            appLabel: String?,
            lastUsedId: String?,
            needsCode: Boolean = false,
            sisterHosts: Set<String> = emptySet(),
        ): FillPlan {
            val domain = (target as? RequestTarget.Web)?.host
            val pkg = (target as? RequestTarget.App)?.packageName
            val fillable = records.filter { canAnswer(it, needsCode) }
            val ranked = EntryMatcher.rank(fillable, domain, pkg, appLabel)
            val sisters = fillable.filter { it !in ranked && onSisterHost(it, sisterHosts) }
            if (sisters.isEmpty()) EntryMatcher.confirmed(fillable, domain, pkg)?.let { return Fill(it) }
            val (last, rest) = (ranked + sisters).partition { it.id == lastUsedId }
            return Choose(last + rest)
        }

        private fun onSisterHost(record: VaultRecord, sisterHosts: Set<String>): Boolean {
            val host = EntryMatcher.normalizeHost(record.url)
            return host.isNotEmpty() && sisterHosts.any { host == it || host.endsWith(".$it") }
        }

        /**
         * Whether [record] has a value for the page. A page that only asks
         * for a code can only be answered by an entry with a secret.
         */
        fun canAnswer(record: VaultRecord, needsCode: Boolean): Boolean =
            if (needsCode) record.totp != null else record.username.isNotEmpty() || record.password.isNotEmpty()

        /** Whether [record] has any signal for the target; a pick without one is not kept as last used. */
        fun matches(record: VaultRecord, target: RequestTarget, appLabel: String?): Boolean {
            val domain = (target as? RequestTarget.Web)?.host
            val pkg = (target as? RequestTarget.App)?.packageName
            return EntryMatcher.score(record, domain, pkg, appLabel) > 0
        }
    }
}
