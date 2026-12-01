package dev.abdullah.vaultkey.fill

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test

class FixTargetTest {
    private var now = 1_000L
    private val equivalents = EquivalentDomains.parse("""{"groups":[["google.com","youtube.com"]]}""")
    private val chrome = "com.android.chrome"

    @Before fun setUp() {
        FixTarget.clock = { now }
        FixTarget.end()
    }

    @After fun tearDown() = FixTarget.end()

    private fun start(url: String) = FixTarget.start("entry-1", SessionScope.forSite(url, equivalents))

    @Test
    fun `the save request on the entry's site carries the fix`() {
        start("https://www.github.com/login")
        // The page host comes without www., and the change form may be on a subdomain.
        assertEquals("entry-1", FixTarget.entryFor(RequestTarget.Web("github.com", chrome)))
        assertEquals("entry-1", FixTarget.entryFor(RequestTarget.Web("settings.github.com", chrome)))
    }

    @Test
    fun `a sister domain of the entry's site carries the fix`() {
        start("https://accounts.google.com")
        assertEquals("entry-1", FixTarget.entryFor(RequestTarget.Web("myaccount.google.com", chrome)))
    }

    @Test
    fun `another site or an app does not`() {
        start("https://github.com")
        assertNull(FixTarget.entryFor(RequestTarget.Web("gitlab.com", chrome)))
        assertNull(FixTarget.entryFor(RequestTarget.App("com.github.android", "AA", "github.com")))
    }

    @Test
    fun `the fix ends after its lifetime`() {
        start("https://github.com")
        now += FixTarget.LIFETIME_MS
        assertNull(FixTarget.entryFor(RequestTarget.Web("github.com", chrome)))
        now -= FixTarget.LIFETIME_MS
        assertNull(FixTarget.entryFor(RequestTarget.Web("github.com", chrome)))
    }

    @Test
    fun `ending the fix forgets it`() {
        start("https://github.com")
        FixTarget.end()
        assertNull(FixTarget.entryFor(RequestTarget.Web("github.com", chrome)))
    }
}
