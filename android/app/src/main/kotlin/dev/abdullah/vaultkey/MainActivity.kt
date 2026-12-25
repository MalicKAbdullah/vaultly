package dev.abdullah.vaultkey

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import android.view.autofill.AutofillId
import android.view.autofill.AutofillManager
import dev.abdullah.vaultkey.fill.AppLabel
import dev.abdullah.vaultkey.fill.ChromeAutofill
import dev.abdullah.vaultkey.fill.DatasetFactory
import dev.abdullah.vaultkey.fill.FillAnswer
import dev.abdullah.vaultkey.fill.FillPlan
import dev.abdullah.vaultkey.fill.FillRequestIntents
import dev.abdullah.vaultkey.fill.FillSession
import dev.abdullah.vaultkey.fill.FillSessionChannel
import dev.abdullah.vaultkey.fill.FillTargets
import dev.abdullah.vaultkey.fill.FixTarget
import dev.abdullah.vaultkey.fill.FormKind
import dev.abdullah.vaultkey.fill.LoginFields
import dev.abdullah.vaultkey.fill.MatchChannel
import dev.abdullah.vaultkey.fill.PendingSave
import dev.abdullah.vaultkey.fill.RecentFill
import dev.abdullah.vaultkey.fill.RememberedChoices
import dev.abdullah.vaultkey.fill.RequestTarget
import dev.abdullah.vaultkey.fill.SectionValues
import dev.abdullah.vaultkey.print.EmergencyKitPrinter
import dev.abdullah.vaultkey.vault.EntryMatcher
import dev.abdullah.vaultkey.vault.Sites
import dev.abdullah.vaultkey.vault.VaultFileReader
import dev.abdullah.vaultkey.vault.VaultRecord
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.Executors

// FlutterFragmentActivity is required by local_auth (biometric prompt).
class MainActivity : FlutterFragmentActivity() {

    companion object {
        const val EXTRA_AUTOFILL = "vaultly_autofill"
        const val EXTRA_SAVE = "vaultly_save"

        private const val CHANNEL = "vaultly/autofill"
    }

