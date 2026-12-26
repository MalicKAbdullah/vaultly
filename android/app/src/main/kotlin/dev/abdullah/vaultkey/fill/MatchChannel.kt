package dev.abdullah.vaultkey.fill

import android.content.Context
import android.os.Handler
import android.os.Looper
import dev.abdullah.vaultkey.vault.EntryMatcher
import dev.abdullah.vaultkey.vault.Matchable
import dev.abdullah.vaultkey.vault.Sites
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Lets the Flutter screens ask which entries belong to a page or app, so
 * the picker, the save screen and Credential Manager follow the same rules
 * as the fingerprint sheet.
 */
class MatchChannel(private val context: Context) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "vaultly/match"
        private val worker = Executors.newSingleThreadExecutor()
    }

    private class Entry(override val id: String, override val title: String, override val urls: List<String>) : Matchable

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "rank") return result.notImplemented()
        val host = call.argument<String>("domain")
        val cleartext = call.argument<Boolean>("cleartext")!!
        val packageName = call.argument<String>("package")
        val entries = call.argument<List<Map<String, Any>>>("entries")!!.map {
            @Suppress("UNCHECKED_CAST")
            Entry(it["id"] as String, it["title"] as String, it["urls"] as List<String>)
        }
        val main = Handler(Looper.getMainLooper())
        // Reads the site lists and asks the package manager.
        worker.execute {
            val target = when {
                host != null -> RequestTarget.Web(host, browserPackage = "", cleartext)
                else -> RequestTarget.App(
                    packageName!!,
                    AppSigners.of(context, packageName)?.let(RequestTarget::fingerprint),
                    claimedPage = call.argument<String>("claimedDomain")?.let { WebPage(it, cleartext) },
                )
            }
            val matcher = EntryMatcher(Sites.get(context))
            val facts = FillTargets.facts(context, target)
            val answer = matcher.rank(entries, facts).map { (entry, _) ->
                mapOf("id" to entry.id, "savedHere" to (matcher.matchAddress(entry, facts) != null))
            }
            main.post { result.success(answer) }
        }
    }
}
