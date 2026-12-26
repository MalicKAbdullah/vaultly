package dev.abdullah.vaultkey

import android.app.Activity
import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.os.CancellationSignal
import android.os.SystemClock
import android.os.Trace
import android.service.autofill.AutofillService
import android.service.autofill.Dataset
import android.service.autofill.FillCallback
import android.service.autofill.FillRequest
import android.service.autofill.FillResponse
import android.service.autofill.SaveCallback
import android.view.autofill.AutofillId
import android.service.autofill.SaveInfo
import android.service.autofill.SaveRequest
import android.util.Log
import androidx.annotation.RequiresApi
import dev.abdullah.vaultkey.fill.AppLabel
import dev.abdullah.vaultkey.fill.AppSigners
import dev.abdullah.vaultkey.fill.BrowserAllowlist
import dev.abdullah.vaultkey.fill.DatasetFactory
import dev.abdullah.vaultkey.fill.FillRequestIntents
import dev.abdullah.vaultkey.fill.FillSession
import dev.abdullah.vaultkey.fill.FormKind
import dev.abdullah.vaultkey.fill.LoginFields
import dev.abdullah.vaultkey.fill.NeverOffer
import dev.abdullah.vaultkey.fill.NeverOfferActivity
import dev.abdullah.vaultkey.fill.SubmittedValue
import dev.abdullah.vaultkey.fill.ParsedForm
import dev.abdullah.vaultkey.fill.InlineChips
import dev.abdullah.vaultkey.fill.PendingSave
import dev.abdullah.vaultkey.fill.FillSessionActivity
import dev.abdullah.vaultkey.fill.FillUnlockActivity
import dev.abdullah.vaultkey.fill.FixTarget
import dev.abdullah.vaultkey.fill.FormDump
import dev.abdullah.vaultkey.fill.FormParser
import dev.abdullah.vaultkey.fill.RequestTarget
import dev.abdullah.vaultkey.fill.ViewFieldNode
import dev.abdullah.vaultkey.vault.VaultKeyWrap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Vaultly as an Android autofill provider.
 *
 * On a fill request we parse what the focused field belongs to and answer
 * with chips that hold no values: tapping "Vaultly" opens
 * [FillUnlockActivity] (or [AutofillRequestActivity] without a fingerprint key), which
 * unlocks, settles on an entry and returns the values as the
 * authentication result. A field Vaultly has nothing for gets no answer.
 *
 * Requests are answered on one background thread, so parsing a large page
 * never holds up the service's main thread.
 *
 * A login page also carries a SaveInfo: after the user submits, the system
 * offers to save and [onSaveRequest] hands the captured login to the app,
 * which owns every vault write.
 */
@RequiresApi(Build.VERSION_CODES.O)
class VaultlyAutofillService : AutofillService() {

    private lateinit var worker: ExecutorService

    override fun onCreate() {
        super.onCreate()
        worker = Executors.newSingleThreadExecutor()
    }

    override fun onConnected() {
        // Parse the browser allowlist before the first request needs it.
        worker.execute { BrowserAllowlist.get(this) }
    }

    override fun onDestroy() {
        worker.shutdownNow()
        super.onDestroy()
    }

    override fun onFillRequest(
        request: FillRequest,
        cancellationSignal: CancellationSignal,
        callback: FillCallback,
    ) {
        worker.execute {
            if (cancellationSignal.isCanceled) return@execute
            val started = SystemClock.elapsedRealtimeNanos()
            Trace.beginSection("vaultly.fill.request")
            val response = try {
                respond(request)
            } finally {
                Trace.endSection()
            }
            if (cancellationSignal.isCanceled) return@execute
            callback.onSuccess(response)
            if (Log.isLoggable(TIMING_TAG, Log.DEBUG)) {
                val micros = (SystemClock.elapsedRealtimeNanos() - started) / 1_000
                Log.d(TIMING_TAG, "onFillRequest answered in $micros µs")
            }
        }
    }

    private fun respond(request: FillRequest): FillResponse? {
        val context = request.fillContexts.lastOrNull() ?: return null
        val structure = context.structure
        val clientPackage = structure.activityComponent.packageName
        // Never offer to fill our own screens.
        if (clientPackage == packageName) return null

        val roots = ViewFieldNode.roots(structure)
        FormDump.log(this, roots)
        val focusedId = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) context.focusedId else null
        val explicit = request.flags and FillRequest.FLAG_MANUAL_REQUEST != 0
        val parsed = FormParser.parse(roots, explicit) {
            if (focusedId != null) it.autofillId == focusedId else it.isFocused
        } ?: return null

