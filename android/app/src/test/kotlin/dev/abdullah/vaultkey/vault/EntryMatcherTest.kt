package dev.abdullah.vaultkey.vault

import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class EntryMatcherTest {

    private val vault = VaultFileReader.parse(javaClass.getResource("/vault.json")!!.readText())

    private fun record(id: String, url: String, title: String = id, passkey: Boolean = false) =
        VaultRecord(id, title, "user-$id", "pw-$id", url, "login", null, passkey)

    @Test
    fun `ranks like the Dart matcher on the shared vectors`() {
        val cases = JSONArray(javaClass.getResource("/matcher_vectors.json")!!.readText())
        for (i in 0 until cases.length()) {
            val case = cases.getJSONObject(i)
            val domain = if (case.has("domain")) case.getString("domain") else null
            val pkg = if (case.has("package")) case.getString("package") else null
            val expected = case.getJSONArray("ranked").let { a -> List(a.length()) { a.getString(it) } }
            assertEquals("domain=$domain package=$pkg", expected, EntryMatcher.rank(vault, domain, pkg).map { it.id })
        }
    }

    @Test
    fun `one exact host match and nothing else fills without a list`() {
        val entries = listOf(record("x", "github.com"), record("y", "bank.example"))
        assertEquals("x", EntryMatcher.confirmed(entries, "github.com", null)?.id)
    }

    @Test
    fun `an exact match with a related-domain rival shows the list`() {
        // accounts.google.com is exact for a2, google.com is a parent for a3.
        assertNull(EntryMatcher.confirmed(vault, "accounts.google.com", null))
    }

    @Test
    fun `a sibling subdomain or a title is not a rival`() {
        // Sister sites (mail.google.com for Google) are listed by FillPlan
        // from EquivalentDomains; the matcher itself reads hosts only.
        val entries = listOf(
            record("x", "accounts.google.com"),
            record("y", "mail.google.com", title = "Google"),
            record("z", "", title = "Google"),
        )
        assertEquals("x", EntryMatcher.confirmed(entries, "accounts.google.com", null)?.id)
    }

    @Test
    fun `a subdomain-only match shows the list`() {
        val entries = listOf(record("x", "example.com"))
        assertNull(EntryMatcher.confirmed(entries, "login.example.com", null))
    }

    @Test
    fun `a title-only match shows the list`() {
        val entries = listOf(record("x", "", title = "GitHub backup"))
        assertNull(EntryMatcher.confirmed(entries, "github.com", null))
    }

    @Test
    fun `an app always gets the list`() {
        assertNull(EntryMatcher.confirmed(listOf(record("x", "github.com")), null, "com.github.android"))
    }

    @Test
    fun `passkey-only entries are never filled`() {
        assertNull(EntryMatcher.confirmed(listOf(record("x", "webauthn.io", passkey = true)), "webauthn.io", null))
    }

    @Test
    fun `look-alike hosts are not related`() {
        assertEquals(0, EntryMatcher.score(record("x", "github.com"), "notgithub.com", null))
        assertEquals(EntryMatcher.RELATED_HOST, EntryMatcher.score(record("x", "google.com"), "accounts.google.com", null))
    }

    @Test
    fun `a title or a package name never matches by its words`() {
        assertEquals(0, EntryMatcher.score(record("x", "", title = "GitHub"), "github.com", null))
        assertEquals(0, EntryMatcher.score(record("x", "github.com", title = "GitHub"), null, "com.github.android"))
    }

    @Test
    fun `an app matches the entry saved for its package`() {
        val entry = record("x", "androidapp://com.example.bank")
        assertEquals(EntryMatcher.SAME_APP, EntryMatcher.score(entry, null, "com.example.bank"))
        assertEquals(0, EntryMatcher.score(entry, null, "com.example.bank.clone"))
        assertEquals(0, EntryMatcher.score(entry, "com.example.bank", null))
    }
}
