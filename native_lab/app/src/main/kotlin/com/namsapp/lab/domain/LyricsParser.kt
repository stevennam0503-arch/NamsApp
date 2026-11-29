package com.namsapp.lab.domain

import java.nio.charset.Charset
import java.nio.charset.StandardCharsets

data class LyricLine(
    val atMs: Long,
    val text: String,
)

private val LRC_TAG_REGEX = Regex("\\[(\\d+):(\\d{2})(?:[.:](\\d{1,3}))?]")

fun activeLyricLineIndex(lines: List<LyricLine>, positionMs: Long): Int {
    if (lines.isEmpty()) return -1
    var low = 0
    var high = lines.size
    while (low < high) {
        val mid = low + (high - low) / 2
        if (lines[mid].atMs <= positionMs) {
            low = mid + 1
        } else {
            high = mid
        }
    }
    return if (low == 0) 0 else low - 1
}

fun parseLrc(content: String): List<LyricLine> {
    val lines = mutableListOf<LyricLine>()
    for (sourceLine in content.lineSequence()) {
        val matches = LRC_TAG_REGEX.findAll(sourceLine).toList()
        if (matches.isEmpty()) continue
        val text = sourceLine.substring(matches.last().range.last + 1).trim()
        for (m in matches) {
            val minutes = m.groupValues[1].toLongOrNull() ?: continue
            val seconds = m.groupValues[2].toLongOrNull() ?: continue
            if (seconds >= 60) continue
            val frac = m.groupValues[3].ifEmpty { "0" }.padEnd(3, '0').substring(0, 3)
            val ms = frac.toLongOrNull() ?: 0L
            lines.add(LyricLine((minutes * 60 + seconds) * 1000L + ms, text))
        }
    }
    lines.sortBy { it.atMs }
    return lines
}

fun parseId3Lyrics(bytes: ByteArray): List<LyricLine> {
    if (bytes.size < 10 || bytes[0] != 0x49.toByte() || bytes[1] != 0x44.toByte() || bytes[2] != 0x33.toByte()) {
        return emptyList()
    }
    val version = bytes[3].toInt() and 0xFF
    if (version !in 2..4) return emptyList()
    var offset = 10
    val tagEnd = (10 + synchsafe(bytes, 6)).coerceAtMost(bytes.size)
    val syncLines = mutableListOf<LyricLine>()
    var unsyncText: String? = null

    while (offset < tagEnd) {
        val headerLen = if (version == 2) 6 else 10
        if (offset + headerLen > tagEnd) break
        val idLen = if (version == 2) 3 else 4
        val frameId = String(bytes, offset, idLen, StandardCharsets.ISO_8859_1)
        if (frameId.isBlank() || frameId[0] == '\u0000') break
        val frameSize = when (version) {
            2 -> uint24(bytes, offset + 3)
            4 -> synchsafe(bytes, offset + 4)
            else -> uint32(bytes, offset + 4)
        }
        val payloadStart = offset + headerLen
        val payloadEnd = payloadStart + frameSize
        if (frameSize <= 0 || payloadEnd > tagEnd) break

        when (frameId) {
            "SYLT", "SLT" -> syncLines.addAll(parseSyltFrame(bytes, payloadStart, payloadEnd))
            "USLT", "ULT" -> if (unsyncText == null) {
                unsyncText = parseUsltFrame(bytes, payloadStart, payloadEnd)
            }
        }
        offset = payloadEnd
    }

    if (syncLines.isNotEmpty()) {
        syncLines.sortBy { it.atMs }
        return syncLines
    }
    val raw = unsyncText?.trim().orEmpty()
    if (raw.isEmpty()) return emptyList()
    val timed = parseLrc(raw)
    if (timed.isNotEmpty()) return timed
    return raw.lineSequence()
        .map { it.trim() }
        .filter { it.isNotEmpty() }
        .map { LyricLine(0L, it) }
        .toList()
}

private fun parseSyltFrame(bytes: ByteArray, start: Int, end: Int): List<LyricLine> {
    if (end - start < 6) return emptyList()
    val encoding = bytes[start].toInt() and 0xFF
    val timestampFormat = bytes[start + 4].toInt() and 0xFF
    // ID3v2 spec: 2 = milliseconds (standard), 1 = legacy MPEG frames (kept for compatibility).
    if (timestampFormat != 2 && timestampFormat != 1) return emptyList()
    val width = if (encoding == 1 || encoding == 2) 2 else 1
    val term = findTerminator(bytes, start + 6, end, width)
    if (term < 0) return emptyList()
    var cursor = term + width
    val result = mutableListOf<LyricLine>()
    while (cursor < end) {
        val textEnd = findTerminator(bytes, cursor, end, width)
        if (textEnd < 0 || textEnd + width + 4 > end) break
        val text = decodeId3String(bytes, cursor, textEnd - cursor, encoding).trim()
        cursor = textEnd + width
        val ms = uint32(bytes, cursor).toLong() and 0xFFFFFFFFL
        cursor += 4
        if (text.isNotEmpty()) result.add(LyricLine(ms, text))
    }
    return result
}

