package dev.abdullah.vaultkey.fill

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class NeverOfferTest {
    private val context: Context = ApplicationProvider.getApplicationContext()
    private val never = NeverOffer(context)

    private fun web(host: String, cleartext: Boolean = false) =
        RequestTarget.Web(host, "com.android.chrome", cleartext)

    private fun app(pkg: String, page: String? = null) =
        RequestTarget.App(pkg, "AA", page?.let { WebPage(it, cleartext = false) })

    @Test
    fun `a site is that one host`() {
        never.add(web("shop.test"))

        assertTrue(NeverOffer(context).covers(web("shop.test")))
        assertTrue(never.covers(web("shop.test", cleartext = true)))
        assertFalse(never.covers(web("account.shop.test")))
        assertFalse(never.covers(web("notshop.test")))
        assertFalse(never.covers(app("com.example.browser", "shop.test")))
    }

    @Test
    fun `an app covers its own screens and every page it shows`() {
        never.add(app("com.example.shop"))

        assertTrue(never.covers(app("com.example.shop")))
        assertTrue(never.covers(app("com.example.shop", "pay.test")))
        assertFalse(never.covers(app("com.example.shop2")))
    }

    @Test
    fun `a page inside an app covers only that page there`() {
        never.add(app("com.example.browser", "news.test"))

        assertTrue(never.covers(app("com.example.browser", "news.test")))
        assertFalse(never.covers(app("com.example.browser", "bank.test")))
        assertFalse(never.covers(app("com.example.browser")))
        assertFalse(never.covers(web("news.test")))
    }

    @Test
    fun `the list names each place and lets it go`() {
        never.add(web("shop.test"))
        never.add(app("com.example.browser", "news.test"))

        val places = never.places()
        assertEquals(
            setOf(Pair("shop.test", null), Pair("news.test", "com.example.browser")),
            places.map { it.host to it.packageName }.toSet(),
        )
        places.forEach { never.remove(it.key) }
        assertTrue(never.places().isEmpty())
        assertFalse(never.covers(web("shop.test")))
    }
}
