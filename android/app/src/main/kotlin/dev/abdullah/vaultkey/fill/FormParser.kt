package dev.abdullah.vaultkey.fill

import android.text.InputType
import kotlin.math.abs

/** What one screen asks for, as far as a password manager can answer it. */
class ParsedForm<N>(
    /** The group the user is in; nothing from another group belongs in the same answer. */
    val kind: FormKind,
    /** The page the group's own fields are part of; null for an app's own views. */
    val page: WebPage?,
    /** Where a saved login goes. Empty on a sign-up, which only has something to save. */
    val login: LoginFields<N>,
    /** Every password field the user can see, in page order. */
    val passwords: List<N>,
    /** The [passwords] that take a password being chosen: a sign-up, or a change form's new and confirm fields. */
    val newPasswords: List<N>,
    /** Fields that name the account, the likeliest first; hidden ones included, since later steps carry one. */
    val accountFields: List<N>,
    /** The one of [accountFields] the user can type in, if any. */
    val visibleAccount: N?,
    val card: Map<CardField, N>,
    val address: Map<AddressField, N>,
) {
    /**
     * The password the user submitted, read with [text]. On a change form
     * that is the new password: the last filled field marked new, else the
     * last filled password field, since new and confirm come after current.
     */
    fun submittedPassword(text: (N) -> String?): String? {
        fun lastFilled(fields: List<N>) = fields.asReversed().firstNotNullOfOrNull { f -> text(f)?.takeIf(String::isNotEmpty) }
        return lastFilled(newPasswords) ?: lastFilled(passwords)
    }

    /** The account the user submitted, read with [text]; null when this screen does not say. */
    fun submittedUsername(text: (N) -> String?): String? =
        accountFields.firstNotNullOfOrNull { f -> text(f)?.takeIf(String::isNotEmpty) }
}

/**
 * Finds what the screen asks for around the field the user is in.
 * Which vault entry belongs to the screen is decided elsewhere.
 *
 * A field is classified only by what the app or page declares in a
 * standard vocabulary: Android autofill hints, the HTML `autocomplete`
 * value, the field type Chrome derived for it, the HTML input `type`, and
 * the Android input type. Free-form names, ids and labels are never read:
 * a field that declares nothing is not filled.
 *
 * An email field is not by itself a login field. It is one beside a
 * password, or when it is all its form asks for (the first step of a
 * sign-in) and the browser does not know better. An email among other
 * questions is a contact detail.
 */
object FormParser {

    private enum class Kind { USERNAME, EMAIL, PASSWORD, CODE }

    // Names from the standard vocabularies, compared the way
    // [PaymentAndAddress.tokens] normalizes them (case and punctuation removed):
    // View/HintConstants AUTOFILL_HINT_*, HTML autocomplete tokens, and
    // Chrome's field types (USERNAME, NEW_PASSWORD, ONE_TIME_CODE, ...).
    private val usernameNames = setOf("username", "newusername", "singleusername")
    private val emailNames = setOf("emailaddress", "email")
    private val newPasswordNames = setOf("newpassword", "accountcreationpassword", "confirmationpassword")
    private val passwordNames = setOf("password", "currentpassword") + newPasswordNames
    private val codeNames = setOf("onetimecode", "smsotpcode", "2faappotpcode", "emailotpcode")

    /** HintConstants.generateSmsOtpHintForCharacterPosition: `smsOTPCode1`, `smsOTPCode2`, ... */
    private const val SMS_OTP_POSITION_PREFIX = "smsotpcode"

    /** Chrome's `visibility` attribute for an input the page does not show. */
    private const val INVISIBLE = "invisible"

    /** What Chrome's users showed the field to be, or [NO_CROWD_DATA]. */
    private const val CROWD_TYPE = "crowdsourcing-autofill-hints"
    private const val NO_CROWD_DATA = "NO_SERVER_DATA"

