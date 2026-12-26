package dev.abdullah.vaultkey.fill

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.service.autofill.Dataset
import android.view.autofill.AutofillId
import android.view.autofill.AutofillManager
import dev.abdullah.vaultkey.vault.Sites
import dev.abdullah.vaultkey.vault.Totp
import dev.abdullah.vaultkey.vault.VaultRecord

/** The last step of every fill: the entry is settled, its values go to the page and [Activity] ends. */
object FillAnswer {

    /**
     * Writes [record] into the login fields. [belongsHere] keeps it ready
     * for the next steps of this sign-in (a password after the email, a
     * code after the password), which then take one tap.
     */
    fun login(
        activity: Activity,
        target: RequestTarget,
        fields: LoginFields<AutofillId>,
        record: VaultRecord,
        belongsHere: Boolean,
    ) {
        val totp = record.totp
        // A code about to expire could lapse before the site checks it: wait for the next one.
        val wait = if (fields.codes.isNotEmpty() && totp != null) Totp.waitBeforeUse(totp, System.currentTimeMillis()) else 0L
        activity.window.decorView.postDelayed({
            val settings = FillSettings(activity)
            // One account is ready at a time: this pick ends the one before it,
            // whether or not it needs to stay ready itself.
            FillSession.wipe()
            val filled = FillValues.of(record.username, record.password, totp, fields, System.currentTimeMillis())
            if (belongsHere && !filled.lastStep && settings.sessionEnabled) {
                FillSession.arm(
                    activity, record.id, record.username.ifEmpty { record.title },
                    record.username.toCharArray(), record.password.toCharArray(), totp,
                    SessionScope.begunOn(target, record.urls, Sites.get(activity)),
                )
            }
            if (fields.passwords.isNotEmpty() && totp != null && settings.copyCode) {
                NativeClipboard.copySensitive(activity, Totp.code(totp, System.currentTimeMillis()))
            }
            RecentFill.mark(target, fields)
            give(activity, DatasetFactory.filled(activity, "Vaultly", filled.values))
        }, wait)
    }

    /**
     * Hands [dataset] to the page. Its values are for this one tap: without
     * the ephemeral flag the system keeps them behind the chip and hands
     * them out again without an unlock.
     */
    fun give(activity: Activity, dataset: Dataset) {
        val result = Intent().putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT, dataset)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            result.putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT_EPHEMERAL_DATASET, true)
        }
        activity.setResult(Activity.RESULT_OK, result)
        activity.finish()
    }
}
