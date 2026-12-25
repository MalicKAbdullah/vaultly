package dev.abdullah.vaultkey.fill

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.io.File

@RunWith(RobolectricTestRunner::class)
class RememberedChoicesTest {
    private val context: Context = ApplicationProvider.getApplicationContext()
    private val google = RequestTarget.Web("accounts.google.com", "com.android.chrome")

    @Test
    fun `a stored pick that was not made as a link is not one`() {
        for (name in listOf("vaultly_remembered_choices", "vaultly_last_used")) {
            context.getSharedPreferences(name, Context.MODE_PRIVATE).edit()
                .putString(RememberedChoices.hash(google), "alice").commit()

            assertTrue(RememberedChoices(context).of(google).isEmpty())
            assertFalse(File(context.applicationInfo.dataDir, "shared_prefs/$name.xml").exists())
        }
    }

    @Test
    fun `choices are kept for the same target, newest first`() {
        val choices = RememberedChoices(context)
        choices.put(google, "carol")
        choices.put(google, "alice")
        choices.put(google, "carol")
        assertEquals(listOf("carol", "alice"), RememberedChoices(context).of(google))
        assertTrue(choices.of(RequestTarget.Web("github.com", "com.android.chrome")).isEmpty())
    }

    @Test
    fun `a choice can be taken back`() {
        val choices = RememberedChoices(context)
        choices.put(google, "carol")
        choices.forget(google, "carol")
        assertTrue(choices.of(google).isEmpty())
    }

    @Test
    fun `a choice holds for the page an app shows, not for its other pages`() {
        val choices = RememberedChoices(context)
        val browser = RequestTarget.App("com.example.browser", "AA", WebPage("shop.test", cleartext = false))
        choices.put(browser, "a")
        assertEquals(listOf("a"), choices.of(browser))
        assertTrue(choices.of(browser.copy(claimedPage = WebPage("other.test", cleartext = false))).isEmpty())
        assertTrue(choices.of(browser.copy(claimedPage = null)).isEmpty())
    }

    @Test
    fun `a choice on an encrypted page does not hold on the unencrypted one`() {
        val choices = RememberedChoices(context)
        choices.put(google, "a")
        assertTrue(choices.of(google.copy(cleartext = true)).isEmpty())
    }

    @Test
    fun `an app signed by someone else does not inherit choices`() {
        val app = RequestTarget.App("com.example.shop", "AA", null)
        val choices = RememberedChoices(context)
        choices.put(app, "a")
        assertTrue(choices.of(app.copy(certSha256 = "BB")).isEmpty())
        assertEquals(64, RememberedChoices.hash(app).length)
    }
}
