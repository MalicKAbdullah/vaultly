package dev.abdullah.vaultkey.fill

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.view.autofill.AutofillId
import java.util.UUID

/** One fill request, as the activity that answers it receives it. */
object FillRequestIntents {
    private const val EXTRA_KIND = "vaultly_target_kind"
    private const val EXTRA_HOST = "vaultly_target_host"
    private const val EXTRA_CLEARTEXT = "vaultly_target_cleartext"
    private const val EXTRA_PACKAGE = "vaultly_target_package"
    private const val EXTRA_CERT = "vaultly_target_cert"
    private const val EXTRA_USERNAME_IDS = "vaultly_username_ids"
    private const val EXTRA_PASSWORD_IDS = "vaultly_password_ids"
    private const val EXTRA_CODE_IDS = "vaultly_code_ids"

    private const val KIND_WEB = "web"
    private const val KIND_APP = "app"

    /**
     * An intent for [activity] to answer a request with. Every request gets
     * its own action: PendingIntents that differ only in their extras are
     * one PendingIntent to Android, so a newer request would otherwise
     * cancel or retarget the chip an earlier screen still shows.
     *
     * Every extra is always written, absent values as null: whoever holds a
     * mutable PendingIntent can add the extras it lacks, never change one.
     * [activity] must not be exported, or any app could write them all.
     */
    fun forRequest(
        context: Context,
        activity: Class<out Activity>,
        target: RequestTarget,
        fields: LoginFields<AutofillId>,
    ): Intent = Intent(context, activity).apply {
        action = "dev.abdullah.vaultkey.fill.${UUID.randomUUID()}"
        when (target) {
            is RequestTarget.Web -> {
                putExtra(EXTRA_KIND, KIND_WEB)
                putExtra(EXTRA_HOST, target.host)
                putExtra(EXTRA_PACKAGE, target.browserPackage)
                putExtra(EXTRA_CERT, null as String?)
                putExtra(EXTRA_CLEARTEXT, target.cleartext)
            }
            is RequestTarget.App -> {
                putExtra(EXTRA_KIND, KIND_APP)
                putExtra(EXTRA_PACKAGE, target.packageName)
                putExtra(EXTRA_CERT, target.certSha256)
                putExtra(EXTRA_HOST, target.claimedPage?.host)
                putExtra(EXTRA_CLEARTEXT, target.cleartext)
            }
        }
        putParcelableArrayListExtra(EXTRA_USERNAME_IDS, ArrayList(fields.usernames))
        putParcelableArrayListExtra(EXTRA_PASSWORD_IDS, ArrayList(fields.passwords))
        putParcelableArrayListExtra(EXTRA_CODE_IDS, ArrayList(fields.codes))
        putSection(this, FormKind.LOGIN, ArrayList(), ArrayList())
        putNewPasswords(this, emptyList())
    }

    private const val EXTRA_NEW_PASSWORD_IDS = "vaultly_new_password_ids"

    /** Makes [intent] a request for a generated password to put into [ids]. */
    fun putNewPasswords(intent: Intent, ids: List<AutofillId>): Intent =
        intent.putParcelableArrayListExtra(EXTRA_NEW_PASSWORD_IDS, ArrayList(ids))

    /** The fields [putNewPasswords] stored; empty for every other request. */
    @Suppress("DEPRECATION")
    fun newPasswords(intent: Intent): List<AutofillId> = intent.getParcelableArrayListExtra(EXTRA_NEW_PASSWORD_IDS)!!

    fun target(intent: Intent): RequestTarget {
        val pkg = intent.getStringExtra(EXTRA_PACKAGE)!!
        val cleartext = intent.getBooleanExtra(EXTRA_CLEARTEXT, false)
        return when (val kind = intent.getStringExtra(EXTRA_KIND)) {
            KIND_WEB -> RequestTarget.Web(intent.getStringExtra(EXTRA_HOST)!!, pkg, cleartext)
            KIND_APP -> RequestTarget.App(
                pkg, intent.getStringExtra(EXTRA_CERT),
                claimedPage = intent.getStringExtra(EXTRA_HOST)?.let { WebPage(it, cleartext) },
            )
            else -> error("Unknown target kind $kind")
        }
    }

    @Suppress("DEPRECATION")
    fun fields(intent: Intent): LoginFields<AutofillId> = LoginFields(
        usernames = intent.getParcelableArrayListExtra(EXTRA_USERNAME_IDS)!!,
        passwords = intent.getParcelableArrayListExtra(EXTRA_PASSWORD_IDS)!!,
        codes = intent.getParcelableArrayListExtra(EXTRA_CODE_IDS)!!,
    )

    private const val EXTRA_FORM = "vaultly_form_kind"
    private const val EXTRA_ROLES = "vaultly_field_roles"
    private const val EXTRA_ROLE_IDS = "vaultly_role_ids"

    /** A card or address form: the field roles and the ids they belong to, in the same order. */
    fun putSection(intent: Intent, kind: FormKind, roles: ArrayList<String>, ids: ArrayList<AutofillId>): Intent =
        intent.apply {
            putExtra(EXTRA_FORM, kind.name)
            putStringArrayListExtra(EXTRA_ROLES, roles)
            putParcelableArrayListExtra(EXTRA_ROLE_IDS, ids)
        }

    fun form(intent: Intent): FormKind =
        FormKind.valueOf(intent.getStringExtra(EXTRA_FORM)!!)

    /** The roles and ids [putSection] stored; empty for a login. */
    @Suppress("DEPRECATION")
    fun roles(intent: Intent): List<Pair<String, AutofillId>> =
        intent.getStringArrayListExtra(EXTRA_ROLES)!!.zip(intent.getParcelableArrayListExtra(EXTRA_ROLE_IDS)!!)
}
