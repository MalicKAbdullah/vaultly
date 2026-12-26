package dev.abdullah.vaultkey.fill

import android.os.Build
import android.service.autofill.SaveInfo
import android.service.autofill.TextValueSanitizer
import android.view.autofill.AutofillId
import androidx.annotation.RequiresApi
import java.util.regex.Pattern

/**
 * Makes Android offer to save a generated password.
 *
 * Android offers to save only when a field differs from what autofill put
 * in it, so a filled, untouched password would be lost. A sanitizer on the
 * new-password fields appends [MARK] to the value Android compares, which
 * therefore always differs; Android hands that same value to the save
 * request, where [read] takes the mark off again.
 */
object SubmittedValue {
    /** A private-use character: no keyboard types it. */
    private const val MARK = '\uE000'

    @RequiresApi(Build.VERSION_CODES.P)
    fun markNewPasswords(save: SaveInfo.Builder, ids: List<AutofillId>) {
        if (ids.isEmpty()) return
        save.addSanitizer(TextValueSanitizer(Pattern.compile("^([\\s\\S]*)$"), "$1$MARK"), *ids.toTypedArray())
    }

    /** The text the user submitted, from the value a save request reports. */
    fun read(value: String): String = value.trimEnd(MARK)
}
