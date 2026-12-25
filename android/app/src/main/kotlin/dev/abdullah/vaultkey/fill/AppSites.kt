package dev.abdullah.vaultkey.fill

import android.content.Context
import android.content.pm.PackageManager
import android.content.pm.verify.domain.DomainVerificationManager
import android.content.pm.verify.domain.DomainVerificationUserState
import android.os.Build

/**
 * The websites that vouch for an installed app. Android checks each one's
 * Digital Asset Links file against the app's signing certificate when the
 * app is installed and keeps the answer, so reading it needs no network.
 */
object AppSites {
    /**
     * Empty before Android 12, which has no way to ask, and for an app no
     * site vouches for. A host the user merely allowed to open in the app
     * is not verified and is left out.
     */
    fun verified(context: Context, packageName: String): Set<String> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return emptySet()
        val state = try {
            context.getSystemService(DomainVerificationManager::class.java).getDomainVerificationUserState(packageName)
        } catch (_: PackageManager.NameNotFoundException) {
            null
        } ?: return emptySet()
        return state.hostToStateMap
            .filterValues { it == DomainVerificationUserState.DOMAIN_STATE_VERIFIED }
            // A verified wildcard host vouches for its whole domain.
            .keys.mapTo(LinkedHashSet()) { it.removePrefix("*.") }
    }
}