private fun parseUsltFrame(bytes: ByteArray, start: Int, end: Int): String? {
    if (end - start < 5) return null
    val encoding = bytes[start].toInt() and 0xFF
    val width = if (encoding == 1 || encoding == 2) 2 else 1
    val descEnd = findTerminator(bytes, start + 4, end, width)
    if (descEnd < 0 || descEnd + width >= end) return null
    val textStart = descEnd + width
    return decodeId3String(bytes, textStart, end - textStart, encoding)
}

private fun findTerminator(bytes: ByteArray, start: Int, end: Int, width: Int): Int {
    var i = start
    while (i + width <= end) {
        if (bytes[i] == 0.toByte() && (width == 1 || bytes[i + 1] == 0.toByte())) return i
        i += width
    }
    return -1
}

private fun decodeId3String(bytes: ByteArray, offset: Int, length: Int, encoding: Int): String {
    if (length <= 0) return ""
    return when (encoding) {
        0 -> String(bytes, offset, length, StandardCharsets.ISO_8859_1)
        1 -> String(bytes, offset, length, Charset.forName("UTF-16"))
        2 -> String(bytes, offset, length, StandardCharsets.UTF_16BE)
        3 -> String(bytes, offset, length, StandardCharsets.UTF_8)
        else -> ""
    }
}

private fun synchsafe(b: ByteArray, o: Int): Int =
    ((b[o].toInt() and 0x7F) shl 21) or
        ((b[o + 1].toInt() and 0x7F) shl 14) or
        ((b[o + 2].toInt() and 0x7F) shl 7) or
        (b[o + 3].toInt() and 0x7F)

private fun uint24(b: ByteArray, o: Int): Int =
    ((b[o].toInt() and 0xFF) shl 16) or
        ((b[o + 1].toInt() and 0xFF) shl 8) or
        (b[o + 2].toInt() and 0xFF)

private fun uint32(b: ByteArray, o: Int): Int =
    ((b[o].toInt() and 0xFF) shl 24) or
        ((b[o + 1].toInt() and 0xFF) shl 16) or
        ((b[o + 2].toInt() and 0xFF) shl 8) or
        (b[o + 3].toInt() and 0xFF)

private fun uint32Le(b: ByteArray, o: Int): Int =
    (b[o].toInt() and 0xFF) or
        ((b[o + 1].toInt() and 0xFF) shl 8) or
        ((b[o + 2].toInt() and 0xFF) shl 16) or
        ((b[o + 3].toInt() and 0xFF) shl 24)

private fun rawLyricsToLines(raw: String): List<LyricLine> {
    val clean = raw.trim()
    if (clean.isEmpty()) return emptyList()
    val timed = parseLrc(clean)
    if (timed.isNotEmpty()) return timed
    return clean.lineSequence()
        .map { it.trim() }
        .filter { it.isNotEmpty() }
        .map { LyricLine(0L, it) }
        .toList()
}

/**
 * Extracts embedded lyrics from FLAC Vorbis comment blocks (`LYRICS=` / `UNSYNCEDLYRICS=`).
 */
fun parseFlacLyrics(bytes: ByteArray): List<LyricLine> {
    if (bytes.size < 8 ||
        bytes[0] != 0x66.toByte() || bytes[1] != 0x4C.toByte() ||
        bytes[2] != 0x61.toByte() || bytes[3] != 0x43.toByte()
    ) return emptyList()
    var pos = 4
    while (pos + 4 <= bytes.size) {
        val header = bytes[pos].toInt() and 0xFF
        val isLast = (header and 0x80) != 0
        val blockType = header and 0x7F
        val blockLen = uint24(bytes, pos + 1)
        pos += 4
        if (blockLen < 0 || pos + blockLen > bytes.size) break
        if (blockType == 4 && blockLen >= 8) { // VORBIS_COMMENT
            val parsed = parseVorbisCommentPayload(bytes, pos, pos + blockLen)
            if (parsed.isNotEmpty()) return parsed
        }
        pos += blockLen
        if (isLast) break
    }
    return emptyList()
}

