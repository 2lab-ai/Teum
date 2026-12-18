package ai.twolab.teum

import android.os.Bundle
import android.util.AtomicFile
import org.json.JSONObject
import java.io.File
import java.util.UUID

// Keep normal drafts in saved instance state. Large entries would exceed Binder's
// transaction limit, so keep those in private cache and save only a random key.
internal fun MainActivity.persistDraft(state: Bundle, json: JSONObject) {
    val bytes = json.toString().toByteArray()
    if (bytes.size < 128 * 1024) {
        state.putByteArray("draftBytes", bytes)
        return
    }
    val key = uuid()
    val file = AtomicFile(File(cacheDir, "draft-$key"))
    runCatching {
        val stream = file.startWrite()
        try {
            stream.write(bytes)
            file.finishWrite(stream)
        } catch (error: Exception) {
            file.failWrite(stream)
            throw error
        }
        state.putString("draftKey", key)
    }.onFailure { toast(t("임시 저장 공간이 부족해요.", "Could not save this draft.")) }
}

internal fun MainActivity.restoreDraft(state: Bundle): JSONObject? = runCatching {
    val bytes = state.getByteArray("draftBytes") ?: state.getString("draftKey")?.let { key ->
        require(UUID.fromString(key).toString().equals(key, true))
        AtomicFile(File(cacheDir, "draft-$key")).let { file -> file.readFully().also { file.delete() } }
    } ?: return null
    JSONObject(String(bytes))
}.onFailure { toast(t("작성 중인 노트를 복구할 수 없어요.", "Could not restore your draft.")) }.getOrNull()
