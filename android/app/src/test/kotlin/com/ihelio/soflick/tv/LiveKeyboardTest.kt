package com.ihelio.soflick.tv

import com.ihelio.soflick.core.RemoteButton
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private fun focus(changed: Boolean? = null, focused: Boolean = true) =
    JSONObject("""{"currentWidget":{"focus":$focused}${if (changed != null) ""","focusChanged":$changed""" else ""}}""")

class LiveKeyboardDemoTest {
    @Test fun focusOpensOneSessionAndOwnTextUpdatesDoNotResetIt() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.keyboard.applyStatus(focus(true))
        val first = model.keyboard.session
        assertNotNull(first)
        model.updateLiveText("中文", false)
        model.keyboard.applyStatus(focus(false))
        assertEquals(first!!.id, model.keyboard.session?.id)
        assertEquals("中文", model.keyboard.draft)
        model.keyboard.applyStatus(focus(true))
        assertNotEquals("Moving to another TV field must not replay the preceding field's draft", first.id, model.keyboard.session?.id)
        assertEquals("", model.keyboard.draft)
    }

    @Test fun dismissingTheSheetDoesNotReopenItUntilAnotherFocusEvent() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.keyboard.applyStatus(focus())
        model.closeLiveKeyboard()
        model.keyboard.applyStatus(focus(false))
        assertNull(model.keyboard.session)
        model.keyboard.applyStatus(focus(focused = false))
        model.keyboard.applyStatus(focus())
        assertNotNull(model.keyboard.session)
        model.disconnect()
        assertNull("Background/disconnect must close automatic typing even in the offline preview", model.keyboard.session)
    }

    @Test fun keyboardButtonResumesTheReportedFieldWithoutSelectingAnApp() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.keyboard.applyStatus(focus())
        val first = model.keyboard.session?.id
        model.closeLiveKeyboard()
        model.openTVKeyboard()
        assertNotNull(model.keyboard.session)
        assertNotEquals(first, model.keyboard.session?.id)
        assertEquals("Reopening must not replay the previous phone contribution", "", model.keyboard.draft)
    }

    @Test fun okReopensDismissedTypingForTheStillFocusedTvField() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.keyboard.applyStatus(focus())
        model.updateLiveText("previous contribution", false)
        model.closeLiveKeyboard()
        model.press(RemoteButton.Ok)
        assertNotNull("OK on an already reported input must reopen phone typing without needing a new TV focus event", model.keyboard.session)
        assertEquals("Reopening must not replay text already sent to the TV", "", model.keyboard.draft)
        assertNotEquals("Reopening typing must not submit the focused browser form", "Demo: ENTER", model.notice)
    }

    @Test fun okWithoutReportedEditableFocusRemainsAnOrdinaryTvSelection() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.press(RemoteButton.Ok)
        assertNull("A highlighted control is not proof of an editable TV field", model.keyboard.session)
        assertEquals("Demo: ENTER", model.notice)
        model.keyboard.applyStatus(focus())
        model.closeLiveKeyboard()
        model.keyboard.applyStatus(focus(focused = false))
        model.press(RemoteButton.Ok)
        assertNull("An old input focus must not authorize typing after blur", model.keyboard.session)
    }

    @Test fun preEditTextCannotReplaceTheCommittedDraftOrSubmit() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.keyboard.applyStatus(focus())
        model.updateLiveText("中", false)
        model.updateLiveText("", true)
        model.submitLiveText()
        assertTrue(model.keyboard.composing)
        assertEquals("中", model.keyboard.draft)
        assertFalse(model.keyboard.enterPending)
        model.updateLiveText("中文", false)
        assertFalse(model.keyboard.composing)
        assertEquals("中文", model.keyboard.draft)
    }

    @Test fun reopenedKeyboardStartsEmptyBecauseFirstEditReplacesTheTvField() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.keyboard.applyStatus(focus())
        model.updateLiveText("old search", false)
        model.closeLiveKeyboard()
        model.openTVKeyboard()
        assertEquals("The TV never reports its text, so the new draft overwrites the field instead of appending", "", model.keyboard.draft)
    }

    @Test fun foregroundAppChangesCloseTypingBeforeMoreEditsCanBeQueued() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.applyForegroundApp(JSONObject("""{"appId":"netflix"}"""))
        model.keyboard.applyStatus(focus())
        model.applyForegroundApp(JSONObject("""{"appId":"com.webos.app.hdmi1"}"""))
        assertNull(model.keyboard.session)
        model.updateLiveText("must not send", false)
        assertEquals("", model.keyboard.draft)
    }

    @Test fun submittingInTheDemoConfirmsAndCloses() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.keyboard.applyStatus(focus())
        model.updateLiveText("hello", false)
        model.submitLiveText()
        assertEquals("Demo: text confirmed", model.notice)
        assertNull(model.keyboard.session)
    }
}

