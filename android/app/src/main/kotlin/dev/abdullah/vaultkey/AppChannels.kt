package dev.abdullah.vaultkey

import dev.abdullah.vaultkey.fill.FillSessionChannel
import dev.abdullah.vaultkey.fill.MatchChannel
import dev.abdullah.vaultkey.print.EmergencyKitPrinter
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** The channels the full app uses, in whichever activity shows it. [session] is the autofill request that activity answers, if any. */
fun registerAppChannels(
    engine: FlutterEngine,
    activity: FlutterFragmentActivity,
    session: AutofillRequestSession? = null,
) {
    val messenger = engine.dartExecutor.binaryMessenger
    fun register(name: String, handler: MethodChannel.MethodCallHandler) =
        MethodChannel(messenger, name).setMethodCallHandler(handler)
    register(BiometricKeyVault.CHANNEL, BiometricKeyVault(activity))
    register(CredentialChannel.CHANNEL, CredentialChannel(activity))
    register(FillSessionChannel.CHANNEL, FillSessionChannel(activity))
    register(MatchChannel.CHANNEL, MatchChannel(activity))
    register(EmergencyKitPrinter.CHANNEL, EmergencyKitPrinter(activity))
    register(AutofillChannel.CHANNEL, AutofillChannel(activity, session))
}