        val target = RequestTarget.resolve(
            packageName = clientPackage,
            signers = AppSigners.of(this, clientPackage),
            page = parsed.page,
            allowlist = BrowserAllowlist.get(this),
        )
        // Asked for from the field's own menu, Vaultly answers anyway.
        if (!explicit && NeverOffer(this).covers(target)) return null
        return if (parsed.kind == FormKind.LOGIN) {
            respondWithLogin(request, parsed, target)
        } else {
            respondWithSection(request, parsed, target)
        }
    }

    /** The chips for the login fields, and the offer to save what the user submits in them. */
    private fun respondWithLogin(request: FillRequest, parsed: ParsedForm<ViewFieldNode>, target: RequestTarget): FillResponse? {
        val fields = parsed.login.map { it.autofillId!! }
        val saveInfo = saveInfo(parsed, target)
        // A password is offered only where Vaultly can save it afterwards.
        val newPasswords = if (saveInfo == null) emptyList() else parsed.newPasswords.map { it.autofillId!! }
        if (fields.all.isEmpty() && saveInfo == null) return null
        val response = FillResponse.Builder()
        addLoginChips(response, InlineChips.of(this, request), target, fields, newPasswords)
        if (saveInfo != null) response.setSaveInfo(saveInfo)
        return response.build()
    }

    private fun addLoginChips(
        response: FillResponse.Builder,
        chips: InlineChips?,
        target: RequestTarget,
        fields: LoginFields<AutofillId>,
        newPasswords: List<AutofillId>,
    ) {
        var datasets = 0
        fun add(label: String, chipLabel: String, ids: List<AutofillId>, intent: Intent) {
            response.addDataset(
                DatasetFactory.locked(
                    this, label, ids, DatasetFactory.authIntent(this, intent),
                    chips?.takeIf { it.hasRoom(datasets) }?.chip(datasets, chipLabel, neverOffer(target)),
                ),
            )
            datasets++
        }
        fun request(activity: Class<out Activity>) = FillRequestIntents.forRequest(this, activity, target, fields)
        if (fields.all.isNotEmpty()) {
            // With the chosen account armed for this page, "Continue as" comes first.
            FillSession.current(target)?.takeIf { it.canAnswer(fields) }?.let {
                val codeOnly = fields.usernames.isEmpty() && fields.passwords.isEmpty()
                add("Continue as ${it.label}${if (codeOnly) " · code" else ""}", it.label, fields.all, request(FillSessionActivity::class.java))
            }
            // Locked chips never name an account.
            add("Vaultly", "Vaultly", fields.all, request(unlockActivity()))
        }
        if (newPasswords.isNotEmpty()) {
            val intent = request(AutofillRequestActivity::class.java)
            FillRequestIntents.putNewPasswords(intent, newPasswords)
            add("Create a strong password", "Strong password", newPasswords, intent)
        }
    }

    /** What a long press on a keyboard chip opens. */
    private fun neverOffer(target: RequestTarget): PendingIntent = PendingIntent.getActivity(
        this, 0,
        FillRequestIntents.forRequest(
            this, NeverOfferActivity::class.java, target, LoginFields(emptyList(), emptyList(), emptyList()),
        ),
        PendingIntent.FLAG_IMMUTABLE,
    )

    /**
     * Fingerprint users get the sheet that fills without starting Flutter;
     * everyone else continues in the full app, which can derive the key from
     * the master password.
     */
    private fun unlockActivity(): Class<out Activity> =
        if (VaultKeyWrap(this).hasWrappedKey()) FillUnlockActivity::class.java else AutofillRequestActivity::class.java

    /** Null when there is no password to save, or before Android 9, where a save request cannot hand back an activity to run. */
    private fun saveInfo(parsed: ParsedForm<ViewFieldNode>, target: RequestTarget): SaveInfo? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P || parsed.passwords.isEmpty()) return null
        val save = SaveInfo.Builder(
            SaveInfo.SAVE_DATA_TYPE_USERNAME or SaveInfo.SAVE_DATA_TYPE_PASSWORD,
            parsed.passwords.map { it.autofillId!! }.toTypedArray(),
        )
        // A browser says when a form is submitted. An app that swaps screens
        // inside one activity does not: its fields disappearing is the sign.
        if (target is RequestTarget.App) save.setFlags(SaveInfo.FLAG_SAVE_ON_ALL_VIEWS_INVISIBLE)
        SubmittedValue.markNewPasswords(save, parsed.newPasswords.map { it.autofillId!! })
        // Only a field the user can type in: Android takes any watched field
        // that Vaultly did not fill as a change worth saving, and password
        // pages carry the account of the page before in a hidden one.
        parsed.visibleAccount?.let { save.setOptionalIds(arrayOf(it.autofillId!!)) }
        return save.build()
    }

    /**
     * A card or address form: one chip. These forms are not tied to a site,
     * so nothing is filled without an unlock; with a single saved card or
     * identity it then fills straight away.
     */
    private fun respondWithSection(request: FillRequest, parsed: ParsedForm<ViewFieldNode>, target: RequestTarget): FillResponse {
        val roles = ArrayList<String>()
        val ids = ArrayList<AutofillId>()
        if (parsed.kind == FormKind.CARD) {
            parsed.card.forEach { (field, node) -> roles.add(field.name); ids.add(node.autofillId!!) }
        } else {
            parsed.address.forEach { (field, node) -> roles.add(field.name); ids.add(node.autofillId!!) }
        }
        val intent = FillRequestIntents.forRequest(
            this, unlockActivity(), target, LoginFields(emptyList(), emptyList(), emptyList()),
        )
        FillRequestIntents.putSection(intent, parsed.kind, roles, ids)
        return FillResponse.Builder().addDataset(
            DatasetFactory.locked(
                this, "Vaultly", ids, DatasetFactory.authIntent(this, intent),
                // A keyboard that asked for inline suggestions shows only those.
                InlineChips.of(this, request)?.takeIf { it.hasRoom(0) }?.chip(0, "Vaultly", neverOffer(target)),
            ),
        ).build()
    }

    override fun onSaveRequest(request: SaveRequest, callback: SaveCallback) {
        worker.execute {
            val capture = capture(request)
            if (capture == null) {
                callback.onSuccess()
                return@execute
            }
            PendingSave.set(capture)
            // Storing goes through the app, which owns every vault write: it
            // opens, unlocks, and asks before saving.
            val intent = Intent(this, AutofillRequestActivity::class.java)
                .setAction(AutofillRequestActivity.ACTION_SAVE)
            val pending = PendingIntent.getActivity(
                this, SAVE_REQUEST_CODE, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                callback.onSuccess(pending.intentSender)
            } else {
                callback.onSuccess()
            }
        }
    }

    /** The submitted login, or null when there is no password to keep. */
    private fun capture(request: SaveRequest): PendingSave.Capture? {
        val structure = request.fillContexts.lastOrNull()?.structure ?: return null
        val clientPackage = structure.activityComponent.packageName
        if (clientPackage == packageName) return null
        val steps = request.fillContexts.mapNotNull { context ->
            FormParser.parse(ViewFieldNode.roots(context.structure)) { false }
        }
        val parsed = steps.lastOrNull() ?: return null
        val password = parsed.submittedPassword { it.enteredText } ?: return null
        // The account may have been typed on an earlier step of the same screen.
        val username = steps.filter { it.page == parsed.page }.asReversed()
            .firstNotNullOfOrNull { step -> step.submittedUsername { it.enteredText } }.orEmpty()
        val target = RequestTarget.resolve(
            packageName = clientPackage,
            signers = AppSigners.of(this, clientPackage),
            page = parsed.page,
            allowlist = BrowserAllowlist.get(this),
        )
        return PendingSave.Capture(
            username.toCharArray(),
            password.toCharArray(),
            target,
            sourceName = when (target) {
                is RequestTarget.Web -> target.host
                is RequestTarget.App -> AppLabel.of(this, target.packageName)
            },
            fixEntryId = FixTarget.entryFor(target),
        )
    }

    private companion object {
        const val SAVE_REQUEST_CODE = 4203
        const val TIMING_TAG = "vaultly.fill"
    }
}
