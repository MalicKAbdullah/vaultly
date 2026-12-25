package dev.abdullah.vaultkey.fill

import android.content.Context

/** A [RequestTarget] in the user's words, for the question whether to trust it. */
object TargetLabel {
    fun of(context: Context, target: RequestTarget): String = when (target) {
        is RequestTarget.Web -> page(target.host, target.cleartext)
        is RequestTarget.App -> {
            val app = AppLabel.of(context, target.packageName)
            target.claimedPage?.let { "$app, showing ${page(it.host, it.cleartext)}" } ?: app
        }
    }

    private fun page(host: String, cleartext: Boolean) = if (cleartext) "http://$host" else host
}
