package com.ihelio.soflick.core

// Change only the phone's contribution at the TV cursor; preserve text before it.
class LiveTextEdit private constructor(val deleteCount: Int, val insert: String) {
    val isEmpty: Boolean get() = deleteCount == 0 && insert.isEmpty()

    companion object {
        const val MAX_CODE_POINTS = 2000
        const val TOO_LONG = "Type up to 2,000 Unicode code points at a time."

        fun of(previous: String, next: String): LiveTextEdit {
            if (next.codePointCount(0, next.length) > MAX_CODE_POINTS) throw RemoteException(TOO_LONG)
            val old = previous.codePoints().toArray()
            val new = next.codePoints().toArray()
            var prefix = 0
            while (prefix < old.size && prefix < new.size && old[prefix] == new[prefix]) prefix++
            return LiveTextEdit(old.size - prefix, String(new, prefix, new.size - prefix))
        }
    }
}

// The TV reports focus but never the field's text, so a session's first edit
// overwrites the whole field; later edits change only the phone's own text.
sealed interface LiveFieldOperation {
    data class ReplaceAll(val text: String) : LiveFieldOperation
    data class Delete(val count: Int) : LiveFieldOperation
    data class Insert(val text: String) : LiveFieldOperation
}

class LiveFieldSync(val sent: String = "", val replacedField: Boolean = false) {
    fun operations(draft: String): List<LiveFieldOperation> {
        if (!replacedField) {
            if (draft.codePointCount(0, draft.length) > LiveTextEdit.MAX_CODE_POINTS) throw RemoteException(LiveTextEdit.TOO_LONG)
            return if (draft.isEmpty()) emptyList() else listOf(LiveFieldOperation.ReplaceAll(draft))
        }
        val edit = LiveTextEdit.of(sent, draft)
        return buildList {
            if (edit.deleteCount > 0) add(LiveFieldOperation.Delete(edit.deleteCount))
            if (edit.insert.isNotEmpty()) add(LiveFieldOperation.Insert(edit.insert))
        }
    }

    fun confirm(draft: String): LiveFieldSync = if (!replacedField && draft.isEmpty()) this else LiveFieldSync(draft, true)
}