class LiveKeyboardTvTest {
    private fun Rig.typingRequests() = transport.control.frames().filter { it.optString("id").startsWith("typing-") }

    private fun Rig.focusField() {
        transport.control.push("""{"id":"keyboard-focus","type":"response","payload":{"returnValue":true,"currentWidget":{"focus":true},"focusChanged":true}}""")
    }

    private fun JSONObject.uri() = getString("uri").removePrefix("ssap://com.webos.service.ime/")

    @Test fun theFirstEditOverwritesTheTvFieldAndLaterEditsOnlySendTheDifference() = runTest {
        val rig = connected()
        rig.focusField(); runCurrent()
        val keyboard = rig.model.keyboard
        assertNotNull(keyboard.session)

        keyboard.update("cat", false); runCurrent()
        var sent = rig.typingRequests()
        assertEquals(listOf("insertText"), sent.map { it.uri() })
        assertEquals(true, sent[0].getJSONObject("payload").getBoolean("replace"))
        assertEquals("cat", sent[0].getJSONObject("payload").getString("text"))
        rig.transport.control.reply(sent[0].getString("id")); runCurrent()

        keyboard.update("car", false); runCurrent()
        sent = rig.typingRequests()
        assertEquals(listOf("insertText", "deleteCharacters"), sent.map { it.uri() })
        assertEquals(1, sent[1].getJSONObject("payload").getInt("count"))
        rig.transport.control.reply(sent[1].getString("id")); runCurrent()
        sent = rig.typingRequests()
        assertEquals("r", sent[2].getJSONObject("payload").getString("text"))
        assertEquals(false, sent[2].getJSONObject("payload").getBoolean("replace"))
    }

    @Test fun editsGoOneAtATimeInOrderAndALaterDraftWaitsForTheReply() = runTest {
        val rig = connected()
        rig.focusField(); runCurrent()
        val keyboard = rig.model.keyboard
        keyboard.update("a", false); runCurrent()
        keyboard.update("ab", false); runCurrent()
        assertEquals("The second edit must wait: concurrent edits could land out of order", 1, rig.typingRequests().size)
        rig.transport.control.reply(rig.typingRequests()[0].getString("id")); runCurrent()
        val sent = rig.typingRequests()
        assertEquals(2, sent.size)
        assertEquals("b", sent[1].getJSONObject("payload").getString("text"))
    }

    @Test fun anEditTheTvNeverAcknowledgesStopsSyncAndIsNeverRetried() = runTest {
        val rig = connected()
        rig.focusField(); runCurrent()
        val keyboard = rig.model.keyboard
        keyboard.update("hi", false); runCurrent()
        advanceTimeBy(8_001); runCurrent()
        assertTrue(keyboard.error!!.contains("The TV did not acknowledge the edit. It will not be retried."))
        keyboard.update("hi there", false); runCurrent()
        assertEquals("Nothing more is sent after a lost reply: the lost edit may have landed", 1, rig.typingRequests().size)
        assertFalse(keyboard.enterPending)
    }

