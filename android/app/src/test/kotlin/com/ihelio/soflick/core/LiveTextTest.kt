package com.ihelio.soflick.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class LiveTextTest {
    @Test fun committedEditsPreserveUnchangedPrefixAndCountSupplementaryUnicodeOnce() {
        val append = LiveTextEdit.of("中", "中文𠮷")
        assertEquals(0, append.deleteCount)
        assertEquals("文𠮷", append.insert)
        val middle = LiveTextEdit.of("中文𠮷", "中间")
        assertEquals("Deleting a supplementary character must not remove an extra TV character", 2, middle.deleteCount)
        assertEquals("间", middle.insert)
        val clear = LiveTextEdit.of("中文𠮷", "")
        assertEquals(3, clear.deleteCount)
        assertTrue(clear.insert.isEmpty())
        assertTrue(LiveTextEdit.of("中文", "中文").isEmpty)
        try { LiveTextEdit.of("", "中".repeat(2001)); fail() } catch (e: RemoteException) {}
    }

    @Test fun autocorrectBecomesADeleteAndInsertSoTheTvFieldFollowsTheKeyboard() {
        // Android keyboards rewrite the word being typed ("teh" to "the"); the TV only understands deletes and inserts.
        val edit = LiveTextEdit.of("hello teh", "hello the")
        assertEquals(2, edit.deleteCount)
        assertEquals("he", edit.insert)
    }

    @Test fun firstEditReplacesTheWholeTvFieldThenOnlyDiffsAreSent() {
        var sync = LiveFieldSync()
        assertEquals("Opening the keyboard alone must not touch the TV field", emptyList<LiveFieldOperation>(), sync.operations(""))
        sync = sync.confirm("")
        assertFalse(sync.replacedField)
        assertEquals("Hidden earlier text must be overwritten, not appended to", listOf(LiveFieldOperation.ReplaceAll("cat")), sync.operations("cat"))
        sync = sync.confirm("cat")
        assertEquals(listOf(LiveFieldOperation.Insert("s")), sync.operations("cats"))
        sync = sync.confirm("cats")
        assertEquals(listOf(LiveFieldOperation.Delete(2), LiveFieldOperation.Insert("r")), sync.operations("car"))
        sync = sync.confirm("car")
        assertEquals("Clearing after the first edit empties the TV field", listOf(LiveFieldOperation.Delete(3)), sync.operations(""))
        try { LiveFieldSync().operations("中".repeat(2001)); fail() } catch (e: RemoteException) {}
    }
}

class ImeTest {
    @Test fun aLatinWordBeingComposedStreamsToTheTv() {
        // Gboard marks every word it is still autocorrecting; holding those back would leave the TV a word behind.
        assertFalse(Ime.isPreEdit(true, "en-US"))
        assertFalse(Ime.isPreEdit(true, "ko-KR"))
        assertFalse(Ime.isPreEdit(false, "en-US"))
    }

    @Test fun pinyinKanaAndCantoneseStayOnThePhoneUntilCommitted() {
        for (tag in listOf("zh-CN", "zh_TW", "ZH-Hans", "yue-HK", "ja-JP", "ja")) {
            assertTrue(tag, Ime.isPreEdit(true, tag))
            assertFalse("A committed $tag string is just text", Ime.isPreEdit(false, tag))
        }
    }

    @Test fun anUnknownKeyboardLanguageIsTreatedAsPreEditSoHalfASyllableNeverLeaks() {
        assertTrue(Ime.isPreEdit(true, null))
        assertTrue(Ime.isPreEdit(true, ""))
        assertTrue(Ime.isPreEdit(true, "  "))
    }

    @Test fun goIsRefusedOnlyForAKnownPreEditLanguage() {
        assertTrue(Ime.refusesSubmit(true, "zh-CN"))
        assertFalse(Ime.refusesSubmit(false, "zh-CN"))
        assertFalse("The visible Latin word is what the user wants to send", Ime.refusesSubmit(true, "en-US"))
        assertFalse("An unknown language must not make Go do nothing forever", Ime.refusesSubmit(true, null))
    }
}
