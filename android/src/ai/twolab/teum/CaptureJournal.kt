package ai.twolab.teum

import android.content.Context
import android.media.*
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentHashMap

/** Self-framed AAC (ADTS). Cut off at any byte, everything before the last frame still plays. */
internal object Adts {
    private val rates = listOf(96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000)
    const val SAMPLES = 1024

    /** The seven bytes before one AAC-LC mono frame of [size] bytes. */
    fun header(size: Int, rate: Int): ByteArray {
        val index = rates.indexOf(rate)
        val length = size + 7
        require(index >= 0 && size > 0 && length < 1 shl 13)
        return byteArrayOf(0xff.toByte(), 0xf1.toByte(), (1 shl 6 or (index shl 2)).toByte(),
            (1 shl 6 or (length shr 11)).toByte(), (length shr 3).toByte(),
            (length and 7 shl 5 or 0x1f).toByte(), 0xfc.toByte())
    }

    /** AudioSpecificConfig of the same stream, as an MP4 track wants it. */
    fun config(rate: Int): ByteArray {
        val index = rates.indexOf(rate)
        return byteArrayOf((2 shl 3 or (index shr 1)).toByte(), (index and 1 shl 7 or (1 shl 3)).toByte())
    }

    /** Offset and size of every complete frame. Stops at the first byte that is not one of ours. */
    fun frames(data: ByteArray): List<IntRange> {
        val found = mutableListOf<IntRange>()
        var at = 0
        while (at + 7 < data.size && data[at] == 0xff.toByte() && data[at + 1] == 0xf1.toByte()) {
            fun byte(i: Int) = data[at + i].toInt() and 0xff
            val length = byte(3) and 3 shl 11 or (byte(4) shl 3) or (byte(5) shr 5)
            if (length <= 7 || at + length > data.size) break
            found.add(at + 7 until at + length)
            at += length
        }
        return found
    }
}

/**
 * An MP4 can be opened only after the muxer stopped. While a take runs, its AAC frames also go to a journal.
 * A saved take deletes it. When the app was killed or the battery died, the next start rebuilds the take from it.
 */
internal class CaptureJournal(file: File) : java.io.Closeable {
    // Every write goes straight to the system, so it survives the process.
    private var out: FileOutputStream? = runCatching { FileOutputStream(file) }.getOrNull()

    /** Never fails the take. Without a journal it just cannot be brought back. */
    fun write(frame: ByteBuffer, size: Int) {
        val target = out ?: return
        runCatching {
            val bytes = Adts.header(size, CAPTURE_RATE).copyOf(size + 7)
            frame.duplicate().get(bytes, 7, size)
            target.write(bytes)
        }.onFailure { close() }
    }

    override fun close() {
        runCatching { out?.close() }
        out = null
    }

    companion object {
        /** Not among the attachments: backup and playback only ever see finished files. */
        private fun folder(c: Context) = File(c.noBackupFilesDir, "capture").apply { mkdirs() }
        fun file(c: Context, id: String) = File(folder(c), "$id.aac")

        /** The takes this process is still recording or saving. */
        private val live = ConcurrentHashMap.newKeySet<String>()
        fun begin(id: String) { live.add(id) }

        /** The take ended without a note. The next start of the app finds its journal. */
        fun leave(id: String) { live.remove(id) }

        /** A note owns the sound now, or the user threw it away. */
        fun remove(c: Context, id: String) {
            live.remove(id)
            file(c, id).delete()
        }

        class Take(val audio: Attachment, val duration: Double)
        /** [take] is null when the sound could not be rebuilt now. Its journal stays for the next start. */
        class Rebuilt(val take: Take?)

        /** Journals of cut-off takes, oldest first. Ask before a new take starts writing its own. */
        fun pending(c: Context): List<File> = folder(c).listFiles().orEmpty()
            .filter { it.extension == "aac" && it.nameWithoutExtension !in live }.sortedBy { it.lastModified() }

        /**
         * Makes each take playable. Its journal stays until [remove], so a second crash loses nothing.
         */
        fun rebuild(c: Context, journals: List<File>): List<Rebuilt> = journals.mapNotNull { journal ->
                val id = journal.nameWithoutExtension
                val audio = Attachment(id, "audio", "recording_$id.m4a", mime = "audio/mp4", createdAt = journal.lastModified())
                val target = Media.file(c, audio)
                fun take(seconds: Double) =
                    Take(audio.copy(createdAt = audio.createdAt - (seconds * 1000).toLong()), seconds)
                // The app can also die between the last frame and the note. Then the MP4 is already complete.
                encodedDuration(target)?.takeIf { it > 0 }?.let { return@mapNotNull Rebuilt(take(it / 1000.0)) }
                // Cut off before the first sound.
                if (journal.length() == 0L) { target.delete(); journal.delete(); return@mapNotNull null }
                Rebuilt(runCatching {
                    val data = journal.readBytes()
                    val frames = Adts.frames(data)
                    check(frames.isNotEmpty())
                    mux(data, frames, target)
                    take(frames.size * Adts.SAMPLES / CAPTURE_RATE.toDouble())
                }.getOrNull())
            }

        private fun mux(data: ByteArray, frames: List<IntRange>, target: File) {
            val part = File(target.path + ".part")
            try {
                val muxer = MediaMuxer(part.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
                try {
                    val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, CAPTURE_RATE, 1)
                    format.setByteBuffer("csd-0", ByteBuffer.wrap(Adts.config(CAPTURE_RATE)))
                    val track = muxer.addTrack(format)
                    muxer.start()
                    val info = MediaCodec.BufferInfo()
                    // The muxer reads a heap buffer from the start of its array, whatever its offset says.
                    val sample = ByteBuffer.allocateDirect(1 shl 13)
                    frames.forEachIndexed { i, frame ->
                        val size = frame.last - frame.first + 1
                        info.set(0, size, i * Adts.SAMPLES * 1_000_000L / CAPTURE_RATE, MediaCodec.BUFFER_FLAG_KEY_FRAME)
                        sample.clear()
                        sample.put(data, frame.first, size).flip()
                        muxer.writeSampleData(track, sample, info)
                    }
                    muxer.stop()
                } finally { muxer.release() }
                check((encodedDuration(part) ?: 0L) > 0 && part.renameTo(target))
            } finally { part.delete() }
        }
    }
}
