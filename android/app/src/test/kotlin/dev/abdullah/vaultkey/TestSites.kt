package dev.abdullah.vaultkey

import dev.abdullah.vaultkey.fill.EquivalentDomains
import dev.abdullah.vaultkey.vault.PublicSuffixes
import dev.abdullah.vaultkey.vault.Sites
import java.io.File

/** The site lists the app ships. */
val bundledSites: Sites = Sites(
    File("src/main/res/raw/public_suffix_list.txt").useLines { PublicSuffixes.parse(it) },
    EquivalentDomains.parse(File("src/main/res/raw/equivalent_domains.json").readText()),
)
