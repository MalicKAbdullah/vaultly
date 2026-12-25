package dev.abdullah.vaultkey.fill

import dev.abdullah.vaultkey.vault.EntryMatcher
import dev.abdullah.vaultkey.vault.Match
import dev.abdullah.vaultkey.vault.MatchTarget
import dev.abdullah.vaultkey.vault.VaultRecord

/** What to do with the unlocked vault for one fill request. */
sealed class FillPlan {
    /** The only login that belongs here: fill it without asking. */
    data class Fill(val record: VaultRecord) : FillPlan()

    /** Show [ranked]; the rest of the vault stays behind the search box. */
    data class Choose(val ranked: List<VaultRecord>) : FillPlan()

    companion object {
        /**
         * [lastUsedId] only orders the list: the entry picked here before
         * comes first, so another account stays one tap away.
         * [askedAgain] is a second request for a step that was just filled:
         * the user wants something else, so nothing fills without a choice.
         */
        fun login(
            records: List<VaultRecord>,
            target: MatchTarget,
            matcher: EntryMatcher,
            lastUsedId: String?,
            fields: LoginFields<*>,
            askedAgain: Boolean,
        ): FillPlan {
            val ranked = matcher.rank(records.filter { canAnswer(it, fields) }, target)
            val only = ranked.singleOrNull()
            if (only != null && !askedAgain && isProven(only.second)) return Fill(only.first)
            val (last, rest) = ranked.partition { it.first.id == lastUsedId }
            return Choose((last + rest).map { it.first })
        }

        /** A card or address form is tied to no site: the only card or identity fills, several are listed. */
        fun section(records: List<VaultRecord>, kind: FormKind): FillPlan {
            val candidates = records.filter { canAnswer(it, kind) }.sortedBy { it.title.lowercase() }
            return candidates.singleOrNull()?.let(::Fill) ?: Choose(candidates)
        }

        fun canAnswer(record: VaultRecord, kind: FormKind): Boolean = when (kind) {
            FormKind.CARD -> record.card != null
            FormKind.ADDRESS -> record.identity != null
            FormKind.LOGIN -> error("A login is answered field by field")
        }

        /**
         * Whether [match] may fill without a tap on the entry. A package
         * name alone does not prove which app is asking: any developer can
         * reuse one, and the entry does not record the signing certificate.
         * The first pick does, and from then on the match is [Match.LINKED].
         */
        private fun isProven(match: Match) = match != Match.SAME_APP

        /** Whether [record] has a value for at least one field of the step; a passkey entry has none. */
        fun canAnswer(record: VaultRecord, fields: LoginFields<*>): Boolean = !record.hasPasskey && (
            (fields.usernames.isNotEmpty() && record.username.isNotEmpty()) ||
                (fields.passwords.isNotEmpty() && record.password.isNotEmpty()) ||
                (fields.codes.isNotEmpty() && record.totp != null)
            )
    }
}
