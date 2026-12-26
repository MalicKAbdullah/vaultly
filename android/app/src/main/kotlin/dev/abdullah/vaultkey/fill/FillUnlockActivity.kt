package dev.abdullah.vaultkey.fill

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.text.Editable
import android.text.TextWatcher
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.view.autofill.AutofillId
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.BaseAdapter
import android.widget.ListView
import android.widget.TextView
import androidx.annotation.RequiresApi
import androidx.biometric.BiometricPrompt
import androidx.fragment.app.FragmentActivity
import dev.abdullah.vaultkey.AutofillRequestActivity
import dev.abdullah.vaultkey.vault.BiometricGate
import dev.abdullah.vaultkey.vault.EntryMatcher
import dev.abdullah.vaultkey.vault.Match
import dev.abdullah.vaultkey.vault.MatchTarget
import dev.abdullah.vaultkey.vault.Sites
import dev.abdullah.vaultkey.vault.VaultFileReader
import dev.abdullah.vaultkey.vault.VaultKeyWrap
import dev.abdullah.vaultkey.vault.VaultRecord
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * The sheet behind Vaultly's autofill chip: a fingerprint prompt over the
 * page, then either the only login for the site filled straight away or the
 * list to pick from. It runs without Flutter: the wrapped vault key is
 * released by the prompt and the vault file is decrypted here.
 *
 * The sheet is on screen from the first frame and stays until the request
 * is answered or the user dismisses it, so a prompt that fails or closes
 * always leaves a visible way on: try again, the master password, or close.
 *
 * The vault key lives only between the fingerprint and the end of
 * decryption and is zeroed there. Decrypted records are dropped in
 * [onDestroy]; the Strings in them cannot be zeroed, as in any autofill
 * service.
 */
@RequiresApi(Build.VERSION_CODES.O)
class FillUnlockActivity : FragmentActivity() {

