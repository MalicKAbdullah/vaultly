package dev.abdullah.vaultkey.fill

import android.app.Activity
import android.app.AlertDialog
import android.os.Bundle
import android.widget.Toast
import androidx.annotation.RequiresApi

/**
 * Behind a long press on a keyboard chip: asks whether to stop offering on
 * this site or app. It reads nothing from the vault, so there is no unlock.
 */
@RequiresApi(android.os.Build.VERSION_CODES.O)
class NeverOfferActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val target = FillRequestIntents.target(intent)
        AlertDialog.Builder(this)
            .setTitle("Never offer here?")
            .setMessage("Vaultly will stop offering on ${TargetLabel.of(this, target)}. You can undo this in Vaultly's Settings.")
            .setPositiveButton("Never offer here") { _, _ -> confirm(this, target) }
            .setNegativeButton("Cancel", null)
            .setOnDismissListener { finish() }
            .show()
    }

    companion object {
        /** Lists [target] and says so. */
        fun confirm(activity: Activity, target: RequestTarget) {
            NeverOffer(activity).add(target)
            Toast.makeText(activity, "Vaultly won't offer here again", Toast.LENGTH_SHORT).show()
        }
    }
}
