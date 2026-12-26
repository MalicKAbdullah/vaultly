package dev.abdullah.vaultkey.fill

import dev.abdullah.vaultkey.bundledSites
import dev.abdullah.vaultkey.vault.CardRecord
import dev.abdullah.vaultkey.vault.EntryMatcher
import dev.abdullah.vaultkey.vault.MatchTarget
import dev.abdullah.vaultkey.vault.TotpParams
import dev.abdullah.vaultkey.vault.VaultRecord
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FillPlanTest {
    private fun record(id: String, url: String, user: String = "u", pw: String = "p", totp: TotpParams? = null) =
        VaultRecord(id, id, user, pw, listOf(url), "login", totp, false)

    private val secret = TotpParams("JBSWY3DPEHPK3PXP", "SHA1", 6, 30)
    private val both = LoginFields(listOf("mail"), listOf("pw"), emptyList())
    private val code = LoginFields(emptyList(), emptyList(), listOf("code"))
    private val github = MatchTarget("github.com", null)

    private fun plan(
        records: List<VaultRecord>,
        target: MatchTarget = github,
        lastUsed: String? = null,
        fields: LoginFields<String> = both,
        askedAgain: Boolean = false,
    ) = FillPlan.login(records, target, EntryMatcher(bundledSites), lastUsed, fields, askedAgain)

    private fun FillPlan.filled() = (this as FillPlan.Fill).record.id
    private fun FillPlan.listed() = (this as FillPlan.Choose).ranked.map { it.id }

    @Test
    fun `the only login that belongs here fills without a list`() {
        assertEquals("a", plan(listOf(record("a", "github.com"), record("b", "gitlab.com"))).filled())
        assertEquals("a", plan(listOf(record("a", "gist.github.com"))).filled())
    }

    @Test
    fun `asking again for a step just filled shows the list, even with one login`() {
        assertEquals(listOf("a"), plan(listOf(record("a", "github.com")), askedAgain = true).listed())
    }

    @Test
    fun `several accounts are listed, the last used first, and none fills alone`() {
        val entries = listOf(record("a", "github.com"), record("b", "github.com"), record("c", "github.com"))
        assertEquals(listOf("a", "b", "c"), plan(entries).listed())
        assertEquals(listOf("c", "a", "b"), plan(entries, lastUsed = "c").listed())
        assertEquals(listOf("a", "b", "c"), plan(entries, lastUsed = "gone").listed())
    }

    @Test
    fun `a package name alone does not fill, the user's earlier choice does`() {
        val entry = record("a", "androidapp://com.example.shop")
        val app = MatchTarget(null, "com.example.shop")
        assertEquals(listOf("a"), plan(listOf(entry), app).listed())
        assertEquals("a", plan(listOf(entry), app.copy(linkedIds = setOf("a"))).filled())
    }

    @Test
    fun `a site Android verified for the app fills`() {
        val app = MatchTarget(null, "com.github.android", appHosts = setOf("github.com"))
        assertEquals("a", plan(listOf(record("a", "github.com")), app).filled())
    }

    @Test
    fun `nothing that belongs here means an empty list, not the whole vault`() {
        assertEquals(emptyList<String>(), plan(listOf(record("b", "gitlab.com"))).listed())
    }

    @Test
    fun `an entry with no value for the step is not offered`() {
        assertEquals(emptyList<String>(), plan(listOf(record("a", "github.com", user = "", pw = ""))).listed())
        val entries = listOf(record("plain", "github.com"), record("2fa", "github.com", totp = secret))
        assertEquals("2fa", plan(entries, fields = code).filled())
        assertFalse(FillPlan.canAnswer(record("a", "", user = "", pw = "p"), LoginFields(listOf("mail"), emptyList(), emptyList())))
    }

    @Test
    fun `the only card fills, two are listed`() {
        fun card(id: String) = record(id, "").copy(card = CardRecord("A", "4111", "01", "2030", "1"))
        assertEquals("a", FillPlan.section(listOf(card("a"), record("b", "")), FormKind.CARD).filled())
        assertEquals(listOf("a", "b"), FillPlan.section(listOf(card("b"), card("a")), FormKind.CARD).listed())
        assertTrue(FillPlan.section(emptyList(), FormKind.ADDRESS).listed().isEmpty())
    }
}
