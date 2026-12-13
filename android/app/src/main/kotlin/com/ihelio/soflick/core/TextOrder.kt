package com.ihelio.soflick.core

import java.text.Normalizer
import java.util.Locale

/** What the TV's own labels need: no case or accent surprises, "HDMI 2" before "HDMI 10", and CJK left as typed. */
object TextOrder {
    private val marks = Regex("\\p{M}+")
    private val runs = Regex("\\d+|\\D+")

    private fun fold(text: String): String =
        Normalizer.normalize(text, Normalizer.Form.NFKD).replace(marks, "").lowercase(Locale.ROOT)

    fun contains(haystack: String, needle: String): Boolean = fold(haystack).contains(fold(needle))

    fun compare(a: String, b: String): Int {
        val left = runs.findAll(fold(a)).map { it.value }.toList()
        val right = runs.findAll(fold(b)).map { it.value }.toList()
        for (i in 0 until minOf(left.size, right.size)) {
            val x = left[i]
            val y = right[i]
            val result = if (x[0].isAsciiDigit() && y[0].isAsciiDigit()) compareNumbers(x, y) else x.compareTo(y)
            if (result != 0) return result
        }
        return left.size.compareTo(right.size)
    }

    private fun Char.isAsciiDigit() = this in '0'..'9'

    private fun compareNumbers(x: String, y: String): Int {
        val a = x.trimStart('0')
        val b = y.trimStart('0')
        return if (a.length != b.length) a.length.compareTo(b.length) else a.compareTo(b)
    }
}
