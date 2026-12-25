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
    fun `picks stored by 1_11_0 are deleted, not read`() {
        // The 1.11.0 store: same key scheme, a file of its own.
        context.getSharedPreferences("vaultly_remembered_choices", Context.MODE_PRIVATE).edit()
            .putString(RememberedChoices.hash(google), "alice").commit()
        val legacy = File(context.applicationInfo.dataDir, "shared_prefs/vaultly_remembered_choices.xml")

        val choices = RememberedChoices(context)

        assertTrue(choices.of(google).isEmpty())
        assertFalse(legacy.exists())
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
    fun `the single id 1_12_0 stored is still read`() {
        context.getSharedPreferences("vaultly_last_used", Context.MODE_PRIVATE).edit()
            .putString(RememberedChoices.hash(google), "alice").commit()
        assertEquals(listOf("alice"), RememberedChoices(context).of(google))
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
