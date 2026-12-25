package dev.abdullah.vaultkey.vault

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class PublicSuffixesTest {
    private val bundled = File("src/main/res/raw/public_suffix_list.txt").useLines { PublicSuffixes.parse(it) }

    @Test
    fun `hosts of one owner share a site`() {
        assertEquals("google.com", bundled.siteOf("accounts.google.com"))
        assertEquals("bank.co.uk", bundled.siteOf("login.bank.co.uk"))
    }

    @Test
    fun `customers of a hosting service do not`() {
        assertEquals("ann.github.io", bundled.siteOf("ann.github.io"))
        assertEquals("bob.github.io", bundled.siteOf("www.bob.github.io"))
    }

    @Test
    fun `wildcard rules and their exceptions`() {
        assertEquals("shop.town.ck", bundled.siteOf("a.shop.town.ck"))
        assertEquals("www.ck", bundled.siteOf("a.www.ck"))
    }

    @Test
    fun `a name without a registrable domain is a site of its own`() {
        for (host in listOf("192.168.1.10", "localhost", "co.uk", "[::1]")) assertEquals(host, bundled.siteOf(host))
    }

    @Test
    fun `public suffixes are told apart from registrable domains`() {
        assertTrue(bundled.isPublicSuffix("co.uk"))
        assertTrue(bundled.isPublicSuffix("github.io"))
        assertFalse(bundled.isPublicSuffix("google.com"))
        assertFalse(bundled.isPublicSuffix("10.0.0.1"))
    }
}
