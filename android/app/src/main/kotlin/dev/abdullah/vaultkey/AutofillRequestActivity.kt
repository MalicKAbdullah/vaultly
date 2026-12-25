package dev.abdullah.vaultkey

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * The full app, started to answer one autofill request: a fill that needs
 * the master password, or a submitted login to save (see
 * [AutofillRequestSession]). Not exported: its intent says who receives a
 * login, so only Vaultly itself may write it.
 */
// FlutterFragmentActivity is required by local_auth (biometric prompt).
class AutofillRequestActivity : FlutterFragmentActivity() {

    companion object {
        /** Saves the login [dev.abdullah.vaultkey.fill.PendingSave] holds. Any other action is a fill request. */
        const val ACTION_SAVE = "dev.abdullah.vaultkey.action.SAVE_LOGIN"
    }

    private lateinit var session: AutofillRequestSession

    override fun onCreate(savedInstanceState: Bundle?) {
        // Flutter asks for the channels while super.onCreate runs.
        session = AutofillRequestSession(this)
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        registerAppChannels(flutterEngine, this, session)
    }

    override fun onDestroy() {
        session.close(isFinishing)
        super.onDestroy()
    }
}