    @Test fun aRejectedEditStopsSyncWithTheTvsVerdict() = runTest {
        val rig = connected()
        rig.focusField(); runCurrent()
        val keyboard = rig.model.keyboard
        keyboard.update("hi", false); runCurrent()
        rig.transport.control.reply(rig.typingRequests()[0].getString("id"), """{"returnValue":false}""")
        runCurrent()
        assertTrue(keyboard.error!!.contains("The TV rejected text input. Check the TV field before typing again."))
    }

    @Test fun goSendsTheLastEditThenEnterAndClosesOnlyAfterTheTvAnswers() = runTest {
        val rig = connected()
        rig.focusField(); runCurrent()
        val keyboard = rig.model.keyboard
        keyboard.update("hello", false)
        keyboard.submit()
        assertTrue(keyboard.enterPending)
        runCurrent()
        rig.transport.control.reply(rig.typingRequests()[0].getString("id")); runCurrent()
        assertEquals(listOf("insertText", "sendEnterKey"), rig.typingRequests().map { it.uri() })
        assertNotNull("Typing stays open until the TV acknowledges Enter", keyboard.session)
        rig.transport.control.reply(rig.typingRequests()[1].getString("id")); runCurrent()
        assertNull(keyboard.session)
    }

    @Test fun anEmptyDraftSubmitsJustEnter() = runTest {
        val rig = connected()
        rig.focusField(); runCurrent()
        rig.model.keyboard.submit(); runCurrent()
        assertEquals(listOf("sendEnterKey"), rig.typingRequests().map { it.uri() })
    }

    @Test fun aPreEditBufferIsNeverSent() = runTest {
        val rig = connected()
        rig.focusField(); runCurrent()
        rig.model.keyboard.update("", true); runCurrent()
        assertTrue(rig.typingRequests().isEmpty())
    }

    @Test fun losingTheFieldFocusMidEditClosesTypingWithoutAnError() = runTest {
        val rig = connected()
        rig.focusField(); runCurrent()
        val keyboard = rig.model.keyboard
        keyboard.update("hi", false); runCurrent()
        rig.transport.control.push("""{"id":"keyboard-focus","type":"response","payload":{"currentWidget":{"focus":false}}}""")
        runCurrent()
        assertNull(keyboard.session)
        assertNull("Leaving the field is not a sync failure", keyboard.error)
        advanceTimeBy(9_000); runCurrent()
        assertNull(keyboard.error)
    }

    @Test fun aTvThatRefusesKeyboardDetectionExplainsHowToFixIt() = runTest {
        val rig = connected()
        rig.transport.control.push("""{"id":"keyboard-focus","type":"error","error":"denied"}""")
        runCurrent()
        assertEquals("The TV did not enable keyboard detection. Open Connection and choose Pair again for input access.", rig.model.keyboard.status)
    }

    @Test fun supplementaryCharactersDeleteByCodePointNotByUtf16Unit() = runTest {
        val rig = connected()
        rig.focusField(); runCurrent()
        val keyboard = rig.model.keyboard
        keyboard.update("中文𠮷", false); runCurrent()
        rig.transport.control.reply(rig.typingRequests()[0].getString("id")); runCurrent()
        keyboard.update("中", false); runCurrent()
        assertEquals(2, rig.typingRequests()[1].getJSONObject("payload").getInt("count"))
    }

    @Test fun okReopensTypingForAStillFocusedFieldWithoutSendingEnter() = runTest {
        val rig = connected()
        rig.focusField(); runCurrent()
        rig.model.closeLiveKeyboard()
        rig.model.press(RemoteButton.Ok); runCurrent()
        assertNotNull(rig.model.keyboard.session)
        assertTrue("OK must reopen the phone editor instead of submitting the page", rig.transport.pointer.sent.isEmpty())
    }
}
