package dev.abdullah.vaultkey.fill

import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.view.WindowManager
import android.view.autofill.AutofillId
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class FillRequestIntentsTest {
    private val context: Context = ApplicationProvider.getApplicationContext()
    private val none = LoginFields<AutofillId>(emptyList(), emptyList(), emptyList())

    private fun chip(host: String): PendingIntent = DatasetFactory.authIntent(
        context,
        FillRequestIntents.forRequest(
            context, FillUnlockActivity::class.java, RequestTarget.Web(host, "com.android.chrome"), none,
        ),
    )

    @Test
    fun `a chip from an earlier request keeps its own target`() {
        assertNotEquals(chip("a.test"), chip("b.test"))
        assertNotEquals(chip("a.test"), chip("a.test"))
    }

    @Test
    fun `the target survives the trip`() {
        for (target in listOf(RequestTarget.Web("a.test", "com.android.chrome"), RequestTarget.App("a.b", "AA", null))) {
            val intent = FillRequestIntents.forRequest(context, FillUnlockActivity::class.java, target, none)
            assertEquals(target, FillRequestIntents.target(intent))
            assertEquals(FormKind.LOGIN, FillRequestIntents.form(intent))
        }
    }

    @Test
    fun `the sheet makes room for the keyboard`() {
        val sheet = context.packageManager.getActivityInfo(ComponentName(context, FillUnlockActivity::class.java), 0)
        val adjust = sheet.softInputMode and WindowManager.LayoutParams.SOFT_INPUT_MASK_ADJUST
        // Otherwise the results of a search lie behind the keys.
        assertEquals(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE, adjust)
    }
}
