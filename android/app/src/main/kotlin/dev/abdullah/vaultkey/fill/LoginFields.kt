package dev.abdullah.vaultkey.fill

/** The fields of one login step that a saved login may be written into. */
data class LoginFields<N>(val usernames: List<N>, val passwords: List<N>, val codes: List<N>) {
    val all: List<N> get() = usernames + passwords + codes

    fun <M> map(to: (N) -> M): LoginFields<M> = LoginFields(usernames.map(to), passwords.map(to), codes.map(to))
}