    /** Fill request this activity was launched to answer, when any. */
    private lateinit var target: RequestTarget
    private lateinit var fields: LoginFields<AutofillId>
    private var form = FormKind.LOGIN
    private var roles: List<Pair<String, AutofillId>> = emptyList()
    private val worker = Executors.newSingleThreadExecutor()
    private var isAutofillFlow = false
    private var isSaveFlow = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Block screenshots and hide vault contents in the recents preview.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        readAutofillIntent(intent)
    }

    override fun onDestroy() {
        // A save the user walked away from must not leave the captured
        // password behind in memory.
        if (isFinishing && isSaveFlow) PendingSave.clear()
        worker.shutdown()
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        readAutofillIntent(intent)
    }

    private fun readAutofillIntent(intent: Intent?) {
        if (intent?.getBooleanExtra(EXTRA_SAVE, false) == true) isSaveFlow = true
        if (intent == null || !intent.getBooleanExtra(EXTRA_AUTOFILL, false)) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        isAutofillFlow = true
        target = FillRequestIntents.target(intent)
        fields = FillRequestIntents.fields(intent)
        form = FillRequestIntents.form(intent)
        roles = FillRequestIntents.roles(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BiometricKeyVault.CHANNEL)
            .setMethodCallHandler(BiometricKeyVault(this))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CredentialChannel.CHANNEL)
            .setMethodCallHandler(CredentialChannel(this))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, FillSessionChannel.CHANNEL)
            .setMethodCallHandler(FillSessionChannel(this))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MatchChannel.CHANNEL)
            .setMethodCallHandler(MatchChannel(this))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, EmergencyKitPrinter.CHANNEL)
            .setMethodCallHandler(EmergencyKitPrinter(this))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getPendingRequest" -> result.success(pendingRequest())
                    "planFill" -> planFill(call.argument<String>("entries")!!, result)
                    "complete" -> {
                        completeAutofill(
                            VaultFileReader.record(JSONObject(call.argument<String>("entry")!!)),
                            remember = call.argument<Boolean>("remember")!!,
                        )
                        result.success(null)
                    }
                    "cancel" -> {
                        cancelAutofill()
                        result.success(null)
                    }
                    "pendingSave" -> result.success(pendingSave())
                    "finishSave" -> {
                        finishSave(call.argument<String>("message"), call.argument<String>("entryId"))
                        result.success(null)
                    }
                    "isSupported" -> result.success(isAutofillSupported())
                    "isEnabled" -> result.success(isVaultlyAutofillEnabled())
                    "openSettings" -> result.success(openAutofillSettings())
                    "browsersNotUsingAutofill" -> result.success(ChromeAutofill.browsersIgnoringServices(this))
                    "openBrowserSettings" -> result.success(ChromeAutofill.openSettings(this, call.argument<String>("package")!!))
                    "forgetFillState" -> {
                        RememberedChoices(this).clear()
                        FillSession.wipe()
                        FixTarget.end()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun pendingSave(): Map<String, Any?>? {
        if (!isSaveFlow) return null
        val capture = PendingSave.get() ?: return null
        return mapOf(
            "username" to String(capture.username),
            "password" to String(capture.password),
            "host" to (capture.target as? RequestTarget.Web)?.host,
            "package" to (capture.target as? RequestTarget.App)?.packageName,
            "sourceName" to capture.sourceName,
            "fixEntryId" to capture.fixEntryId,
        )
    }

    /** Ends the save: links [entryId], the entry that holds the login now, to the page; drops the held login and closes Vaultly, back to the page. */
    private fun finishSave(message: String?, entryId: String?) {
        isSaveFlow = false
        // The user just signed in here with this very login.
        val capture = PendingSave.get()
        if (entryId != null && capture != null) RememberedChoices(this).put(capture.target, entryId)
        PendingSave.clear()
        if (message != null) android.widget.Toast.makeText(this, message, android.widget.Toast.LENGTH_SHORT).show()
        finish()
    }

    private fun pendingRequest(): Map<String, Any?>? {
        if (!isAutofillFlow) return null
        return mapOf(
            "targetLabel" to when (val t = target) {
                is RequestTarget.Web -> t.host
                is RequestTarget.App -> AppLabel.of(this, t.packageName)
            },
            "form" to form.name,
        )
    }

    /**
     * What to do with the unlocked vault: [entriesJson] is every entry, and
     * the answer names the entry to fill without asking, if there is one,
     * the entries that belong here in order, and all that could answer.
     */
    private fun planFill(entriesJson: String, result: MethodChannel.Result) {
        worker.execute {
            val json = JSONArray(entriesJson)
            val records = List(json.length()) { VaultFileReader.record(json.getJSONObject(it)) }
            val answerable = records.filter {
                if (form == FormKind.LOGIN) FillPlan.canAnswer(it, fields) else FillPlan.canAnswer(it, form)
            }
            val plan = if (form == FormKind.LOGIN) {
                FillPlan.login(
                    records,
                    FillTargets.facts(this, target),
                    EntryMatcher(Sites.get(this)),
                    lastUsedId = RememberedChoices(this).of(target).firstOrNull(),
                    fields,
                    askedAgain = RecentFill.covers(target, fields) || FillSession.current(target) != null,
                )
            } else {
                FillPlan.section(records, form)
            }
            val answer = mapOf(
                "fill" to (plan as? FillPlan.Fill)?.record?.id,
                "ranked" to (plan as? FillPlan.Choose)?.ranked.orEmpty().map { it.id },
                "answerable" to answerable.map { it.id },
            )
            runOnUiThread { result.success(answer) }
        }
    }

    /**
     * Fills the request's fields from the picked entry, as the fingerprint
     * sheet does. The answer reaches the page through [FillUnlockActivity]'s
     * FORWARD_RESULT when it handed off here. [remember] makes the entry
     * belong to the page or app from now on.
     */
    private fun completeAutofill(record: VaultRecord, remember: Boolean) {
        check(isAutofillFlow) { "No fill request is pending" }
        isAutofillFlow = false
        if (form != FormKind.LOGIN) {
            val values = SectionValues.of(form, record.card, record.identity, roles)
            return FillAnswer.give(this, DatasetFactory.filled(this, "Vaultly", values))
        }
        if (remember) RememberedChoices(this).put(target, record.id)
        FillAnswer.login(this, target, fields, record, belongsHere = remember)
    }

    private fun cancelAutofill() {
        if (!isAutofillFlow) return
        isAutofillFlow = false
        setResult(Activity.RESULT_CANCELED)
        finish()
    }

    private fun isAutofillSupported(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return getSystemService(AutofillManager::class.java)?.isAutofillSupported ?: false
    }

    private fun isVaultlyAutofillEnabled(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return getSystemService(AutofillManager::class.java)
            ?.hasEnabledAutofillServices() ?: false
    }

    private fun openAutofillSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return try {
            startActivity(
                Intent(Settings.ACTION_REQUEST_SET_AUTOFILL_SERVICE).apply {
                    data = Uri.parse("package:$packageName")
                },
            )
            true
        } catch (_: Exception) {
            false
        }
    }
}
