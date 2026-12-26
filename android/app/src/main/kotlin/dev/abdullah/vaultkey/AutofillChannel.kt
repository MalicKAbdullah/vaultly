package dev.abdullah.vaultkey

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.view.autofill.AutofillManager
import dev.abdullah.vaultkey.fill.AppLabel
import dev.abdullah.vaultkey.fill.ChromeAutofill
import dev.abdullah.vaultkey.fill.FillSession
import dev.abdullah.vaultkey.fill.FixTarget
import dev.abdullah.vaultkey.fill.NeverOffer
import dev.abdullah.vaultkey.fill.RememberedChoices
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * `vaultly/autofill`: whether Vaultly is the autofill service, the system
 * screens to turn it on, and, inside [AutofillRequestActivity] only, the
 * request being answered ([session]). Without one there is no request to
 * read and nothing that hands a login out.
 */
class AutofillChannel(
    private val activity: Activity,
    private val session: AutofillRequestSession? = null,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "vaultly/autofill"
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> result.success(isAutofillSupported())
            "isEnabled" -> result.success(isVaultlyAutofillEnabled())
            "openSettings" -> result.success(openAutofillSettings())
            "browsersNotUsingAutofill" -> result.success(ChromeAutofill.browsersIgnoringServices(activity))
            "openBrowserSettings" ->
                result.success(ChromeAutofill.openSettings(activity, call.argument<String>("package")!!))
            "forgetFillState" -> {
                RememberedChoices(activity).clear()
                NeverOffer(activity).clear()
                FillSession.wipe()
                FixTarget.end()
                result.success(null)
            }
            "neverOffered" -> result.success(
                NeverOffer(activity).places().map { place ->
                    mapOf(
                        "key" to place.key,
                        "host" to place.host,
                        "app" to place.packageName?.let { AppLabel.of(activity, it) },
                    )
                },
            )
            "offerAgain" -> {
                NeverOffer(activity).remove(call.argument<String>("key")!!)
                result.success(null)
            }
            "installedApps" -> result.success(installedApps())
            else -> if (session == null) result.notImplemented() else session.handle(call, result)
        }
    }

    /** The apps on the home screen, to save a login for one: package name to label. */
    private fun installedApps(): Map<String, String> {
        val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val packages = activity.packageManager.queryIntentActivities(launcher, 0)
            .map { it.activityInfo.packageName }
        return (packages.toSet() - activity.packageName).associateWith { AppLabel.of(activity, it) }
    }

    private fun isAutofillSupported(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return activity.getSystemService(AutofillManager::class.java)?.isAutofillSupported ?: false
    }

    private fun isVaultlyAutofillEnabled(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return activity.getSystemService(AutofillManager::class.java)
            ?.hasEnabledAutofillServices() ?: false
    }

    private fun openAutofillSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return try {
            activity.startActivity(
                Intent(Settings.ACTION_REQUEST_SET_AUTOFILL_SERVICE).apply {
                    data = Uri.parse("package:${activity.packageName}")
                },
            )
            true
        } catch (_: Exception) {
            false
        }
    }
}
