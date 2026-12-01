package dev.abdullah.vaultkey.fill

import android.text.InputType

/** The login fields of one screen, and the web domain its page reports. */
class ParsedForm<N>(
    val usernames: List<N>,
    val passwords: List<N>,
    val webDomain: String?,
    /** One-time-code fields: a single input, or a row of one-digit boxes in order. */
    val codes: List<N> = emptyList(),
    val card: Map<CardField, N> = emptyMap(),
    val address: Map<AddressField, N> = emptyMap(),
    /** The [passwords] marked as a new password (a sign-up, or a change form's new and confirm fields). */
    val newPasswords: List<N> = emptyList(),
) {
    /**
     * The password fields that take the saved password. On a change form
     * that is the current-password field alone; when every field is marked
     * new (a sign-up, or a login page that misuses the mark) nothing tells
     * them apart, and all of them take it.
     */
    val currentPasswords: List<N>
        get() = if (newPasswords.size < passwords.size) passwords - newPasswords.toSet() else passwords

    /**
     * The password the user submitted, read with [text]. On a change form
     * that is the new password: the last filled field marked new, else the
     * last filled password field, since new and confirm come after current.
     */
    fun submittedPassword(text: (N) -> String?): String? {
        fun lastFilled(fields: List<N>) = fields.asReversed().firstNotNullOfOrNull { f -> text(f)?.takeIf(String::isNotEmpty) }
        return lastFilled(newPasswords) ?: lastFilled(passwords)
    }

    /**
     * A form is a card form when it names a card number, a login when it has
     * a password, an address form when it names an address field other than
     * an email (an email alone is a username); otherwise whatever login
     * fields it has.
     * The partitions never mix: a card form's name and email fields are not
     * login fields.
     */
    val kind: FormKind = when {
        CardField.NUMBER in card -> FormKind.CARD
        passwords.isNotEmpty() -> FormKind.LOGIN
        address.keys.any { it != AddressField.EMAIL } -> FormKind.ADDRESS
        else -> FormKind.LOGIN
    }

    val isFillable: Boolean
        get() = when (kind) {
            FormKind.CARD -> card.isNotEmpty()
            FormKind.ADDRESS -> address.isNotEmpty()
            FormKind.LOGIN -> usernames.isNotEmpty() || passwords.isNotEmpty() || codes.isNotEmpty()
        }
}

/**
 * Finds the username, password and one-time-code fields of a login form.
 * Classification only: which vault entry belongs to the screen is decided
 * elsewhere.
 *
 * A field is classified only by what the app or page declares in a
 * standard vocabulary: Android autofill hints, the HTML `autocomplete`
 * value, the field type Chrome derived for it, the HTML input `type`, and
 * the Android input type. Free-form names, ids and labels are never read:
 * a field that declares nothing is not filled.
 */
object FormParser {

    private enum class Kind { USERNAME, PASSWORD, CODE }

    // Names from the standard vocabularies, compared the way
    // [PaymentAndAddress.tokens] normalizes them (case and punctuation removed):
    // View/HintConstants AUTOFILL_HINT_*, HTML autocomplete tokens, and
    // Chrome's field types (USERNAME, NEW_PASSWORD, ONE_TIME_CODE, ...).
    private val usernameNames = setOf("username", "newusername", "emailaddress", "email", "singleusername")
    private val newPasswordNames = setOf("newpassword", "accountcreationpassword", "confirmationpassword")
    private val passwordNames = setOf("password", "currentpassword") + newPasswordNames
    private val codeNames = setOf("onetimecode", "smsotpcode", "2faappotpcode", "emailotpcode")

    /** HintConstants.generateSmsOtpHintForCharacterPosition: `smsOTPCode1`, `smsOTPCode2`, ... */
    private const val SMS_OTP_POSITION_PREFIX = "smsotpcode"

    /** Chrome's `visibility` attribute for an input the page does not show. */
    private const val INVISIBLE = "invisible"

