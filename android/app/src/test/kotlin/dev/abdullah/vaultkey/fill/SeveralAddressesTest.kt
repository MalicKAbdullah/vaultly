package dev.abdullah.vaultkey.fill

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import dev.abdullah.vaultkey.bundledSites
import dev.abdullah.vaultkey.vault.EntryMatcher
import dev.abdullah.vaultkey.vault.Match
import dev.abdullah.vaultkey.vault.MatchTarget
import dev.abdullah.vaultkey.vault.VaultRecord
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** A login saved for several sites and apps reaches each of them and nothing more. */
@RunWith(RobolectricTestRunner::class)
class SeveralAddressesTest {
    private val context: Context = ApplicationProvider.getApplicationContext()
    private val matcher = EntryMatcher(bundledSites)
    private val shop = "com.example.shop"

    private fun record(vararg urls: String) =
        VaultRecord("e", "Shop", "me", "pw", urls.toList(), "login", null, false)

    private val both = record("shop.test", "other.test", "androidapp://$shop")

    private fun web(host: String, cleartext: Boolean = false) = MatchTarget(host, null, cleartext = cleartext)
    private fun showing(pkg: String, host: String, chosen: Set<String> = emptySet()) =
        MatchTarget(null, pkg, claimedHost = host, appChosenIds = chosen)

    @Before fun setUp() = FillSession.wipe()

    @After fun tearDown() = FillSession.wipe()

    @Test
    fun `it belongs to each of its sites and apps`() {
        assertEquals(Match.SAME_HOST, matcher.match(both, web("shop.test")))
        assertEquals(Match.SAME_HOST, matcher.match(both, web("other.test")))
        assertEquals(Match.SAME_APP, matcher.match(both, MatchTarget(null, shop)))
    }

    @Test
    fun `no look-alike of any of its sites is offered it`() {
        for (host in listOf("shop.test.evil.org", "notshop.test", "other.test.co", "othertest.com")) {
            assertNull(host, matcher.match(both, web(host)))
        }
        assertNull(matcher.match(both, MatchTarget(null, "com.example.shop.evil")))
    }

    @Test
    fun `http is judged address by address`() {
        val mixed = record("http://router.test", "shop.test")
        assertEquals(Match.SAME_HOST, matcher.match(mixed, web("router.test", cleartext = true)))
        assertNull(matcher.match(mixed, web("shop.test", cleartext = true)))
    }

    @Test
    fun `an app showing a listed website needs to be one the user chose the login in`() {
        assertNull(matcher.match(both, showing(shop, "shop.test")))
        assertEquals(Match.SAME_APP, matcher.match(both, showing(shop, "shop.test", chosen = setOf("e"))))
        // Listed, never filled by itself.
        val plan = FillPlan.login(
            listOf(both), showing(shop, "shop.test", chosen = setOf("e")), matcher, null,
            LoginFields(listOf(1), listOf(2), emptyList()), askedAgain = false,
        )
        assertEquals(FillPlan.Choose(listOf(both)), plan)
    }

    @Test
    fun `an app that is not on the entry gets nothing for claiming a listed website`() {
        assertNull(matcher.match(both, showing("com.evil.app", "shop.test")))
        assertNull(matcher.match(both, showing("com.evil.app", "shop.test", chosen = setOf("e"))))
    }

    @Test
    fun `a listed app claiming an unlisted website gets nothing`() {
        assertNull(matcher.match(both, showing(shop, "evil.test", chosen = setOf("e"))))
        assertNull(matcher.match(both, showing(shop, "shop.test.evil.org", chosen = setOf("e"))))
    }

    // Before Android 12 no site vouches for an app, so only the user's choice is under test.
    @Config(sdk = [30])
    @Test
    fun `the choice in the app counts only for the signer it was made with`() {
        val choices = RememberedChoices(context)
        choices.put(RequestTarget.App(shop, "AA", null), "e")
        fun facts(cert: String) = FillTargets.facts(
            context, RequestTarget.App(shop, cert, WebPage("shop.test", cleartext = false)),
        )

        assertEquals(setOf("e"), facts("AA").appChosenIds)
        assertEquals(emptySet<String>(), facts("BB").appChosenIds)
    }

    private val chromeOnShop = RequestTarget.Web("shop.test", "com.android.chrome")

    private fun arm(target: RequestTarget, urls: List<String>) = FillSession.arm(
        null, "e", "me", "me".toCharArray(), "pw".toCharArray(), null,
        SessionScope.begunOn(target, urls, bundledSites),
    )

    @Test
    fun `a pick on one site does not stay ready for the entry's other sites or apps`() {
        arm(chromeOnShop, both.urls)

        assertNotNull(FillSession.current(RequestTarget.Web("account.shop.test", "com.android.chrome")))
        assertNull(FillSession.current(RequestTarget.Web("other.test", "com.android.chrome")))
        assertNull(FillSession.current(RequestTarget.App(shop, "AA", null)))
        assertNull(FillSession.current(RequestTarget.App(shop, "AA", WebPage("shop.test", cleartext = false))))
    }

    @Test
    fun `a pick in an app stays in that app when the entry has several websites`() {
        arm(RequestTarget.App(shop, "AA", null), both.urls)

        assertNotNull(FillSession.current(RequestTarget.App(shop, "AA", null)))
        assertNull(FillSession.current(RequestTarget.App(shop, "BB", null)))
        assertNull(FillSession.current(chromeOnShop))
        assertNull(FillSession.current(RequestTarget.App("com.example.other", "AA", null)))
    }

    @Test
    fun `a pick of an unrelated entry reaches only the page it was made on`() {
        arm(RequestTarget.Web("elsewhere.test", "com.android.chrome"), both.urls)

        assertNotNull(FillSession.current(RequestTarget.Web("elsewhere.test", "com.android.chrome")))
        assertNull(FillSession.current(chromeOnShop))
    }
}
