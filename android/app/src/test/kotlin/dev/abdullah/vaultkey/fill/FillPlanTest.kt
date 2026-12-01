package dev.abdullah.vaultkey.fill

import dev.abdullah.vaultkey.vault.VaultRecord
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class FillPlanTest {
    private fun record(id: String, url: String, title: String = id, user: String = "u", pw: String = "p") =
        VaultRecord(id, title, user, pw, url, "login", null, false)

    private val web = RequestTarget.Web("github.com", "com.android.chrome")
    private val google = RequestTarget.Web("accounts.google.com", "com.android.chrome")
    private val app = RequestTarget.App("com.example.shop", "AA", null)

    /** Google's sister domains, as `EquivalentDomains` expands accounts.google.com. */
    private val googleSisters = setOf("accounts.google.com", "google.com", "gmail.com", "youtube.com", "googleapis.com")

    /** Four Google accounts saved under different Google hosts, one without a website, and GitHub. */
    private val googleAccounts = listOf(
        record("alice", "https://mail.google.com", title = "Google"),
        record("bob", "https://gmail.com", title = "Google"),
        record("carol", "https://myaccount.google.com", title = "Google"),
        record("dave", "https://youtube.com", title = "Google"),
        record("erin", "", title = "Google"),
        record("gh", "https://github.com", title = "GitHub"),
    )

    @Test
    fun `the only login for the host fills without a list`() {
        val plan = FillPlan.of(listOf(record("a", "github.com"), record("b", "gitlab.com")), web, null, null)
        assertEquals("a", (plan as FillPlan.Fill).record.id)
    }

    @Test
    fun `two accounts on one host show the list`() {
        val plan = FillPlan.of(listOf(record("a", "github.com"), record("b", "github.com")), web, null, null)
        assertEquals(listOf("a", "b"), (plan as FillPlan.Choose).ranked.map { it.id })
    }

    @Test
    fun `a last-used account is listed first and never filled alone`() {
        for (picked in listOf("alice", "carol", "erin")) {
            val plan = FillPlan.of(googleAccounts, google, null, picked, sisterHosts = googleSisters)
            val ranked = (plan as FillPlan.Choose).ranked.map { it.id }
            assertEquals(picked, ranked.first())
            // erin has no website; its title "Google" names the page's host.
            assertEquals(setOf("alice", "bob", "carol", "dave", "erin"), ranked.toSet())
        }
    }

    @Test
    fun `a last-used account on the exact host still lists its rivals`() {
        val entries = listOf(record("a", "github.com"), record("b", "github.com"), record("c", "github.com"))
        val plan = FillPlan.of(entries, web, null, "c")
        assertEquals(listOf("c", "a", "b"), (plan as FillPlan.Choose).ranked.map { it.id })
    }

    @Test
    fun `an account on a sister domain is listed and stops a lone exact match from filling`() {
        val entries = listOf(
            record("personal", "https://accounts.google.com", title = "Personal"),
            record("work", "https://gmail.com", title = "Work"),
            record("gh", "https://github.com", title = "GitHub"),
        )
        val sisters = setOf("accounts.google.com", "google.com", "gmail.com", "youtube.com", "googleapis.com")
        val plan = FillPlan.of(entries, google, null, null, sisterHosts = sisters)
        assertEquals(listOf("personal", "work"), (plan as FillPlan.Choose).ranked.map { it.id })
        assertEquals("personal", (FillPlan.of(entries, google, null, null) as FillPlan.Fill).record.id)
    }

    @Test
    fun `a last-used id that no longer exists changes nothing`() {
        val plan = FillPlan.of(googleAccounts, google, null, "gone", sisterHosts = googleSisters)
        assertEquals(5, (plan as FillPlan.Choose).ranked.size)
    }

    @Test
    fun `a native app always shows the list, last used first`() {
        val entries = listOf(
            record("a", "androidapp://com.example.shop", title = "Shop"),
            record("b", "androidapp://com.example.shop", title = "Shop 2"),
            record("c", "shop.example.com", title = "Shop"),
        )
        assertTrue(FillPlan.of(entries, app, "Shop", null) is FillPlan.Choose)
        // shop.example.com is under example.com, the domain com.example.shop declares.
        assertEquals(listOf("b", "a", "c"), (FillPlan.of(entries, app, "Shop", "b") as FillPlan.Choose).ranked.map { it.id })
    }

    @Test
    fun `an entry with nothing to fill is never offered`() {
        val plan = FillPlan.of(listOf(record("a", "github.com", user = "", pw = "")), web, null, null)
        assertTrue((plan as FillPlan.Choose).ranked.isEmpty())
    }

    @Test
    fun `a pick with no signal for the target is not a match`() {
        assertFalse(FillPlan.matches(record("z", "other.org"), web, null))
        assertTrue(FillPlan.matches(record("a", "github.com"), web, null))
    }

    @Test
    fun `last-used keys differ by host and by signing certificate`() {
        val a = RememberedChoices.hash(app)
        assertNotEquals(a, RememberedChoices.hash(RequestTarget.App("com.example.shop", "BB", null)))
        assertNotEquals(a, RememberedChoices.hash(web))
        assertEquals(64, a.length)
    }

    @Test
    fun `a code page is answered only by an entry with a 2FA secret`() {
        val secret = dev.abdullah.vaultkey.vault.TotpParams("JBSWY3DPEHPK3PXP", "SHA1", 6, 30)
        val withCode = VaultRecord("c", "c", "u", "p", "github.com", "login", secret, false)
        assertEquals(true, FillPlan.canAnswer(withCode, needsCode = true))
        assertEquals(false, FillPlan.canAnswer(record("a", "github.com"), needsCode = true))
        assertEquals(true, FillPlan.canAnswer(record("a", "github.com"), needsCode = false))
        assertEquals(false, FillPlan.canAnswer(record("e", "github.com", user = "", pw = ""), needsCode = false))
    }
}
