package dev.abdullah.vaultkey.fill

import dev.abdullah.vaultkey.vault.Totp
import dev.abdullah.vaultkey.vault.TotpParams

/** What to write into a page's fields, and whether that finishes the sign-in. */
class FillValues<K>(val values: Map<K, String>, val lastStep: Boolean) {
    companion object {
        /**
         * [LoginFields.codes] holds one field for a single code input, or one
         * per digit for a row of single-character boxes. A page asking for a
         * code needs [totp]; without one nothing is filled for it. A value
         * the entry lacks is left out, so it never clears what was typed.
         */
        fun <K> of(
            username: String,
            password: String,
            totp: TotpParams?,
            fields: LoginFields<K>,
            nowMillis: Long,
        ): FillValues<K> {
            val out = LinkedHashMap<K, String>()
            if (username.isNotEmpty()) fields.usernames.forEach { out[it] = username }
            if (password.isNotEmpty()) fields.passwords.forEach { out[it] = password }
            var lastStep = fields.passwords.isNotEmpty() && totp == null
            if (fields.codes.isNotEmpty() && totp != null) {
                val code = Totp.code(totp, nowMillis)
                if (fields.codes.size == 1) {
                    out[fields.codes.single()] = code
                } else {
                    // A row of one-digit boxes: one digit each, extra boxes stay empty.
                    fields.codes.zip(code.toList()).forEach { (field, digit) -> out[field] = digit.toString() }
                }
                lastStep = true
            }
            return FillValues(out, lastStep)
        }
    }
}
