package dev.abdullah.vaultkey.fill

import android.app.Activity
import android.view.View
import android.view.autofill.AutofillId
import dev.abdullah.vaultkey.bundledSites
import dev.abdullah.vaultkey.vault.VaultRecord
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.shadows.ShadowLooper

@RunWith(RobolectricTestRunner::class)
class FillAnswerTest {
    private val page = RequestTarget.Web("shop.test", "com.android.chrome")

    @After fun tearDown() = FillSession.wipe()

    private fun fill(id: String, usernames: Boolean, passwords: Boolean) {
        val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
        val field = listOf(View(activity).autofillId)
        val none = emptyList<AutofillId>()
        val fields = LoginFields(if (usernames) field else none, if (passwords) field else none, none)
        val record = VaultRecord(id, id, "$id@x.test", "pw", listOf("shop.test"), "login", null, false)
        FillAnswer.login(activity, page, fields, record, belongsHere = true)
        ShadowLooper.runUiThreadTasksIncludingDelayedTasks()
    }

    @Test
    fun `picking another account ends the one kept ready`() {
        FillSession.arm(
            null, "a", "a", "a".toCharArray(), "pw".toCharArray(), null,
            SessionScope.begunOn(page, listOf("shop.test"), bundledSites),
        )
        assertEquals("a", FillSession.liveEntryId())
        // The password is the last step for b, so b has nothing to stay ready for.
        fill("b", usernames = false, passwords = true)
        assertNull(FillSession.liveEntryId())
    }
}