    private class Field<N>(
        val node: N,
        val parent: N?,
        val index: Int,
        val kind: Kind?,
        val tokens: Set<String>,
        /** Chrome's crowd-sourced types for the field; empty when it has none. */
        val crowdTypes: Set<String>,
        val shown: Boolean,
        val page: WebPage?,
    ) {
        /** Marked new by its author, unless Chrome's users sign in with it. */
        val isNewPassword: Boolean
            get() = tokens.any { it in newPasswordNames } && "password" !in crowdTypes
    }

    /**
     * What the user is asked for in the field [isFocused] picks out, or null
     * when that is nothing Vaultly holds. With no field in focus (a
     * submitted page), the whole screen is read.
     *
     * [explicit] is a request the user made from the field's own menu: the
     * focused field is then taken at the user's word.
     */
    fun <N : FieldNode<N>> parse(roots: List<N>, explicit: Boolean = false, isFocused: (N) -> Boolean): ParsedForm<N>? {
        val all = ArrayList<Field<N>>()

        fun visit(node: N, parent: N?, ancestorsShown: Boolean, ancestorPage: WebPage?) {
            val attributes = node.inputAttributes
            val shown = ancestorsShown && node.isVisible && attributes["visibility"] != INVISIBLE
            val page = node.webDomain?.takeIf { it.isNotBlank() }
                ?.let { WebPage(normalizeDomain(it), node.webScheme.equals("http", ignoreCase = true)) }
                ?: ancestorPage
            if (node.isTextField) {
                val tokens = PaymentAndAddress.tokens(node.autofillHints, attributes)
                val crowd = attributes[CROWD_TYPE]?.takeIf { it != NO_CROWD_DATA }?.let(PaymentAndAddress::names).orEmpty()
                all.add(Field(node, parent, all.size, classify(tokens, attributes, node.inputType), tokens, crowd, shown, page))
            }
            node.children.forEach { visit(it, node, shown, page) }
        }
        roots.forEach { visit(it, parent = null, ancestorsShown = true, ancestorPage = null) }

        val focused = all.firstOrNull { isFocused(it.node) }
        // Each page is answered on its own: an embedded frame is another site,
        // and an app's own views are not part of a page it shows.
        val page = (focused ?: all.firstOrNull { it.kind != null })?.page
        val fields = all.filter { it.page == page }

        // A hidden password input (Google's email page has one) is never
        // where the user types: counting it would make an email step look
        // like the last step of the sign-in, and fill the password into a
        // field the page submits with the email.
        val passwords = fields.filter { it.kind == Kind.PASSWORD && it.shown }
        val newPasswords = passwords.filter { it.isNewPassword }
        val codes = fields.filter { it.kind == Kind.CODE }
        val accounts = accountFields(fields, passwords, focused)
        val visibleAccount = accounts.firstOrNull { it.shown }
        val card = fields.byRole(PaymentAndAddress::cardField)
        val address = fields.byRole(PaymentAndAddress::addressField)

        val allNew = passwords.isNotEmpty() && newPasswords.size == passwords.size
        val usernames = when {
            explicit && focused != null && focused.kind == null -> listOf(focused)
            // Nothing saved belongs in a sign-up: the account does not exist yet.
            allNew && !explicit -> emptyList()
            else -> listOfNotNull(visibleAccount)
        }
        val login = LoginFields(
            usernames.map { it.node },
            (if (allNew && explicit) passwords else passwords - newPasswords.toSet()).map { it.node },
            codes.map { it.node },
        )
        val loginGroup = accounts.take(1) + usernames + passwords + codes

        val kind = if (focused == null) {
            when {
                CardField.NUMBER in card -> FormKind.CARD
                passwords.isNotEmpty() -> FormKind.LOGIN
                address.isAddress() -> FormKind.ADDRESS
                loginGroup.isNotEmpty() -> FormKind.LOGIN
                else -> return null
            }
        } else {
            when {
                focused in card.values -> FormKind.CARD
                focused in loginGroup -> FormKind.LOGIN
                address.isAddress() && focused in address.values -> FormKind.ADDRESS
                else -> return null
            }
        }
        return ParsedForm(
            kind, page, login, passwords.map { it.node }, newPasswords.map { it.node }, accounts.map { it.node },
            visibleAccount?.node,
            card.mapValues { it.value.node }, address.mapValues { it.value.node },
        )
    }

