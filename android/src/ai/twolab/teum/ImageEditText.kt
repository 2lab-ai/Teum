package ai.twolab.teum

import android.content.ClipData
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.view.inputmethod.InputConnectionWrapper
import android.view.inputmethod.InputContentInfo
import android.widget.EditText

/** Both note composers accept rich keyboard content and Android's own Paste command. */
internal class ImageEditText(private val host: MainActivity,
    private val attach: (List<Attachment>) -> Unit) : EditText(host) {

    init {
        if (Build.VERSION.SDK_INT >= 31) {
            setOnReceiveContentListener(arrayOf("image/*")) { _, payload ->
                // Keep the platform's temporary URI permission alive through the background copy.
                val handled = host.media.receive(payload.clip, attach) {
                    java.lang.ref.Reference.reachabilityFence(payload)
                }
                if (handled) null else payload
            }
        }
    }

    override fun onTextContextMenuItem(id: Int): Boolean {
        if (id == android.R.id.paste && host.media.paste(attach, silent = true)) return true
        return super.onTextContextMenuItem(id)
    }

    override fun onKeyShortcut(keyCode: Int, event: KeyEvent): Boolean {
        if (keyCode == KeyEvent.KEYCODE_V && (event.hasModifiers(KeyEvent.META_CTRL_ON) ||
                event.hasModifiers(KeyEvent.META_META_ON)) && host.media.paste(attach, silent = true)) return true
        return super.onKeyShortcut(keyCode, event)
    }

    override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection? {
        val base = super.onCreateInputConnection(outAttrs) ?: return null
        outAttrs.contentMimeTypes = arrayOf("image/*")
        return object : InputConnectionWrapper(base, false) {
            override fun commitContent(inputContentInfo: InputContentInfo, flags: Int, opts: Bundle?): Boolean {
                val info = inputContentInfo
                if (info.contentUri.scheme != "content" || !info.description.hasMimeType("image/*"))
                    return super.commitContent(info, flags, opts)
                val grant = flags and InputConnection.INPUT_CONTENT_GRANT_READ_URI_PERMISSION != 0
                if (grant && runCatching { info.requestPermission() }.isFailure) {
                    host.toast(host.t("사진을 읽을 권한이 없어요.", "Unable to read this image."))
                    return false
                }
                val clip = ClipData(info.description, ClipData.Item(info.contentUri))
                return host.media.receive(clip, attach) {
                    if (grant) runCatching { info.releasePermission() }
                }
            }
        }
    }
}