fun parseVorbisCommentPayload(bytes: ByteArray, start: Int, end: Int): List<LyricLine> {
    if (end - start < 8) return emptyList()
    var c = start
    val vendorLen = uint32Le(bytes, c)
    c += 4 + vendorLen
    if (vendorLen < 0 || c + 4 > end) return emptyList()
    val count = uint32Le(bytes, c).coerceIn(0, 4096)
    c += 4
    for (i in 0 until count) {
        if (c + 4 > end) break
        val len = uint32Le(bytes, c)
        c += 4
        if (len < 0 || c + len > end) break
        val entry = String(bytes, c, len, StandardCharsets.UTF_8)
        c += len
        val eq = entry.indexOf('=')
        if (eq > 0) {
            val key = entry.substring(0, eq).trim().uppercase()
            if (key == "LYRICS" || key == "UNSYNCEDLYRICS" || key == "UNSYNCED LYRICS") {
                val parsed = rawLyricsToLines(entry.substring(eq + 1))
                if (parsed.isNotEmpty()) return parsed
            }
        }
    }
    return emptyList()
}

/**
 * Extracts embedded lyrics from OGG Vorbis (`\x03vorbis`) or OGG Opus (`OpusTags`) comment headers.
 */
fun parseOggLyrics(bytes: ByteArray): List<LyricLine> {
    if (bytes.size < 32 ||
        bytes[0] != 'O'.code.toByte() || bytes[1] != 'g'.code.toByte() ||
        bytes[2] != 'g'.code.toByte() || bytes[3] != 'S'.code.toByte()
    ) return emptyList()
    val limit = bytes.size - 16
    for (i in 0..limit) {
        if (bytes[i] == 0x03.toByte() &&
            bytes[i + 1] == 'v'.code.toByte() && bytes[i + 2] == 'o'.code.toByte() &&
            bytes[i + 3] == 'r'.code.toByte() && bytes[i + 4] == 'b'.code.toByte() &&
            bytes[i + 5] == 'i'.code.toByte() && bytes[i + 6] == 's'.code.toByte()
        ) {
            val parsed = parseVorbisCommentPayload(bytes, i + 7, bytes.size)
            if (parsed.isNotEmpty()) return parsed
        } else if (bytes[i] == 'O'.code.toByte() &&
            bytes[i + 1] == 'p'.code.toByte() && bytes[i + 2] == 'u'.code.toByte() &&
            bytes[i + 3] == 's'.code.toByte() && bytes[i + 4] == 'T'.code.toByte() &&
            bytes[i + 5] == 'a'.code.toByte() && bytes[i + 6] == 'g'.code.toByte() &&
            bytes[i + 7] == 's'.code.toByte()
        ) {
            val parsed = parseVorbisCommentPayload(bytes, i + 8, bytes.size)
            if (parsed.isNotEmpty()) return parsed
        }
    }
    return emptyList()
}

/**
 * Extracts embedded lyrics from MP4/M4A `©lyr` atom (`0xA9 'l' 'y' 'r'`).
 */
fun parseMp4Lyrics(bytes: ByteArray): List<LyricLine> {
    if (bytes.size < 24) return emptyList()
    val maxIdx = bytes.size - 16
    for (i in 4..maxIdx) {
        if (bytes[i] == 0xA9.toByte() &&
            bytes[i + 1] == 0x6C.toByte() &&
            bytes[i + 2] == 0x79.toByte() &&
            bytes[i + 3] == 0x72.toByte()
        ) {
            val atomSize = uint32(bytes, i - 4)
            if (atomSize < 24 || i - 4 + atomSize > bytes.size) continue
            val atomEnd = i - 4 + atomSize
            var cursor = i + 4
            while (cursor + 16 <= atomEnd) {
                val subSize = uint32(bytes, cursor)
                if (subSize < 16 || cursor + subSize > atomEnd) break
                if (bytes[cursor + 4] == 'd'.code.toByte() &&
                    bytes[cursor + 5] == 'a'.code.toByte() &&
                    bytes[cursor + 6] == 't'.code.toByte() &&
                    bytes[cursor + 7] == 'a'.code.toByte()
                ) {
                    val payloadStart = cursor + 16
                    val payloadLen = subSize - 16
                    if (payloadLen > 0 && payloadStart + payloadLen <= bytes.size) {
                        val text = String(bytes, payloadStart, payloadLen, StandardCharsets.UTF_8)
                        val parsed = rawLyricsToLines(text)
                        if (parsed.isNotEmpty()) return parsed
                    }
                }
                cursor += subSize
            }
        }
    }
    return emptyList()
}
