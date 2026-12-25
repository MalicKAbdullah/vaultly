package dev.abdullah.vaultkey.fill

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FormParserTest {

    /** The fixture as a submitted page, or with the user in [focus]. */
    private fun parseOrNull(fixture: String, focus: String? = null, explicit: Boolean = false) =
        FormParser.parse(JsonFieldNode.fixture(fixture), explicit) { it.label == focus }

    private fun parse(fixture: String, focus: String? = null, explicit: Boolean = false) =
        parseOrNull(fixture, focus, explicit)!!

    /** A web page of [forms], each a list of `name to attributes`. */
    private fun page(vararg forms: List<Pair<String, Map<String, String>>>, domain: String = "shop.test") = listOf(
        JsonFieldNode(
            JSONObject().put("domain", domain).put(
                "children",
                JSONArray(
                    forms.map { fields ->
                        JSONObject().put(
                            "children",
                            JSONArray(
                                fields.map { (name, attributes) ->
                                    JSONObject().put("text", true).put("domain", domain)
                                        .put("input", JSONObject(attributes + ("name" to name)))
                                },
                            ),
                        )
                    },
                ),
            ),
        ),
    )

    private fun List<JsonFieldNode>.focusedOn(name: String, explicit: Boolean = false) =
        FormParser.parse(this, explicit) { it.label == name }

    private val email = mapOf("type" to "email")
    private val password = mapOf("type" to "password")

    private fun ParsedForm<JsonFieldNode>.usernameLabels() = login.usernames.map { it.label }
    private fun ParsedForm<JsonFieldNode>.passwordLabels() = passwords.map { it.label }
    private fun ParsedForm<JsonFieldNode>.codeLabels() = login.codes.map { it.label }

    @Test
    fun `a sign-up is given nothing that is saved`() {
        val signup = page(listOf("mail" to email, "pw" to password + ("autocomplete" to "new-password")))
        for (field in listOf("mail", "pw")) {
            val form = signup.focusedOn(field)!!
            assertEquals(emptyList<JsonFieldNode>(), form.login.all)
            assertEquals(listOf("pw"), form.newPasswords.map { it.label })
        }
    }

    @Test
    fun `a password Chrome's users sign in with is a login, whatever the page calls it`() {
        val form = page(
            listOf(
                "mail" to email,
                "pw" to password + ("autocomplete" to "new-password") + ("crowdsourcing-autofill-hints" to "PASSWORD"),
            ),
        ).focusedOn("mail")!!
        assertEquals(listOf("mail", "pw"), form.login.all.map { it.label })
    }

    @Test
    fun `an email among other questions is not a login field`() {
        val contact = page(listOf("name" to mapOf("type" to "text"), "mail" to email, "message" to emptyMap()))
        assertNull(contact.focusedOn("mail"))
        assertNull(contact.focusedOn("name"))
    }

    @Test
    fun `an email alone in its form is a sign-in step unless Chrome's users give a contact address there`() {
        assertEquals(listOf("mail"), page(listOf("mail" to email)).focusedOn("mail")!!.usernameLabels())
        val known = page(listOf("mail" to email + ("crowdsourcing-autofill-hints" to "EMAIL_ADDRESS")))
        assertNull(known.focusedOn("mail"))
    }

    @Test
    fun `a search box is nobody's login field, also on a page with a login`() {
        val search = page(listOf("q" to mapOf("type" to "search")), listOf("mail" to email, "pw" to password))
        assertNull(search.focusedOn("q"))
        assertEquals(listOf("mail", "pw"), search.focusedOn("mail")!!.login.all.map { it.label })
    }

    @Test
    fun `the user's own request takes the focused field at their word`() {
        val search = page(listOf("q" to mapOf("type" to "search")))
        assertEquals(listOf("q"), search.focusedOn("q", explicit = true)!!.usernameLabels())
    }

    @Test
    fun `the account is the email beside the password, not another form's`() {
        val both = page(listOf("news" to email), listOf("mail" to email, "pw" to password))
        assertEquals(listOf("mail"), both.focusedOn("pw")!!.usernameLabels())
        assertNull(both.focusedOn("news"))
    }

    @Test
    fun `a frame from another site is answered on its own`() {
        val roots = page(listOf("mail" to email, "pw" to password)) +
            page(listOf("framePw" to password), domain = "ads.test")
        val form = roots.focusedOn("mail")!!
        assertEquals("shop.test", form.page?.host)
        assertEquals(listOf("mail", "pw"), form.login.all.map { it.label })
        assertEquals("ads.test", roots.focusedOn("framePw")!!.page?.host)
    }

    @Test
    fun `an app's own login is not part of a page it also shows`() {
        val native = JsonFieldNode(
            org.json.JSONObject(
                """{"children":[{"domain":"ads.test"},
                {"id":"mail","text":true,"hints":["username"]},{"id":"pw","text":true,"hints":["password"]}]}""",
            ),
        )
        val form = listOf(native).focusedOn("pw")!!
        assertNull(form.page)
        assertEquals(listOf("mail", "pw"), form.login.all.map { it.label })
    }

    @Test
    fun `a field takes the page of the view it is in`() {
        fun form(domain: String, scheme: String) = listOf(
            JsonFieldNode(
                org.json.JSONObject(
                    """{"domain":"$domain","scheme":"$scheme","children":[{"id":"pw","text":true,"hints":["password"]}]}""",
                ),
            ),
        ).focusedOn("pw")!!.page
        assertEquals(WebPage("shop.test", cleartext = true), form("www.shop.test:8080", "http"))
        assertEquals(WebPage("shop.test", cleartext = false), form("shop.test", "https"))
    }

    @Test
    fun `IPv6 hosts stay whole`() {
        fun host(domain: String) = page(listOf("pw" to password), domain = domain).focusedOn("pw")!!.page!!.host
        assertEquals("[fe80::1]", host("[fe80::1]"))
        assertEquals("[fe80::2]", host("https://[FE80::2]:8443/login"))
    }

    @Test
    fun `Google email page`() {
        val form = parse("google_email")
        assertEquals(listOf("identifier"), form.usernameLabels())
        assertEquals("accounts.google.com", form.page?.host)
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
            form.login, 0L,
        )
        assertEquals(listOf("ann@gmail.com"), filled.values.values.toList())
        assertFalse(filled.lastStep)
    }

    @Test
    fun `Google password page fills only the password and knows the account`() {
        val form = parse("google_password", focus = "Passwd")
        assertEquals(listOf("Passwd"), form.login.all.map { it.label })
        assertEquals(listOf("identifier"), form.accountFields.map { it.label })
        // Watching the hidden field would ask to save the login just filled.
        assertNull(form.visibleAccount)
    }

    @Test
    fun `Microsoft email then password pages`() {
        assertEquals(listOf("loginfmt"), parse("microsoft_email").usernameLabels())
        val password = parse("microsoft_password")
        assertEquals(listOf("passwd"), password.passwordLabels())
        assertEquals("login.live.com", password.page?.host)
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
        assertEquals("amazon.com", form.page?.host)
    }

    @Test
    fun `sign-up with new and confirm password`() {
        val form = parse("signup")
        assertEquals("new_username", form.accountFields.first().label)
        assertEquals(listOf("new_password", "confirm_password"), form.passwordLabels())
    }

    @Test
    fun `shipping address fields that declare nothing are nobody's`() {
        assertNull(parseOrNull("shipping_address"))
    }

    @Test
    fun `a field is never classified by its name`() {
        // `user_name` and `pin` declare no hint, autocomplete or type.
        assertNull(parseOrNull("keyword_only_login"))
        assertNull(parseOrNull("keyword_only_login", focus = "user_name"))
    }

    @Test
    fun `native app with autofill hints`() {
        val form = parse("native_app_login")
        assertEquals(listOf("email"), form.usernameLabels())
        assertEquals(listOf("password"), form.passwordLabels())
        assertNull(form.page?.host)
    }

    @Test
    fun `a WebView's domain is reported as parsed, trust is decided elsewhere`() {
        assertEquals("accounts.google.com", parse("webview_claiming_domain").page?.host)
    }

    @Test
    fun `one-time-code autocomplete is a code field, not a password`() {
        val form = parse("otp_autocomplete")
        assertEquals(listOf("pin"), form.codeLabels())
        assertEquals(emptyList<String>(), form.passwordLabels())
    }

    @Test
    fun `a code field named but not declared is not a code field`() {
        for (fixture in listOf("otp_by_name", "otp_boxes")) {
            assertEquals(emptyList<String>(), parseOrNull(fixture)?.codeLabels().orEmpty())
        }
    }

    @Test
    fun `boxes declared one-time-code are a code in order`() {
        assertEquals(listOf("d0", "d1", "d2", "d3", "d4", "d5"), parse("otp_boxes_tagged").codeLabels())
    }

    @Test
    fun `a zip code or a lone one-character field is not a one-time code`() {
        for (fixture in listOf("not_otp_zip", "shipping_address")) {
            assertEquals(emptyList<String>(), parseOrNull(fixture)?.codeLabels().orEmpty())
        }
    }

    @Test
    fun `a code field Chrome typed from autocomplete is a code field`() {
        assertEquals(listOf("code"), parse("otp_chrome_type").codeLabels())
    }

    @Test
    fun `a checkout card form is a card form and its email is not a login field`() {
        val form = parse("checkout_card")
        assertEquals(FormKind.CARD, form.kind)
        assertEquals(
            setOf(CardField.HOLDER, CardField.NUMBER, CardField.EXP_COMBINED, CardField.CVC),
            form.card.keys,
        )
        assertNull(parseOrNull("checkout_card", focus = "email")?.takeIf { it.kind == FormKind.LOGIN })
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
        assertTrue(parseOrNull("otp_by_name")?.kind != FormKind.ADDRESS)
    }

    @Test
    fun `a change form fills only the current password`() {
        val form = parse("change_password")
        assertEquals(listOf("current_password", "new_password", "confirm_password"), form.passwordLabels())
        assertEquals(listOf("current_password"), form.login.passwords.map { it.label })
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
    fun `a sign-up submits its new password`() {
        val form = parse("signup")
        val typed = mapOf("new_password" to "pw", "confirm_password" to "pw")
        assertEquals("pw", form.submittedPassword { typed[it.label] })
    }

    @Test
    fun `a login form submits its one password`() {
        val form = parse("github_login")
        assertEquals(form.passwordLabels(), form.login.passwords.map { it.label })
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
