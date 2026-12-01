package dev.abdullah.vaultkey.fill

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class FormParserTest {

    private fun parse(fixture: String) = FormParser.parse(JsonFieldNode.fixture(fixture))

    private fun ParsedForm<JsonFieldNode>.usernameLabels() = usernames.map { it.label }
    private fun ParsedForm<JsonFieldNode>.passwordLabels() = passwords.map { it.label }

    @Test
    fun `Google email page`() {
        val form = parse("google_email")
        assertEquals(listOf("identifier"), form.usernameLabels())
        assertEquals("accounts.google.com", form.webDomain)
    }

    @Test
    fun `a password field the page hides is not a login field`() {
        // Google's email page carries an invisible `hiddenPassword` input.
        assertEquals(emptyList<String>(), parse("google_email").passwordLabels())
    }

    @Test
    fun `a password field inside a hidden view is not a login field`() {
        val form = parse("native_hidden_password")
        assertEquals(listOf("email"), form.usernameLabels())
        assertEquals(emptyList<String>(), form.passwordLabels())
    }

    @Test
    fun `filling Google's email page leaves the password step to come`() {
        val form = parse("google_email")
        val filled = FillValues.of(
            "ann@gmail.com", "pw", null,
            form.usernames, form.passwords, form.codes, 0L,
        )
        assertEquals(listOf("ann@gmail.com"), filled.values.values.toList())
        assertFalse(filled.lastStep)
    }

    @Test
    fun `Google password page keeps the hidden username field`() {
        val form = parse("google_password")
        assertEquals(listOf("identifier"), form.usernameLabels())
        assertEquals(listOf("Passwd"), form.passwordLabels())
    }

    @Test
    fun `Microsoft email then password pages`() {
        assertEquals(listOf("loginfmt"), parse("microsoft_email").usernameLabels())
        val password = parse("microsoft_password")
        assertEquals(listOf("passwd"), password.passwordLabels())
        assertEquals("login.live.com", password.webDomain)
    }

    @Test
    fun `GitHub login`() {
        val form = parse("github_login")
        assertEquals(listOf("login"), form.usernameLabels())
        assertEquals(listOf("password"), form.passwordLabels())
    }

    @Test
    fun `Amazon sign-in reports the host without www`() {
        val form = parse("amazon_signin")
        assertEquals(listOf("email"), form.usernameLabels())
        assertEquals(listOf("password"), form.passwordLabels())
        assertEquals("amazon.com", form.webDomain)
    }

    @Test
    fun `sign-up with new and confirm password`() {
        val form = parse("signup")
        assertEquals(listOf("new_username"), form.usernameLabels())
        assertEquals(listOf("new_password", "confirm_password"), form.passwordLabels())
    }

    @Test
    fun `shipping address fields are not passwords`() {
        val form = parse("shipping_address")
        assertEquals(emptyList<String>(), form.passwordLabels())
        assertEquals(emptyList<String>(), form.usernameLabels())
        assertFalse(form.isFillable)
    }

    @Test
    fun `a field is never classified by its name`() {
        // `user_name` and `pin` declare no hint, autocomplete or type.
        val form = parse("keyword_only_login")
        assertEquals(emptyList<String>(), form.usernameLabels())
        assertEquals(emptyList<String>(), form.passwordLabels())
        assertFalse(form.isFillable)
    }

    @Test
    fun `native app with autofill hints`() {
        val form = parse("native_app_login")
        assertEquals(listOf("email"), form.usernameLabels())
        assertEquals(listOf("password"), form.passwordLabels())
        assertNull(form.webDomain)
    }

    @Test
    fun `a WebView's domain is reported as parsed, trust is decided elsewhere`() {
        assertEquals("accounts.google.com", parse("webview_claiming_domain").webDomain)
    }

    @Test
    fun `one-time-code autocomplete is a code field, not a password`() {
        val form = parse("otp_autocomplete")
        assertEquals(listOf("pin"), form.codes.map { it.label })
        assertEquals(emptyList<String>(), form.passwordLabels())
    }

    @Test
    fun `a code field named but not declared is not a code field`() {
        assertEquals(0, parse("otp_by_name").codes.size)
        assertEquals(0, parse("otp_boxes").codes.size)
    }

    @Test
    fun `boxes declared one-time-code are a code in order`() {
        assertEquals(listOf("d0", "d1", "d2", "d3", "d4", "d5"), parse("otp_boxes_tagged").codes.map { it.label })
    }

    @Test
    fun `a zip code or a lone one-character field is not a one-time code`() {
        assertEquals(emptyList<String>(), parse("not_otp_zip").codes.map { it.label })
        assertEquals(emptyList<String>(), parse("shipping_address").codes.map { it.label })
    }

    @Test
    fun `a code field Chrome typed from autocomplete is a code field`() {
        assertEquals(listOf("code"), parse("otp_chrome_type").codes.map { it.label })
    }

    @Test
    fun `a checkout card form is a card form and its email is not a login field`() {
        val form = parse("checkout_card")
        assertEquals(FormKind.CARD, form.kind)
        assertEquals(
            setOf(CardField.HOLDER, CardField.NUMBER, CardField.EXP_COMBINED, CardField.CVC),
            form.card.keys,
        )
        assertEquals(listOf("email"), form.usernameLabels())
    }

    @Test
    fun `a shipping form is an address form`() {
        val form = parse("checkout_address")
        assertEquals(FormKind.ADDRESS, form.kind)
        assertEquals(
            setOf(AddressField.FULL_NAME, AddressField.STREET, AddressField.POSTAL, AddressField.EMAIL),
            form.address.keys,
        )
    }

    @Test
    fun `login forms stay login forms`() {
        assertEquals(FormKind.LOGIN, parse("github_login").kind)
        assertEquals(FormKind.LOGIN, parse("signup").kind)
        assertEquals(FormKind.LOGIN, parse("google_email").kind)
    }

    @Test
    fun `an email field alone is not an address form`() {
        assertEquals(FormKind.LOGIN, parse("otp_by_name").kind)
    }

    @Test
    fun `a change form fills only the current password`() {
        val form = parse("change_password")
        assertEquals(listOf("current_password", "new_password", "confirm_password"), form.passwordLabels())
        assertEquals(listOf("current_password"), form.currentPasswords.map { it.label })
    }

    @Test
    fun `a change form submits the new password`() {
        val form = parse("change_password")
        val typed = mapOf("current_password" to "old", "new_password" to "fresh", "confirm_password" to "fresh")
        assertEquals("fresh", form.submittedPassword { typed[it.label] })
    }

    @Test
    fun `a change form without autocomplete still submits the new password`() {
        val form = parse("change_password_untagged")
        val typed = mapOf("user[old_password]" to "old", "user[password]" to "fresh", "user[password_confirmation]" to "fresh")
        assertEquals("fresh", form.submittedPassword { typed[it.label] })
    }

    @Test
    fun `a sign-up form, all new, takes the password in every field`() {
        val form = parse("signup")
        assertEquals(form.passwordLabels(), form.currentPasswords.map { it.label })
        val typed = mapOf("new_password" to "pw", "confirm_password" to "pw")
        assertEquals("pw", form.submittedPassword { typed[it.label] })
    }

    @Test
    fun `a login form submits its one password`() {
        val form = parse("github_login")
        assertEquals(form.passwordLabels(), form.currentPasswords.map { it.label })
        assertEquals("pw", form.submittedPassword { if (it.label == "password") "pw" else null })
    }

    @Test
    fun `a native username without a hint is found by its email input type`() {
        val form = parse("native_login_email_type")
        assertEquals(listOf("field_a"), form.usernameLabels())
        assertEquals(listOf("field_b"), form.passwordLabels())
    }

    @Test
    fun `a native username without a hint is the one text field beside the password`() {
        // The search box outside the login container is not paired.
        val form = parse("native_login_no_hints")
        assertEquals(listOf("account"), form.usernameLabels())
        assertEquals(listOf("secret"), form.passwordLabels())
    }

    @Test
    fun `two undeclared text fields beside the password are not guessed between`() {
        val form = parse("native_login_ambiguous")
        assertEquals(emptyList<String>(), form.usernameLabels())
        assertEquals(listOf("secret"), form.passwordLabels())
    }
}
