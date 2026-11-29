package com.namsapp.lab.data

import com.namsapp.lab.domain.LyricLine
import com.namsapp.lab.domain.Song
import com.namsapp.lab.domain.parseId3Lyrics
import com.namsapp.lab.domain.parseLrc
import com.namsapp.lab.domain.parseMp4Lyrics
import com.namsapp.lab.domain.parseOggLyrics
import com.namsapp.lab.domain.parseVorbisCommentPayload
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.io.RandomAccessFile

class LyricsRepository {
    private val cache = object : LinkedHashMap<String, List<LyricLine>>(8, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, List<LyricLine>>?): Boolean =
            size > 5
    }

    suspend fun load(song: Song): List<LyricLine> {
        val key = "${song.path}:${song.fileModifiedMs}"
        synchronized(cache) {
            cache[key]?.let { return it }
        }
        val (loaded, shouldCache) = withContext(Dispatchers.IO) {
            loadFromDisk(song.path)
        }
        if (shouldCache) {
            synchronized(cache) {
                cache[key] = loaded
            }
        }
        return loaded
    }

    private fun loadFromDisk(path: String): Pair<List<LyricLine>, Boolean> {
        val dot = path.lastIndexOf('.')
        val sidecarPath = if (dot > 0) "${path.substring(0, dot)}.lrc" else "$path.lrc"
        val sidecar = File(sidecarPath)
        if (sidecar.isFile) {
            try {
                val parsed = parseLrc(sidecar.readText(Charsets.UTF_8))
                if (parsed.isNotEmpty()) return parsed to true
            } catch (_: Exception) {
            }
        }
        val audioFile = File(path)
        if (!audioFile.isFile) return emptyList<LyricLine>() to false
        return try {
            RandomAccessFile(audioFile, "r").use { raf ->
                val len = raf.length()
                if (len < 12L) return emptyList<LyricLine>() to true
                val magic = ByteArray(12)
                raf.readFully(magic)

                // 1. ID3v2 (MP3 / FLAC with ID3): read full ID3 tag size up to 16 MB (handles large cover art!)
                if (magic[0] == 0x49.toByte() && magic[1] == 0x44.toByte() && magic[2] == 0x33.toByte()) {
                    val synchSize = ((magic[6].toInt() and 0x7F) shl 21) or
                        ((magic[7].toInt() and 0x7F) shl 14) or
                        ((magic[8].toInt() and 0x7F) shl 7) or
                        (magic[9].toInt() and 0x7F)
                    val readLen = minOf(len, (10L + synchSize).coerceAtMost(16L * 1024L * 1024L)).toInt()
                    if (readLen >= 10) {
                        val buf = ByteArray(readLen)
                        raf.seek(0L)
                        raf.readFully(buf)
                        val id3 = parseId3Lyrics(buf)
                        if (id3.isNotEmpty()) return id3 to true
                    }
                }

                // 2. FLAC: seek past PICTURE blocks so >1MB cover art never hides VORBIS_COMMENT!
                if (magic[0] == 'f'.code.toByte() && magic[1] == 'L'.code.toByte() &&
                    magic[2] == 'a'.code.toByte() && magic[3] == 'C'.code.toByte()
                ) {
                    val flac = readFlacVorbisLyrics(raf, len)
                    if (flac.isNotEmpty()) return flac to true
                }

                // 3. MP4 / M4A: walk top-level boxes so tail `moov` at EOF (>100MB files) is ALWAYS reached!
                if (magic[4] == 'f'.code.toByte() && magic[5] == 't'.code.toByte() &&
                    magic[6] == 'y'.code.toByte() && magic[7] == 'p'.code.toByte()
                ) {
                    val mp4 = readMp4MoovLyrics(raf, len)
                    if (mp4.isNotEmpty()) return mp4 to true
                }

                // 4. OGG / OPUS Vorbis comment headers
                if (magic[0] == 'O'.code.toByte() && magic[1] == 'g'.code.toByte() &&
                    magic[2] == 'g'.code.toByte() && magic[3] == 'S'.code.toByte()
                ) {
                    val readLen = minOf(len, 256L * 1024L).toInt()
                    val buf = ByteArray(readLen)
                    raf.seek(0L)
                    raf.readFully(buf)
                    val ogg = parseOggLyrics(buf)
                    if (ogg.isNotEmpty()) return ogg to true
                }

                emptyList<LyricLine>() to true
            }
        } catch (_: Exception) {
            emptyList<LyricLine>() to false
        }
    }

    private fun readFlacVorbisLyrics(raf: RandomAccessFile, fileLen: Long): List<LyricLine> {
        var pos = 4L
        val hdr = ByteArray(4)
        while (pos + 4L <= fileLen) {
            raf.seek(pos)
            raf.readFully(hdr)
            val b0 = hdr[0].toInt() and 0xFF
            val isLast = (b0 and 0x80) != 0
            val blockType = b0 and 0x7F
            val blockLen = ((hdr[1].toInt() and 0xFF) shl 16) or
                ((hdr[2].toInt() and 0xFF) shl 8) or
                (hdr[3].toInt() and 0xFF)
            pos += 4L
            if (blockLen < 0 || pos + blockLen > fileLen) break
            if (blockType == 4 && blockLen in 8..(4 * 1024 * 1024)) {
                val payload = ByteArray(blockLen)
                raf.readFully(payload)
                val parsed = parseVorbisCommentPayload(payload, 0, blockLen)
                if (parsed.isNotEmpty()) return parsed
            }
            pos += blockLen.toLong()
            if (isLast) break
        }
        return emptyList()
    }

    private fun readMp4MoovLyrics(raf: RandomAccessFile, fileLen: Long): List<LyricLine> {
        var pos = 0L
        val hdr = ByteArray(8)
        while (pos + 8L <= fileLen) {
            raf.seek(pos)
            raf.readFully(hdr)
            val size32 = ((hdr[0].toInt() and 0xFF).toLong() shl 24) or
                ((hdr[1].toInt() and 0xFF).toLong() shl 16) or
                ((hdr[2].toInt() and 0xFF).toLong() shl 8) or
                (hdr[3].toInt() and 0xFF).toLong()
            val isMoov = hdr[4] == 'm'.code.toByte() && hdr[5] == 'o'.code.toByte() &&
                hdr[6] == 'o'.code.toByte() && hdr[7] == 'v'.code.toByte()
            var boxSize = size32
            if (boxSize == 1L && pos + 16L <= fileLen) {
                boxSize = raf.readLong()
            } else if (boxSize == 0L) {
                boxSize = fileLen - pos
            }
            if (boxSize < 8L || pos + boxSize > fileLen) break
            if (isMoov && boxSize <= 8L * 1024L * 1024L) {
                val buf = ByteArray(boxSize.toInt())
                raf.seek(pos)
                raf.readFully(buf)
                return parseMp4Lyrics(buf)
            }
            pos += boxSize
        }
        return emptyList()
    }
}
