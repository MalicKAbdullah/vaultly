package dev.abdullah.vaultkey

import android.app.Activity
import android.view.autofill.AutofillId
import android.widget.Toast
import dev.abdullah.vaultkey.fill.DatasetFactory
import dev.abdullah.vaultkey.fill.FillAnswer
import dev.abdullah.vaultkey.fill.FillPlan
import dev.abdullah.vaultkey.fill.FillRequestIntents
import dev.abdullah.vaultkey.fill.FillSession
import dev.abdullah.vaultkey.fill.FillTargets
import dev.abdullah.vaultkey.fill.FormKind
import dev.abdullah.vaultkey.fill.LoginFields
import dev.abdullah.vaultkey.fill.NeverOfferActivity
import dev.abdullah.vaultkey.fill.PendingSave
import dev.abdullah.vaultkey.fill.RecentFill
import dev.abdullah.vaultkey.fill.RememberedChoices
import dev.abdullah.vaultkey.fill.RequestTarget
import dev.abdullah.vaultkey.fill.SectionValues
import dev.abdullah.vaultkey.fill.TargetLabel
import dev.abdullah.vaultkey.vault.EntryMatcher
import dev.abdullah.vaultkey.vault.Sites
import dev.abdullah.vaultkey.vault.VaultFileReader
import dev.abdullah.vaultkey.vault.VaultRecord
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.Executors

/**
 * The one autofill request [AutofillRequestActivity] was launched for: a
 * form to fill, or a submitted login to save. Its intent is believed as it
 * is, which holds only because no other app can start that activity.
 */
class AutofillRequestSession(private val activity: AutofillRequestActivity) {

    private class Fill(
        val target: RequestTarget,
        val fields: LoginFields<AutofillId>,
        val form: FormKind,
        val roles: List<Pair<String, AutofillId>>,
        /** The fields a generated password goes into; empty unless one was asked for. */
        val newPasswords: List<AutofillId>,
    )

    private val isSaveFlow = activity.intent.action == AutofillRequestActivity.ACTION_SAVE

