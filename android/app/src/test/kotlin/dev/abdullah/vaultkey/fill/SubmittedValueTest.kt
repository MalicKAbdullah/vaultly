package dev.abdullah.vaultkey.fill

import org.junit.Assert.assertEquals
import org.junit.Test

class SubmittedValueTest {
    @Test
    fun `the mark that gets a save offered never reaches the vault`() {
        assertEquals("p4ss \$1 ✓", SubmittedValue.read("p4ss \$1 ✓\uE000"))
        assertEquals("typed", SubmittedValue.read("typed"))
    }
}
