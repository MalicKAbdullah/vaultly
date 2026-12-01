package dev.abdullah.vaultkey.vault

import android.content.Context
import android.util.Base64
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import javax.crypto.Cipher
import javax.crypto.KeyGenerator

/**
 * A fingerprint key enabled in 1.10.0 must open in the fill sheet after an
 * in-place upgrade. 1.10.0's BiometricKeyVault wrote it as below (copied
 * from that release, not from [VaultKeyWrap]); the Keystore key under the
 * same alias is stood in for by a software AES key.
 */
@RunWith(RobolectricTestRunner::class)
class VaultKeyWrapCompatTest {
    private val context: Context = ApplicationProvider.getApplicationContext()

    private fun storeLike1100(vaultKey: ByteArray, wrapping: javax.crypto.SecretKey) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, wrapping)
        val blob = cipher.iv + cipher.doFinal(vaultKey)
        context.getSharedPreferences("vaultly_biometric_key", Context.MODE_PRIVATE).edit()
            .putString("wrapped_key", Base64.encodeToString(blob, Base64.NO_WRAP)).commit()
    }

    @Test
    fun `a key wrapped by 1_10_0 unwraps to the same vault key`() {
        val vaultKey = ByteArray(32) { it.toByte() }
        val wrapping = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
        storeLike1100(vaultKey, wrapping)

        val wrap = VaultKeyWrap(context)
        assertTrue(wrap.hasWrappedKey())
        val ready = wrap.prepareUnwrap(wrapping) as VaultKeyWrap.Unwrap.Ready
        // The prompt hands back the same cipher it was given, now authorized.
        assertArrayEquals(vaultKey, wrap.unwrap(ready, ready.cipher))
    }

    @Test
    fun `no Keystore key means the key is missing, not ready`() {
        storeLike1100(ByteArray(32), KeyGenerator.getInstance("AES").apply { init(256) }.generateKey())
        assertSame(VaultKeyWrap.Unwrap.Missing, VaultKeyWrap(context).prepareUnwrap(null))
    }
}
