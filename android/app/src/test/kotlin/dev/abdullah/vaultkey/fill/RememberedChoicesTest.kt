package dev.abdullah.vaultkey.fill

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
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

        assertNull(choices.get(google))
        assertFalse(legacy.exists())
    }

    @Test
    fun `a new pick is kept for the same target`() {
        val choices = RememberedChoices(context)
        choices.put(google, "carol")
        assertEquals("carol", RememberedChoices(context).get(google))
        assertNull(choices.get(RequestTarget.Web("github.com", "com.android.chrome")))
    }
}
