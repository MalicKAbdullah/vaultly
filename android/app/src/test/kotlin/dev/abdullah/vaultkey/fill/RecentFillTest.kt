package dev.abdullah.vaultkey.fill

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class RecentFillTest {
    private var now = 1_000L
    private val shop = RequestTarget.Web("shop.test", "com.android.chrome")
    private val email = LoginFields(listOf("mail"), emptyList(), emptyList())
    private val password = LoginFields(emptyList(), listOf("pw"), emptyList())

    @Before fun setUp() {
        RecentFill.clock = { now }
    }

    @Test
    fun `the same step of the same page is asking again`() {
        RecentFill.mark(shop, email)
        assertTrue(RecentFill.covers(shop, email))
    }

    @Test
    fun `the next step or another page is not`() {
        RecentFill.mark(shop, email)
        assertFalse(RecentFill.covers(shop, password))
        assertFalse(RecentFill.covers(RequestTarget.Web("other.test", "com.android.chrome"), email))
    }

    @Test
    fun `it lapses with the sign-in`() {
        RecentFill.mark(shop, email)
        now += FillSession.LIFETIME_MS
        assertFalse(RecentFill.covers(shop, email))
    }
}
