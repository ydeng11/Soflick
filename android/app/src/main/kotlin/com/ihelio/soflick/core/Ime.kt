package com.ihelio.soflick.core

/**
 * iOS "marked text" is a pre-edit buffer (Pinyin, kana) that must not reach the TV. Android keyboards also
 * mark ordinary Latin and Korean words while they are being typed, so only a composition in a language
 * that has a pre-edit step is held back; everything else streams and `LiveFieldSync` turns an
 * autocorrect into a delete plus an insert.
 */
object Ime {
    private val preEditLanguages = setOf("zh", "yue", "ja")

    private fun primaryLanguage(tag: String?): String? = tag?.trim()?.lowercase()?.split('-', '_')?.firstOrNull()?.takeIf { it.isNotEmpty() }

    private fun hasPreEdit(tag: String?) = primaryLanguage(tag) in preEditLanguages

    /** Gboard reports no language until the user adds a second one; it then types in the phone's languages. */
    fun isPreEdit(hasComposition: Boolean, languageTag: String?, phoneLanguages: List<String>): Boolean =
        hasComposition && if (primaryLanguage(languageTag) == null) phoneLanguages.any(::hasPreEdit) else hasPreEdit(languageTag)

    /** Go is refused only for a known pre-edit language; otherwise the visible text is what the user means to send. */
    fun refusesSubmit(hasComposition: Boolean, languageTag: String?): Boolean = hasComposition && hasPreEdit(languageTag)
}
