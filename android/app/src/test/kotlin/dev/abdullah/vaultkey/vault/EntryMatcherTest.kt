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
            assertEquals("domain=$domain package=$pkg", expected, EntryMatcher.rank(vault, domain, pkg, null).map { it.id })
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
    fun `an exact match with a sibling-subdomain or title-only rival shows the list`() {
        val entries = listOf(
            record("x", "accounts.google.com"),
            record("y", "mail.google.com", title = "Google"),
            record("z", "", title = "Google"),
        )
        assertNull(EntryMatcher.confirmed(entries, "accounts.google.com", null))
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
        assertEquals(0, EntryMatcher.score(record("x", "github.com"), "notgithub.com", null, null))
        assertEquals(EntryMatcher.RELATED_HOST, EntryMatcher.score(record("x", "google.com"), "accounts.google.com", null, null))
    }

    @Test
    fun `a title naming a label of the page's host matches below the host`() {
        assertEquals(EntryMatcher.TITLE_LABEL, EntryMatcher.score(record("x", "", title = "Google"), "accounts.google.com", null, null))
        assertEquals(EntryMatcher.TITLE_LABEL, EntryMatcher.score(record("x", "", title = "GitHub backup"), "github.com", null, null))
        // Whole words only, and never the top-level domain.
        assertEquals(0, EntryMatcher.score(record("x", "", title = "Googlers"), "google.com", null, null))
        assertEquals(0, EntryMatcher.score(record("x", "", title = "shop.com"), "bank.com", null, null))
    }

    @Test
    fun `an app matches the site its package declares in reverse`() {
        val github = record("x", "https://github.com/login")
        assertEquals(EntryMatcher.PACKAGE_DOMAIN, EntryMatcher.score(github, null, "com.github.android", null))
        assertEquals(EntryMatcher.PACKAGE_DOMAIN, EntryMatcher.score(record("g", "accounts.google.com"), null, "com.google.android.gm", null))
        assertEquals(EntryMatcher.PACKAGE_DOMAIN, EntryMatcher.score(record("b", "bank.co.uk"), null, "uk.co.bank.app", null))
        assertEquals(0, EntryMatcher.score(github, null, "org.unrelated.app", null))
    }

    @Test
    fun `an app matches a title that holds its label`() {
        assertEquals(EntryMatcher.TITLE_APP_LABEL, EntryMatcher.score(record("x", "", title = "My GitHub"), null, "io.example.client", "GitHub"))
        assertEquals(0, EntryMatcher.score(record("x", "", title = "GitHubber"), null, "io.example.client", "GitHub"))
    }

    @Test
    fun `an app matches the entry saved for its package`() {
        val entry = record("x", "androidapp://com.example.bank")
        assertEquals(EntryMatcher.SAME_APP, EntryMatcher.score(entry, null, "com.example.bank", null))
        assertEquals(0, EntryMatcher.score(entry, null, "com.example.bank.clone", null))
        assertEquals(0, EntryMatcher.score(entry, "com.example.bank", null, null))
    }
}