    private lateinit var target: RequestTarget
    private lateinit var fields: LoginFields<AutofillId>
    private lateinit var targetLabel: String
    private var formKind = FormKind.LOGIN
    private var roleIds: List<Pair<String, AutofillId>> = emptyList()
    private val worker: ExecutorService = Executors.newSingleThreadExecutor()
    private var records: List<VaultRecord> = emptyList()
    private lateinit var sheet: LinearLayout
    private lateinit var body: LinearLayout
    private var dp = 1f
    private var done = false
    private lateinit var facts: MatchTarget
    private lateinit var matcher: EntryMatcher
    private var lastUsedId: String? = null
    private var ranked: List<VaultRecord> = emptyList()
    private var onSurface = Color.BLACK
    private var muted = Color.GRAY

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        target = FillRequestIntents.target(intent)
        fields = FillRequestIntents.fields(intent)
        formKind = FillRequestIntents.form(intent)
        roleIds = FillRequestIntents.roles(intent)
        targetLabel = TargetLabel.of(this, target)
        showSheet()
        unlockWithFingerprint()
    }

    private fun unlockWithFingerprint() {
        val wrap = VaultKeyWrap(this)
        when (val unwrap = wrap.prepareUnwrap()) {
            // Dart owns cleaning up a key that can no longer be used.
            VaultKeyWrap.Unwrap.Missing, VaultKeyWrap.Unwrap.Invalidated -> openFullApp()
            is VaultKeyWrap.Unwrap.Ready -> {
                showStatus("Confirm it's you to fill on $targetLabel.")
                // The file is not secret; read it while the prompt is up.
                val encrypted = worker.submit<ByteArray?> { VaultFileReader.readEncrypted(VaultFileReader.file(this)) }
                BiometricGate.prompt(
                    this, "Unlock Vaultly", "Fill on $targetLabel", unwrap.cipher,
                    onCancel = { code, message ->
                        Log.i(TAG, "fingerprint prompt ended: error $code")
                        if (code == BiometricPrompt.ERROR_NEGATIVE_BUTTON) openFullApp() else promptEnded(message)
                    },
                ) { authorized -> unlock(wrap, unwrap, authorized, encrypted.get()) }
            }
        }
    }

    /** The prompt closed without a fingerprint: say so and offer every way on. */
    private fun promptEnded(message: CharSequence) {
        if (done || isFinishing) return
        showStatus("Vaultly is still locked. $message")
        body.addView(button("Try fingerprint again") { unlockWithFingerprint() })
        body.addView(button("Use master password") { openFullApp() })
        body.addView(neverOfferButton())
        body.addView(button("Close") { cancel() })
    }

    private fun unlock(
        wrap: VaultKeyWrap,
        unwrap: VaultKeyWrap.Unwrap.Ready,
        authorized: javax.crypto.Cipher,
        encrypted: ByteArray?,
    ) {
        val key = wrap.unwrap(unwrap, authorized)
        worker.execute {
            val opened = try {
                encrypted?.let { VaultFileReader.decrypt(it, key) }
            } finally {
                key.fill(0)
            }
            matcher = EntryMatcher(Sites.get(this))
            facts = FillTargets.facts(this, target)
            runOnUiThread { if (!isDestroyed) show(opened) }
        }
    }

    private fun show(opened: List<VaultRecord>?) {
        if (opened == null) {
            showStatus("There is no vault on this device yet.")
            body.addView(button("Close") { cancel() })
            return
        }
        if (formKind != FormKind.LOGIN) return showSection(opened)
        records = opened
        val askedAgain = RecentFill.covers(target, fields) || FillSession.current(target) != null
        plan(askedAgain)
    }

    /** Fills the only entry that belongs here, or lists the ones that do. */
    private fun plan(askedAgain: Boolean) {
        lastUsedId = RememberedChoices(this).of(target).firstOrNull()
        when (val plan = FillPlan.login(records, facts, matcher, lastUsedId, fields, askedAgain)) {
            is FillPlan.Fill -> fill(plan.record, belongsHere = true)
            is FillPlan.Choose -> {
                ranked = plan.ranked
                showList(ranked)
            }
        }
    }

    private fun showSection(opened: List<VaultRecord>) {
        records = opened.filter { FillPlan.canAnswer(it, formKind) }
        when (val plan = FillPlan.section(records, formKind)) {
            is FillPlan.Fill -> fillSection(plan.record)
            is FillPlan.Choose -> showList(plan.ranked)
        }
    }

    private fun fillSection(record: VaultRecord) {
        if (done) return
        done = true
        val values = SectionValues.of(formKind, record.card, record.identity, roleIds)
        // The saved card or identity may have no value for any field asked for; an empty dataset is not one.
        if (values.isEmpty()) {
            done = false
            showStatus("${record.title} has nothing saved for these fields.")
            body.addView(button("Close") { cancel() })
            return
        }
        FillAnswer.give(this, DatasetFactory.filled(this, "Vaultly", values))
    }

    /** Writes [record] into the page. [belongsHere] keeps it ready for the next steps of this sign-in. */
    private fun fill(record: VaultRecord, belongsHere: Boolean) {
        if (done) return
        done = true
        FillAnswer.login(this, target, fields, record, belongsHere)
    }

    private fun cancel() {
        if (done) return
        done = true
        setResult(Activity.RESULT_CANCELED)
        finish()
    }

    /** Master-password users, and a key that no longer unlocks, continue in the app. */
    private fun openFullApp() {
        if (done) return
        done = true
        val main = FillRequestIntents.forRequest(this, AutofillRequestActivity::class.java, target, fields)
        if (formKind != FormKind.LOGIN) {
            FillRequestIntents.putSection(main, formKind, ArrayList(roleIds.map { it.first }), ArrayList(roleIds.map { it.second }))
        }
        main.addFlags(Intent.FLAG_ACTIVITY_FORWARD_RESULT)
        startActivity(main)
        finish()
    }

    // The list sheet. Plain views: nothing here may pull in Flutter or AppCompat.

    /** The scrim and the empty sheet, shown before the prompt so the user always sees Vaultly. */
    private fun showSheet() {
        val dark = (resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK) ==
            android.content.res.Configuration.UI_MODE_NIGHT_YES
        val surface = if (dark) Color.parseColor("#1E1E24") else Color.WHITE
        onSurface = if (dark) Color.parseColor("#ECECF1") else Color.parseColor("#1B1B1F")
        muted = if (dark) Color.parseColor("#A6A6B0") else Color.parseColor("#5F5F68")
        dp = resources.displayMetrics.density

        val root = FrameLayout(this)
        root.setBackgroundColor(Color.parseColor("#66000000"))
        root.setOnClickListener { cancel() }

        sheet = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = GradientDrawable().apply {
                setColor(surface)
                cornerRadii = floatArrayOf(24 * dp, 24 * dp, 24 * dp, 24 * dp, 0f, 0f, 0f, 0f)
            }
            setPadding((20 * dp).toInt(), (20 * dp).toInt(), (20 * dp).toInt(), (12 * dp).toInt())
            isClickable = true
        }
        sheet.addView(
            TextView(this).apply {
                text = heading()
                textSize = 18f
                setTextColor(onSurface)
                typeface = android.graphics.Typeface.DEFAULT_BOLD
            },
        )
        body = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        sheet.addView(body, shrinking())
        root.addView(
            sheet,
            FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM),
        )
        setContentView(root)
        root.setOnApplyWindowInsetsListener { v, insets ->
            @Suppress("DEPRECATION")
            v.setPadding(0, insets.systemWindowInsetTop, 0, 0)
            insets
        }
        // The bottom inset includes the keyboard, so search results stay above it.
        sheet.setOnApplyWindowInsetsListener { v, insets ->
            @Suppress("DEPRECATION")
            v.setPadding(v.paddingLeft, v.paddingTop, v.paddingRight, (12 * dp).toInt() + insets.systemWindowInsetBottom)
            insets
        }
    }

    /** Its content's height, less whatever does not fit the screen. */
    private fun shrinking() =
        LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)

    /** Replaces the sheet's body with one line of [text]. */
    private fun showStatus(text: String) {
        body.removeAllViews()
        body.addView(TextView(this).apply {
            this.text = text
            textSize = 15f
            setTextColor(muted)
            setPadding(0, (12 * dp).toInt(), 0, (12 * dp).toInt())
        })
    }

    private fun button(label: String, onClick: () -> Unit): View =
        android.widget.Button(this).apply {
            text = label
            setOnClickListener { onClick() }
        }

    private fun showList(ranked: List<VaultRecord>) {
        body.removeAllViews()
        val search = EditText(this).apply {
            hint = "Search your vault"
            setSingleLine()
            setTextColor(onSurface)
            setHintTextColor(muted)
            importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
        }
        body.addView(search, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = (12 * dp).toInt()
        })
        val rows = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val empty = TextView(this).apply {
            text = nothingHere()
            setTextColor(muted)
            setPadding(0, (16 * dp).toInt(), 0, (16 * dp).toInt())
        }
        // Every match is listed; the list view builds only the rows on screen.
        val adapter = RecordAdapter()
        val listView = ListView(this).apply {
            this.adapter = adapter
            divider = null
            emptyView = empty
            setOnItemClickListener { _, _, position, _ -> pick(adapter.getItem(position)) }
            setOnItemLongClickListener { _, _, position, _ -> offerRemoval(adapter.getItem(position)) }
        }
        rows.addView(empty)
        // Weighted, so a long list gives up height and the button below stays on screen.
        rows.addView(listView, shrinking())
        body.addView(rows, shrinking())
        body.addView(neverOfferButton())

        fun render(items: List<VaultRecord>) = adapter.show(items)
        render(ranked)
        // Search reaches the whole vault, but only entries that can answer
        // the page: a code page needs a 2FA secret, and a fill with no value
        // is not a dataset Android accepts.
        val searchable = when (formKind) {
            FormKind.LOGIN -> records.filter { FillPlan.canAnswer(it, fields) }
            FormKind.CARD, FormKind.ADDRESS -> records
        }
        search.addTextChangedListener(object : TextWatcher {
            override fun afterTextChanged(s: Editable?) {
                val q = s?.toString().orEmpty().trim().lowercase()
                render(if (q.isEmpty()) ranked else searchable.filter { matchesQuery(it, q) }.sortedBy { it.title.lowercase() })
            }
            override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) = Unit
            override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) = Unit
        })
    }

    private fun matchesQuery(record: VaultRecord, q: String): Boolean =
        record.title.lowercase().contains(q) || record.username.lowercase().contains(q) ||
            record.urls.any { it.lowercase().contains(q) }

    private inner class RecordAdapter : BaseAdapter() {
        private var items: List<VaultRecord> = emptyList()

        fun show(records: List<VaultRecord>) {
            items = records
            notifyDataSetChanged()
        }

        override fun getCount(): Int = items.size
        override fun getItem(position: Int): VaultRecord = items[position]
        override fun getItemId(position: Int): Long = position.toLong()

        override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
            val row = convertView as? LinearLayout ?: newRow()
            val record = items[position]
            (row.getChildAt(0) as TextView).text = record.title.ifEmpty { record.urls.firstOrNull().orEmpty() }
            (row.getChildAt(1) as TextView).text = describe(record)
            return row
        }

        private fun newRow(): LinearLayout = LinearLayout(this@FillUnlockActivity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, (10 * dp).toInt(), 0, (10 * dp).toInt())
            addView(TextView(context).apply {
                textSize = 16f
                setTextColor(onSurface)
            })
            addView(TextView(context).apply {
                textSize = 13f
                setTextColor(muted)
            })
        }
    }

    /**
     * The second line of a row: the account, the card's last digits, or the
     * identity's name. A login also says where it is saved when that is not
     * this very page, so two accounts of one company can be told apart.
     */
    private fun describe(record: VaultRecord): String = when (formKind) {
        FormKind.CARD -> "•••• ${record.card!!.number.takeLast(4)}"
        FormKind.ADDRESS -> record.identity!!.fullName.ifEmpty { record.identity.email }
        FormKind.LOGIN -> listOfNotNull(
            "Last used".takeIf { record.id == lastUsedId },
            record.username.ifEmpty { "No username" },
            savedElsewhere(record),
        ).joinToString(" · ")
    }

    /** The first address of [record], unless one of them is this very page; with how many more there are. */
    private fun savedElsewhere(record: VaultRecord): String? {
        val here = (target as? RequestTarget.Web)?.host
        val names = savedFor(record)
        if (names.isEmpty() || here in names) return null
        return if (names.size == 1) names.first() else "${names.first()} +${names.size - 1}"
    }

    /** Where [record] is saved for, as the user knows it; empty when it names no site or app. */
    private fun savedFor(record: VaultRecord): List<String> = record.urls.mapNotNull { url ->
        EntryMatcher.appPackage(url)?.let { AppLabel.of(this, it) }
            ?: EntryMatcher.normalizeHost(url).takeIf { it.isNotEmpty() }
    }

    private fun heading(): String = when (target) {
        is RequestTarget.Web -> "Fill on $targetLabel"
        is RequestTarget.App -> "Fill in $targetLabel"
    }

    private fun nothingHere(): String = when (formKind) {
        FormKind.CARD -> "No card saved yet. Add one in Vaultly to fill it here."
        FormKind.ADDRESS -> "No identity saved yet. Add one in Vaultly to fill it here."
        FormKind.LOGIN -> "No login saved for $targetLabel. Search your vault to use another one."
    }

    private fun pick(record: VaultRecord) {
        if (formKind != FormKind.LOGIN) return fillSection(record)
        val match = matcher.match(record, facts)
        if (match != null) {
            RememberedChoices(this).put(target, record.id)
            return fill(record, belongsHere = true)
        }
        val places = savedFor(record).joinToString(", ")
        showQuestion(
            (if (places.isEmpty()) "${record.title} does not say which site it is for." else "${record.title} is saved for $places.") +
                " Fill it only if you trust $targetLabel." +
                if (target.cleartext) " This page is not encrypted: others on the network could read what you fill." else "",
        )
        body.addView(button("Always use here") {
            RememberedChoices(this).put(target, record.id)
            fill(record, belongsHere = true)
        })
        body.addView(button("Use once") { fill(record, belongsHere = false) })
        body.addView(button("Back") { showList(ranked) })
    }

    /** An entry that is here only because the user chose it can be taken off the list again. */
    private fun offerRemoval(record: VaultRecord): Boolean {
        if (formKind != FormKind.LOGIN || matcher.match(record, facts) != Match.LINKED) return false
        showQuestion("${record.title} is listed here because you chose it before.")
        body.addView(button("Stop listing it here") {
            RememberedChoices(this).forget(target, record.id)
            facts = facts.copy(linkedIds = facts.linkedIds - record.id)
            plan(askedAgain = true)
        })
        body.addView(button("Back") { showList(ranked) })
        return true
    }

    private fun neverOfferButton(): View = button("Never offer here") {
        NeverOfferActivity.confirm(this, target)
        cancel()
    }

    private fun showQuestion(text: String) {
        showStatus(text)
        (body.getChildAt(0) as TextView).setTextColor(onSurface)
    }

    override fun onDestroy() {
        records = emptyList()
        worker.shutdownNow()
        super.onDestroy()
    }

    private companion object {
        const val TAG = "vaultly.fill"
    }
}