    /** An email on its own is not an address. */
    private fun Map<AddressField, *>.isAddress(): Boolean = keys.any { it != AddressField.EMAIL }

    private fun <N, K> List<Field<N>>.byRole(role: (Set<String>) -> K?): Map<K, Field<N>> {
        val out = LinkedHashMap<K, Field<N>>()
        forEach { field -> if (field.shown) role(field.tokens)?.let { out.putIfAbsent(it, field) } }
        return out
    }

    /** The fields that name the account of this sign-in, the likeliest first. */
    private fun <N> accountFields(fields: List<Field<N>>, passwords: List<Field<N>>, focused: Field<N>?): List<Field<N>> {
        val declared = fields.filter { it.kind == Kind.USERNAME }
        val emails = fields.filter { it.kind == Kind.EMAIL }
        if (passwords.isEmpty()) {
            return declared.ifEmpty { emails.filter { isSignInStep(it, fields) } }.sortedByDescending { it == focused }
        }
        // The account belongs to the password it is asked with: the nearest one before it.
        val password = (focused?.takeIf { it in passwords } ?: passwords.first()).index
        return declared.ifEmpty { emails }.ifEmpty { listOfNotNull(pairedUsername(fields, passwords)) }
            .sortedWith(compareBy({ !it.shown }, { it.index > password }, { abs(it.index - password) }))
    }

    /** Whether [email] is all its form asks for, and Chrome's users do not give a contact address there. */
    private fun <N> isSignInStep(email: Field<N>, fields: List<Field<N>>): Boolean =
        fields.none { it != email && it.shown && it.parent == email.parent } &&
            (email.crowdTypes.isEmpty() || email.crowdTypes.any { it in usernameNames })

    /**
     * The account field of a login form that declares only its password: the
     * one text field that declares nothing and shares the password field's
     * container. Structure, not names: with two such fields, or the password
     * in more than one container, nothing is taken.
     */
    private fun <N> pairedUsername(fields: List<Field<N>>, passwords: List<Field<N>>): Field<N>? {
        val container = passwords.mapTo(HashSet()) { it.parent }.singleOrNull() ?: return null
        return fields.filter { it.kind == null && it.shown && it.tokens.isEmpty() && it.parent == container }.singleOrNull()
    }

    /**
     * `getWebDomain()` is documented as a bare host; scheme, port and path are stripped
     * all the same. The colons of a bracketed IPv6 address are part of the host.
     */
    private fun normalizeDomain(raw: String): String {
        var value = raw.trim().lowercase()
        val scheme = value.indexOf("://")
        if (scheme >= 0) value = value.substring(scheme + 3)
        value = value.substringBefore('/')
        value = if (value.startsWith('[')) value.substringBefore(']') + ']' else value.substringBefore(':')
        return value.removePrefix("www.")
    }

    private fun isCodeName(token: String): Boolean =
        token in codeNames ||
            (token.startsWith(SMS_OTP_POSITION_PREFIX) &&
                token.length > SMS_OTP_POSITION_PREFIX.length &&
                token.substring(SMS_OTP_POSITION_PREFIX.length).all(Char::isDigit))

    private fun classify(tokens: Set<String>, attributes: Map<String, String>, inputType: Int): Kind? {
        if (tokens.any(::isCodeName)) return Kind.CODE
        if (tokens.any { it in passwordNames }) return Kind.PASSWORD
        if (tokens.any { it in usernameNames }) return Kind.USERNAME
        if (tokens.any { it in emailNames }) return Kind.EMAIL

        when (attributes["type"]?.lowercase()) {
            "password" -> return Kind.PASSWORD
            "email" -> return Kind.EMAIL
        }

        if (inputType and InputType.TYPE_MASK_CLASS == InputType.TYPE_CLASS_TEXT) {
            when (inputType and InputType.TYPE_MASK_VARIATION) {
                InputType.TYPE_TEXT_VARIATION_PASSWORD,
                InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD,
                InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD,
                -> return Kind.PASSWORD

                InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS,
                InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS,
                -> return Kind.EMAIL
            }
        }
        return null
    }
}
