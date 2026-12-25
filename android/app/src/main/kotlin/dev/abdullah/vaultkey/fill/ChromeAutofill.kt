package dev.abdullah.vaultkey.fill

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri

/**
 * Chrome's own switch for autofill services. Being the phone's autofill
 * service is not enough for Chrome: until the user picks "Autofill using
 * another service" there, Chrome never asks Vaultly and offers its own
 * suggestions, including every email address typed into it before.
 *
 * https://developer.android.com/identity/autofill/autofill-services#chrome
 */
object ChromeAutofill {
    /** Chrome's release channels, as declared under `queries` in the manifest. */
    private val channels = listOf("com.android.chrome", "com.chrome.beta", "com.chrome.dev", "com.chrome.canary")

    private const val STATE = "autofill_third_party_state"
    private const val USES_ITS_OWN = 0

    /** Installed Chrome channels that keep autofill to themselves, package name to label. */
    fun browsersIgnoringServices(context: Context): Map<String, String> =
        channels.filter { keepsAutofillToItself(context, it) }.associateWith { AppLabel.of(context, it) }

    /** False for a channel that is not installed, or too old to have the switch. */
    private fun keepsAutofillToItself(context: Context, chrome: String): Boolean {
        val uri = Uri.Builder().scheme(ContentResolver.SCHEME_CONTENT)
            .authority("$chrome.AutofillThirdPartyModeContentProvider").path("autofill_third_party_mode").build()
        val cursor = context.contentResolver.query(uri, arrayOf(STATE), null, null, null) ?: return false
        return cursor.use { it.moveToFirst() && it.getInt(it.getColumnIndexOrThrow(STATE)) == USES_ITS_OWN }
    }

    /** Opens the Chrome screen with the switch. Returns false when this Chrome has none. */
    fun openSettings(activity: Activity, chrome: String): Boolean = try {
        activity.startActivity(
            Intent(Intent.ACTION_APPLICATION_PREFERENCES)
                .addCategory(Intent.CATEGORY_DEFAULT)
                .addCategory(Intent.CATEGORY_APP_BROWSER)
                .addCategory(Intent.CATEGORY_PREFERENCE)
                .setPackage(chrome),
        )
        true
    } catch (_: ActivityNotFoundException) {
        false
    }
}