    /** Null for a save, and once the request is answered. */
    private var fill: Fill? = if (isSaveFlow) null else activity.intent.let {
        Fill(
            FillRequestIntents.target(it), FillRequestIntents.fields(it),
            FillRequestIntents.form(it), FillRequestIntents.roles(it),
            FillRequestIntents.newPasswords(it),
        )
    }
    private val worker = Executors.newSingleThreadExecutor()

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getPendingRequest" -> result.success(pendingRequest())
            "planFill" -> planFill(call.argument<String>("entries")!!, result)
            "complete" -> {
                complete(
                    VaultFileReader.record(JSONObject(call.argument<String>("entry")!!)),
                    remember = call.argument<Boolean>("remember")!!,
                )
                result.success(null)
            }
            "useNewPassword" -> {
                useNewPassword(call.argument<String>("password")!!)
                result.success(null)
            }
            "neverOfferHere" -> {
                NeverOfferActivity.confirm(activity, checkNotNull(fill) { "No fill request is pending" }.target)
                cancel()
                result.success(null)
            }
            "cancel" -> {
                cancel()
                result.success(null)
            }
            "pendingSave" -> result.success(pendingSave())
            "finishSave" -> {
                finishSave(call.argument<String>("message"), call.argument<String>("entryId"))
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** The activity is going away; [finishing] when for good. */
    fun close(finishing: Boolean) {
        // A save the user walked away from must not leave the captured
        // password behind in memory.
        if (finishing && isSaveFlow) PendingSave.clear()
        worker.shutdown()
    }

    private fun pendingRequest(): Map<String, Any?>? = fill?.let {
        mapOf(
            "targetLabel" to TargetLabel.of(activity, it.target),
            "form" to it.form.name,
            "cleartext" to it.target.cleartext,
            "newPassword" to it.newPasswords.isNotEmpty(),
        )
    }

    /** Puts the generated [password] into the page's new-password fields. Saving follows the submit. */
    private fun useNewPassword(password: String) {
        val request = checkNotNull(fill) { "No fill request is pending" }
        fill = null
        FillAnswer.give(activity, DatasetFactory.filled(activity, "Vaultly", request.newPasswords.associateWith { password }))
    }

    /**
     * What to do with the unlocked vault: [entriesJson] is every entry, and
     * the answer names the entry to fill without asking, if there is one,
     * the entries that belong here in order, and all that could answer.
     */
    private fun planFill(entriesJson: String, result: MethodChannel.Result) {
        val request = checkNotNull(fill) { "No fill request is pending" }
        worker.execute {
            val json = JSONArray(entriesJson)
            val records = List(json.length()) { VaultFileReader.record(json.getJSONObject(it)) }
            val isLogin = request.form == FormKind.LOGIN
            val answerable = records.filter {
                if (isLogin) FillPlan.canAnswer(it, request.fields) else FillPlan.canAnswer(it, request.form)
            }
            val plan = if (isLogin) {
                FillPlan.login(
                    records,
                    FillTargets.facts(activity, request.target),
                    EntryMatcher(Sites.get(activity)),
                    lastUsedId = RememberedChoices(activity).of(request.target).firstOrNull(),
                    request.fields,
                    askedAgain = RecentFill.covers(request.target, request.fields) ||
                        FillSession.current(request.target) != null,
                )
            } else {
                FillPlan.section(records, request.form)
            }
            val answer = mapOf(
                "fill" to (plan as? FillPlan.Fill)?.record?.id,
                "ranked" to (plan as? FillPlan.Choose)?.ranked.orEmpty().map { it.id },
                "answerable" to answerable.map { it.id },
            )
            activity.runOnUiThread { result.success(answer) }
        }
    }

    /**
     * Fills the request's fields from the picked entry, as the fingerprint
     * sheet does. The answer reaches the page through `FillUnlockActivity`'s
     * FORWARD_RESULT when it handed off here. [remember] makes the entry
     * belong to the page or app from now on.
     */
    private fun complete(record: VaultRecord, remember: Boolean) {
        val request = checkNotNull(fill) { "No fill request is pending" }
        fill = null
        if (request.form != FormKind.LOGIN) {
            val values = SectionValues.of(request.form, record.card, record.identity, request.roles)
            return FillAnswer.give(activity, DatasetFactory.filled(activity, "Vaultly", values))
        }
        if (remember) RememberedChoices(activity).put(request.target, record.id)
        FillAnswer.login(activity, request.target, request.fields, record, belongsHere = remember)
    }

    private fun cancel() {
        if (fill == null) return
        fill = null
        activity.setResult(Activity.RESULT_CANCELED)
        activity.finish()
    }

    private fun pendingSave(): Map<String, Any?>? {
        if (!isSaveFlow) return null
        val capture = PendingSave.get() ?: return null
        val app = capture.target as? RequestTarget.App
        return mapOf(
            "username" to String(capture.username),
            "password" to String(capture.password),
            "host" to (capture.target as? RequestTarget.Web)?.host,
            "package" to app?.packageName,
            "claimedDomain" to app?.claimedPage?.host,
            "cleartext" to capture.target.cleartext,
            "sourceName" to capture.sourceName,
            "fixEntryId" to capture.fixEntryId,
        )
    }

    /** Ends the save: links [entryId], the entry that holds the login now, to the page; drops the held login and closes Vaultly, back to the page. */
    private fun finishSave(message: String?, entryId: String?) {
        // The user just signed in here with this very login.
        val capture = PendingSave.get()
        if (entryId != null && capture != null) RememberedChoices(activity).put(capture.target, entryId)
        PendingSave.clear()
        if (message != null) Toast.makeText(activity, message, Toast.LENGTH_SHORT).show()
        activity.finish()
    }
}
