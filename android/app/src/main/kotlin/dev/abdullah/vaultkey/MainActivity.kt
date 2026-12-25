package dev.abdullah.vaultkey

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * The app as opened from the launcher. Any app can start it with any
 * intent, so it reads nothing from its intent and never sets a result;
 * requests are answered in [AutofillRequestActivity] and
 * [CredentialProviderActivity].
 */
// FlutterFragmentActivity is required by local_auth (biometric prompt).
class MainActivity : FlutterFragmentActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Block screenshots and hide vault contents in the recents preview.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        registerAppChannels(flutterEngine, this)
    }
}
