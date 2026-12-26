package dev.abdullah.vaultkey.fill

import android.content.Context
import dev.abdullah.vaultkey.vault.MatchTarget

/** What this device knows for certain about [RequestTarget]s: Android's site verification and the user's choices. */
object FillTargets {
    /** Asks the package manager: keep it off the main thread. */
    fun facts(context: Context, target: RequestTarget): MatchTarget {
        val choices = RememberedChoices(context)
        val chosen = choices.of(target).toSet()
        return when (target) {
            is RequestTarget.Web -> MatchTarget(target.host, null, linkedIds = chosen, cleartext = target.cleartext)
            is RequestTarget.App ->
                MatchTarget(
                    null, target.packageName, AppSites.verified(context, target.packageName), chosen,
                    claimedHost = target.claimedPage?.host, cleartext = target.cleartext,
                    appChosenIds = if (target.claimedPage == null) emptySet() else choices.of(target.copy(claimedPage = null)).toSet(),
                )
        }
    }
}
