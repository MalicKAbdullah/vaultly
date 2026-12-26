package dev.abdullah.vaultkey.vault

import dev.abdullah.vaultkey.bundledSites
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class EntryMatcherTest {
    private val matcher = EntryMatcher(bundledSites)

    private fun record(id: String, url: String, title: String = id) =
        VaultRecord(id, title, "user-$id", "pw-$id", listOf(url), "login", null, false)

    private fun web(host: String, linked: Set<String> = emptySet()) = MatchTarget(host, null, linkedIds = linked)
    private fun app(pkg: String, hosts: Set<String> = emptySet(), linked: Set<String> = emptySet()) =
        MatchTarget(null, pkg, hosts, linked)

    private fun match(url: String, target: MatchTarget, title: String = "x") = matcher.match(record("x", url, title), target)

    @Test
    fun `an entry belongs to its own host and its owner's other hosts`() {
        assertEquals(Match.SAME_HOST, match("https://www.github.com/login", web("github.com")))
        assertEquals(Match.SAME_SITE, match("google.com", web("accounts.google.com")))
        assertEquals(Match.SAME_SITE, match("mail.google.com", web("accounts.google.com")))
        assertEquals(Match.SISTER_SITE, match("youtube.com", web("accounts.google.com")))
    }

    @Test
    fun `look-alikes and neighbours on a shared suffix do not`() {
        assertNull(match("github.com", web("notgithub.com")))
        assertNull(match("github.com", web("github.com.evil.org")))
        assertNull(match("ann.github.io", web("bob.github.io")))
        assertNull(match("one.co.uk", web("two.co.uk")))
    }

    @Test
    fun `one company's separate account systems are separate`() {
        assertNull(match("facebook.com", web("instagram.com")))
    }

    @Test
    fun `a title is never evidence`() {
        // "Mail" on mail.bigco.test, "Login helper" on login.nowhere.test.
        assertNull(match("", web("mail.bigco.test"), title = "Mail"))
        assertNull(match("other.test", web("mail.bigco.test"), title = "Mail"))
        assertNull(match("", web("login.nowhere.test"), title = "Login helper"))
        assertNull(match("", app("com.github.android"), title = "GitHub"))
    }

    @Test
    fun `a package name that reads like a site is never evidence`() {
        assertNull(match("github.com", app("com.github.evil")))
        assertNull(match("github.com", app("com.github.android")))
    }

    @Test
    fun `an app's websites are those Android verified`() {
        val github = app("com.github.android", hosts = setOf("github.com"))
        assertEquals(Match.APP_SITE, match("github.com", github))
        assertEquals(Match.APP_SITE, match("gist.github.com", github))
        assertNull(match("gitlab.com", github))
    }

    @Test
    fun `an app matches the entry saved for its package`() {
        assertEquals(Match.SAME_APP, match("androidapp://com.example.bank", app("com.example.bank")))
        assertNull(match("androidapp://com.example.bank", app("com.example.bank.clone")))
        assertNull(match("androidapp://com.example.bank", web("com.example.bank")))
    }

    @Test
    fun `an email address as the website names no site`() {
        assertNull(match("", web("gmail.com"), title = "ann@gmail.com"))
    }

    @Test
    fun `an entry the user chose here belongs here`() {
        assertEquals(Match.LINKED, match("other.org", web("shop.test", linked = setOf("x"))))
        assertEquals(Match.LINKED, match("androidapp://a.b", app("a.b", linked = setOf("x"))))
        assertEquals(Match.SAME_HOST, match("shop.test", web("shop.test", linked = setOf("x"))))
    }

    @Test
    fun `the list runs from the surest match to the loosest, then by title`() {
        val entries = listOf(
            record("sister", "youtube.com", "A"),
            record("site", "google.com", "B"),
            record("hostZ", "accounts.google.com", "Z"),
            record("hostC", "accounts.google.com", "c"),
            record("none", "github.com", "A"),
        )
        assertEquals(
            listOf("hostC", "hostZ", "site", "sister"),
            matcher.rank(entries, web("accounts.google.com")).map { it.first.id },
        )
    }

    @Test
    fun `an app's login is not for a foreign page inside the app`() {
        val entry = "androidapp://com.example.shop"
        val shop = app("com.example.shop", hosts = setOf("shop.test"))
        assertEquals(Match.SAME_APP, match(entry, shop))
        assertEquals(Match.SAME_APP, match(entry, shop.copy(claimedHost = "login.shop.test")))
        assertNull(match(entry, shop.copy(claimedHost = "evil.test")))
        assertNull(match("shop.test", shop.copy(claimedHost = "evil.test")))
    }

    @Test
    fun `a page an app claims never adds an entry`() {
        assertNull(match("google.com", app("com.example.shop").copy(claimedHost = "google.com")))
    }

    @Test
    fun `an unencrypted page gets only what is saved for it or chosen there`() {
        val page = web("shop.test").copy(cleartext = true)
        assertNull(match("https://shop.test", page))
        assertNull(match("shop.test", page))
        assertEquals(Match.SAME_HOST, match("http://shop.test", page))
        assertEquals(Match.SAME_HOST, match("http://shop.test", web("shop.test")))
        assertEquals(Match.LINKED, match("https://shop.test", page.copy(linkedIds = setOf("x"))))
        val shown = app("com.example.shop", hosts = setOf("shop.test")).copy(claimedHost = "shop.test", cleartext = true)
        assertNull(match("https://shop.test", shown))
        assertNull(match("androidapp://com.example.shop", shown))
    }

    @Test
    fun `a choice does not make an entry the place's own`() {
        val chosen = web("shop.test", linked = setOf("x"))
        assertNull(matcher.matchAddress(record("x", "other.org"), chosen))
        // The choice outranks this address, and leaves it true.
        assertEquals(Match.LINKED, match("mail.shop.test", chosen))
        assertEquals(Match.SAME_SITE, matcher.matchAddress(record("x", "mail.shop.test"), chosen))
    }
}
