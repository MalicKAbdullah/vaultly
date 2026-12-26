package dev.abdullah.vaultkey.fill

import dev.abdullah.vaultkey.bundledSites
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class FillSessionTest {
    private var now = 1_000L
    private val chrome = "com.android.chrome"

    private fun web(host: String) = RequestTarget.Web(host, chrome)
    private fun app(pkg: String, cert: String = "AA") = RequestTarget.App(pkg, cert, null)

    @Before fun setUp() {
        FillSession.clock = { now }
        FillSession.wipe()
    }

    @After fun tearDown() = FillSession.wipe()

    private fun arm(begunOn: RequestTarget, url: String = "https://accounts.google.com", totp: Boolean = false) {
        val pw = "secret".toCharArray()
        FillSession.arm(
            null, "e1", "me@x.com", "me@x.com".toCharArray(), pw, null,
            SessionScope.begunOn(begunOn, listOf(url), bundledSites),
        )
    }

    @Test fun `same host is in scope`() {
        arm(web("accounts.google.com"))
        assertNotNull(FillSession.current(web("accounts.google.com")))
    }

    @Test fun `subdomains and the entry's equivalent domains are in scope`() {
        arm(web("accounts.google.com"))
        assertNotNull(FillSession.current(web("mail.google.com")))
        assertNotNull(FillSession.current(web("www.youtube.com")))
    }

    @Test fun `a look-alike is not in scope`() {
        arm(web("accounts.google.com"))
        assertNull(FillSession.current(web("notgoogle.com")))
        assertNull(FillSession.current(web("google.com.evil.org")))
    }

    @Test fun `another customer of the same hosting service is not in scope`() {
        arm(web("ann.github.io"), url = "ann.github.io")
        assertNull(FillSession.current(web("bob.github.io")))
        assertNull(FillSession.current(web("github.io")))
    }

    @Test fun `a web session is not offered to an app`() {
        arm(web("accounts.google.com"))
        assertNull(FillSession.current(app("com.google.android.gm")))
    }

    @Test fun `an app session covers that app and its own site, not another signer`() {
        arm(app("com.example.shop"), url = "shop.example.com")
        assertNotNull(FillSession.current(app("com.example.shop")))
        assertNull(FillSession.current(app("com.example.shop", cert = "BB")))
        assertNotNull(FillSession.current(web("shop.example.com")))
    }

    @Test fun `it expires after two minutes, checked on read`() {
        arm(web("accounts.google.com"))
        now += FillSession.LIFETIME_MS - 1
        assertNotNull(FillSession.current(web("accounts.google.com")))
        now += 1
        assertNull(FillSession.current(web("accounts.google.com")))
        assertNull(FillSession.liveEntryId())
    }

    @Test fun `wipe zeroes the secrets and ends the session`() {
        val pw = "secret".toCharArray()
        val user = "me".toCharArray()
        FillSession.arm(null, "e1", "me", user, pw, null, SessionScope.begunOn(web("a.com"), listOf("a.com"), bundledSites))
        FillSession.wipe()
        assertTrue(pw.all { it == '\u0000' } && user.all { it == '\u0000' })
        assertNull(FillSession.current(web("a.com")))
    }

    @Test fun `arming another entry wipes the first`() {
        val first = "one".toCharArray()
        FillSession.arm(null, "e1", "a", "a".toCharArray(), first, null, SessionScope.begunOn(web("a.com"), listOf("a.com"), bundledSites))
        FillSession.arm(null, "e2", "b", "b".toCharArray(), "two".toCharArray(), null, SessionScope.begunOn(web("b.com"), listOf("b.com"), bundledSites))
        assertTrue(first.all { it == '\u0000' })
        assertEquals("e2", FillSession.liveEntryId())
        assertFalse(FillSession.current(web("a.com")) != null)
    }

    @Test fun `an app session does not follow to another page inside the app`() {
        val shop = app("com.example.shop")
        fun showing(host: String) = shop.copy(claimedPage = WebPage(host, cleartext = false))
        arm(shop, url = "shop.example.com")
        assertNull(FillSession.current(showing("evil.test")))
        assertNotNull(FillSession.current(showing("login.example.com")))
        arm(showing("first.test"), url = "")
        assertNotNull(FillSession.current(showing("first.test")))
        assertNull(FillSession.current(showing("second.test")))
        assertNull(FillSession.current(shop))
        // What an app claims is not a site the session may be used on.
        assertNull(FillSession.current(web("first.test")))
    }

    @Test fun `an encrypted sign-in does not continue on an unencrypted page`() {
        val cleartext = RequestTarget.Web("accounts.google.com", chrome, cleartext = true)
        arm(web("accounts.google.com"))
        assertNull(FillSession.current(cleartext))
        arm(cleartext)
        assertNotNull(FillSession.current(cleartext))
        assertNull(FillSession.current(RequestTarget.Web("youtube.com", chrome, cleartext = true)))
    }
}