    fun <N : FieldNode<N>> parse(roots: List<N>): ParsedForm<N> {
        val usernames = ArrayList<N>()
        val passwords = ArrayList<N>()
        val newPasswords = ArrayList<N>()
        val codes = ArrayList<N>()
        val card = LinkedHashMap<CardField, N>()
        val address = LinkedHashMap<AddressField, N>()
        var webDomain: String? = null
        // Shown text fields that declare nothing, and the container each sits in.
        val undeclared = ArrayList<Pair<N, N?>>()
        val passwordParents = HashSet<N>()

        fun visit(node: N, parent: N?, ancestorsShown: Boolean) {
            val attributes = node.inputAttributes
            val shown = ancestorsShown && node.isVisible && attributes["visibility"] != INVISIBLE
            val tokens = PaymentAndAddress.tokens(node.autofillHints, attributes)
            val kind = classify(tokens, attributes, node.inputType)
            // A browser tags every DOM node of the page with its host.
            // Prefer the one carried by a login field, else take any.
            node.webDomain?.takeIf { it.isNotBlank() }?.let { domain ->
                if (webDomain == null || kind != null) webDomain = normalizeDomain(domain)
            }
            if (node.isTextField) {
                PaymentAndAddress.cardField(tokens)?.let { card.putIfAbsent(it, node) }
                PaymentAndAddress.addressField(tokens)?.let { address.putIfAbsent(it, node) }
                when (kind) {
                    // A hidden password input (Google's email page has one)
                    // is never where the user types: counting it would make
                    // an email step look like the last step of the sign-in,
                    // and fill the password into a field the page submits
                    // with the email. A hidden username stays: later steps
                    // carry one to name the account.
                    Kind.PASSWORD -> if (shown) {
                        passwords.add(node)
                        parent?.let(passwordParents::add)
                        if (tokens.any { it in newPasswordNames }) newPasswords.add(node)
                    }
                    Kind.USERNAME -> usernames.add(node)
                    Kind.CODE -> codes.add(node)
                    null -> if (shown && tokens.isEmpty()) undeclared.add(node to parent)
                }
            }
            node.children.forEach { visit(it, node, shown) }
        }
        roots.forEach { visit(it, parent = null, ancestorsShown = true) }
        if (usernames.isEmpty()) pairedUsername(undeclared, passwordParents)?.let(usernames::add)
        return ParsedForm(usernames, passwords, webDomain, codes, card, address, newPasswords)
    }

    /**
     * The account field of a login form that declares only its password: the
     * one text field that declares nothing and shares the password field's
     * container. Structure, not names: with two such fields, or the password
     * in more than one container, nothing is taken.
     */
    private fun <N> pairedUsername(undeclared: List<Pair<N, N?>>, passwordParents: Set<N>): N? {
        val container = passwordParents.singleOrNull() ?: return null
        return undeclared.filter { (_, parent) -> parent == container }.singleOrNull()?.first
    }

    /** `getWebDomain()` is documented as a bare host; scheme, port and path are stripped all the same. */
    private fun normalizeDomain(raw: String): String {
        var value = raw.trim().lowercase()
        val scheme = value.indexOf("://")
        if (scheme >= 0) value = value.substring(scheme + 3)
        value = value.substringBefore('/').substringBefore(':')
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

        when (attributes["type"]?.lowercase()) {
            "password" -> return Kind.PASSWORD
            "email" -> return Kind.USERNAME
        }

        if (inputType and InputType.TYPE_MASK_CLASS == InputType.TYPE_CLASS_TEXT) {
            when (inputType and InputType.TYPE_MASK_VARIATION) {
                InputType.TYPE_TEXT_VARIATION_PASSWORD,
                InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD,
                InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD,
                -> return Kind.PASSWORD

                InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS,
                InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS,
                -> return Kind.USERNAME
            }
        }
        return null
    }
}
