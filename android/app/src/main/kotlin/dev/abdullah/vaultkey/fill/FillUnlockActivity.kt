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
import android.view.autofill.AutofillManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.BaseAdapter
import android.widget.ListView
import android.widget.TextView
import androidx.annotation.RequiresApi
import androidx.biometric.BiometricPrompt
import androidx.fragment.app.FragmentActivity
import dev.abdullah.vaultkey.vault.BiometricGate
import dev.abdullah.vaultkey.vault.VaultFileReader
import dev.abdullah.vaultkey.vault.VaultKeyWrap
import dev.abdullah.vaultkey.vault.Totp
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
    private lateinit var usernameIds: ArrayList<AutofillId>
    private lateinit var passwordIds: ArrayList<AutofillId>
    private lateinit var codeIds: ArrayList<AutofillId>
    private lateinit var targetLabel: String
    private var formKind = FormKind.LOGIN
    private var roleIds: List<Pair<String, AutofillId>> = emptyList()
    private val worker: ExecutorService = Executors.newSingleThreadExecutor()
    private var records: List<VaultRecord> = emptyList()
    private var list: LinearLayout? = null
    private lateinit var sheet: LinearLayout
    private lateinit var body: LinearLayout
    private var dp = 1f
    private var done = false
    private var lastUsedId: String? = null
    private var onSurface = Color.BLACK
    private var muted = Color.GRAY

    @Suppress("DEPRECATION")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        target = FillRequestIntents.target(intent)
        usernameIds = intent.getParcelableArrayListExtra(FillRequestIntents.EXTRA_USERNAME_IDS)!!
        passwordIds = intent.getParcelableArrayListExtra(FillRequestIntents.EXTRA_PASSWORD_IDS)!!
        codeIds = intent.getParcelableArrayListExtra(FillRequestIntents.EXTRA_CODE_IDS)!!
        intent.getStringExtra(FillRequestIntents.EXTRA_FORM)?.let { formKind = FormKind.valueOf(it) }
        if (formKind != FormKind.LOGIN) {
            val roles = intent.getStringArrayListExtra(FillRequestIntents.EXTRA_ROLES)!!
            val ids: ArrayList<AutofillId> = intent.getParcelableArrayListExtra(FillRequestIntents.EXTRA_ROLE_IDS)!!
            roleIds = roles.zip(ids)
        }
        targetLabel = when (target) {
            is RequestTarget.Web -> (target as RequestTarget.Web).host
            is RequestTarget.App -> AppLabel.of(this, (target as RequestTarget.App).packageName)
        }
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
        lastUsedId = RememberedChoices(this).get(target)
        val sisterHosts = when (val t = target) {
            is RequestTarget.Web -> EquivalentDomains.get(this).expand(t.host)
            is RequestTarget.App -> emptySet()
        }
        when (val plan = FillPlan.of(records, target, appLabel(), lastUsedId, usernameIds.isEmpty() && passwordIds.isEmpty(), sisterHosts)) {
            is FillPlan.Fill -> fill(plan.record, remember = false, keepReady = true)
            is FillPlan.Choose -> showList(plan.ranked)
        }
    }

    /** A card or address form: one saved card or identity fills at once, several are listed. */
    private fun showSection(opened: List<VaultRecord>) {
        records = opened.filter { if (formKind == FormKind.CARD) it.card != null else it.identity != null }
        when (records.size) {
            0 -> showList(emptyList())
            1 -> fillSection(records.single())
            else -> showList(records.sortedBy { it.title.lowercase() })
        }
    }

    private fun fillSection(record: VaultRecord) {
        if (done) return
        done = true
        val values: Map<AutofillId, String> = if (formKind == FormKind.CARD) {
            SectionValues.card(record.card!!, roleIds.associate { CardField.valueOf(it.first) to it.second })
        } else {
            SectionValues.address(record.identity!!, roleIds.associate { AddressField.valueOf(it.first) to it.second })
        }
        finishWith(DatasetFactory.filled(this, "Vaultly", values))
    }

    private fun finishWith(dataset: android.service.autofill.Dataset) {
        setResult(
            Activity.RESULT_OK,
            Intent().putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT, dataset).apply {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT_EPHEMERAL_DATASET, true)
                }
            },
        )
        finish()
    }

    private fun fill(record: VaultRecord, remember: Boolean, keepReady: Boolean) {
        if (done) return
        done = true
        if (remember) RememberedChoices(this).put(target, record.id)
        val totp = record.totp
        // A code about to expire could lapse before the site checks it: wait for the next one.
        val wait = if (codeIds.isNotEmpty() && totp != null) Totp.waitBeforeUse(totp, System.currentTimeMillis()) else 0L
        window.decorView.postDelayed({ complete(record, keepReady) }, wait)
    }

    private fun complete(record: VaultRecord, keepReady: Boolean) {
        val filled = FillValues.of(
            record.username, record.password, record.totp,
            usernameIds, passwordIds, codeIds, System.currentTimeMillis(),
        )
        val dataset = DatasetFactory.filled(this, "Vaultly", filled.values)
        // Later pages of this sign-in (a password after the email, a code
        // after the password) continue from one tap.
        if (keepReady && !filled.lastStep && FillSettings(this).sessionEnabled) {
            FillSession.arm(
                this, record.id, record.username.ifEmpty { record.title },
                record.username.toCharArray(), record.password.toCharArray(), record.totp,
                SessionScope.begunOn(target, record.url, EquivalentDomains.get(this)),
            )
        }
        if (passwordIds.isNotEmpty() && record.totp != null && FillSettings(this).copyCode) {
            NativeClipboard.copySensitive(this, Totp.code(record.totp, System.currentTimeMillis()))
        }
        finishWith(dataset)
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
        val main = FillRequestIntents.mainActivity(this, target, usernameIds, passwordIds, codeIds)
        main.addFlags(Intent.FLAG_ACTIVITY_FORWARD_RESULT)
        startActivity(main)
        finish()
    }

    // The list sheet. Plain views: nothing here may pull in Flutter or AppCompat.

    /** The scrim and the empty sheet, shown before the prompt so the user always sees Vaultly. */
    /** The requesting app's label, null for a web page. */
    private fun appLabel(): String? = if (target is RequestTarget.App) targetLabel else null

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
                text = "Fill on $targetLabel"
                textSize = 18f
                setTextColor(onSurface)
                typeface = android.graphics.Typeface.DEFAULT_BOLD
            },
        )
        body = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        sheet.addView(body)
        root.addView(
            sheet,
            FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM),
        )
        setContentView(root)
        sheet.setOnApplyWindowInsetsListener { v, insets ->
            @Suppress("DEPRECATION")
            v.setPadding(v.paddingLeft, v.paddingTop, v.paddingRight, (12 * dp).toInt() + insets.systemWindowInsetBottom)
            insets
        }
    }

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
        list = rows
        val empty = TextView(this).apply {
            text = "Nothing saved for this yet. Search your vault."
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
        }
        rows.addView(empty)
        rows.addView(listView, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, (320 * dp).toInt()))
        body.addView(rows)

        fun render(items: List<VaultRecord>) = adapter.show(items)
        render(ranked)
        // Search reaches the whole vault, but only entries that can answer
        // the page: a code page needs a 2FA secret, and a fill with no value
        // is not a dataset Android accepts.
        val searchable = when (formKind) {
            FormKind.LOGIN -> records.filter { FillPlan.canAnswer(it, needsCode = usernameIds.isEmpty() && passwordIds.isEmpty()) }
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
            record.url.lowercase().contains(q)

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
            (row.getChildAt(0) as TextView).text = record.title.ifEmpty { record.url }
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

    /** The second line of a row: the account, the card's last digits, or the identity's name. */
    private fun describe(record: VaultRecord): String = when (formKind) {
        FormKind.CARD -> "•••• ${record.card!!.number.takeLast(4)}"
        FormKind.ADDRESS -> record.identity!!.fullName.ifEmpty { record.identity.email }
        FormKind.LOGIN -> if (record.id == lastUsedId) "Last used · ${record.username}" else record.username
    }

    private fun pick(record: VaultRecord) {
        if (formKind != FormKind.LOGIN) return fillSection(record)
        if (FillPlan.matches(record, target, appLabel())) return fill(record, remember = true, keepReady = true)
        val host = EntryHost.of(record)
        val rows = list ?: return
        rows.removeAllViews()
        rows.addView(TextView(this).apply {
            text = if (host.isEmpty()) "${record.title} is not saved for this." else "${record.title} is saved for $host."
            textSize = 15f
            setTextColor(onSurface)
            setPadding(0, 16, 0, 16)
        })
        rows.addView(android.widget.Button(this).apply {
            text = "Fill anyway"
            setOnClickListener { fill(record, remember = false, keepReady = false) }
        })
    }

    override fun onDestroy() {
        records = emptyList()
        list = null
        worker.shutdownNow()
        super.onDestroy()
    }

    private companion object {
        const val TAG = "vaultly.fill"
    }
}

/** The host an entry is saved for, for display. */
object EntryHost {
    fun of(record: VaultRecord): String = dev.abdullah.vaultkey.vault.EntryMatcher.normalizeHost(record.url)
}
