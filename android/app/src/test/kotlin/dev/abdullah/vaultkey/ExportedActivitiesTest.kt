package dev.abdullah.vaultkey

import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import androidx.test.core.app.ApplicationProvider
import dev.abdullah.vaultkey.fill.FillSessionActivity
import dev.abdullah.vaultkey.fill.FillUnlockActivity
import dev.abdullah.vaultkey.fill.NeverOfferActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner

/** What another app can start may not answer a request for a login. */
@RunWith(RobolectricTestRunner::class)
class ExportedActivitiesTest {
    private val context: Context = ApplicationProvider.getApplicationContext()

    @Test
    fun `only the launcher activity can be started by other apps`() {
        val exported = context.packageManager
            .getPackageInfo(context.packageName, PackageManager.GET_ACTIVITIES).activities!!
            .filter { it.exported && it.permission == null && it.name.startsWith("dev.abdullah.") }
        assertEquals(listOf(MainActivity::class.java.name), exported.map { it.name })
    }

    @Test
    fun `the activities that read a request are Vaultly's own`() {
        for (activity in listOf(
            AutofillRequestActivity::class.java, FillUnlockActivity::class.java,
            FillSessionActivity::class.java, NeverOfferActivity::class.java, CredentialProviderActivity::class.java,
        )) {
            assertFalse(activity.name, context.packageManager.getActivityInfo(ComponentName(context, activity), 0).exported)
        }
    }

    @Test
    fun `the launcher activity has no request to read, answer or save`() {
        val channel = AutofillChannel(Robolectric.buildActivity(Activity::class.java).get())
        for (method in listOf("getPendingRequest", "planFill", "complete", "useNewPassword", "neverOfferHere", "cancel", "pendingSave", "finishSave")) {
            var refused = false
            channel.onMethodCall(
                MethodCall(method, null),
                object : MethodChannel.Result {
                    override fun success(result: Any?) = error("$method answered")
                    override fun error(code: String, message: String?, details: Any?) = error("$method answered")
                    override fun notImplemented() { refused = true }
                },
            )
            assertEquals(method, true, refused)
        }
    }
}
