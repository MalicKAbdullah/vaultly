package dev.abdullah.vaultkey.fill

import android.content.Context
import android.content.pm.PackageManager

/** What the user calls an installed app. */
object AppLabel {
    /** The app's label; its package name when the app is gone or hidden from Vaultly. */
    fun of(context: Context, packageName: String): String {
        val pm = context.packageManager
        return try {
            pm.getApplicationLabel(pm.getApplicationInfo(packageName, 0)).toString()
        } catch (_: PackageManager.NameNotFoundException) {
            packageName
        }
    }
}
