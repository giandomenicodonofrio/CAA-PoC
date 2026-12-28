package com.giandomenicodonofrio.aac_adaptive_poc

import kotlin.math.sqrt

internal data class HeartPacket(val bpm: Int, val contact: String, val rrTicks: List<Int>) {
    val rrMs get() = rrTicks.map { it * 1000.0 / 1024 }
}

// Bluetooth SIG HRS 0x2A37. RR order is the order in the notification.
// No device measurement timestamps are supplied by this profile.
internal fun parseHeartRate(bytes: ByteArray): HeartPacket? {
    if (bytes.size < 2 || bytes.size > 133) return null
    fun u8(i: Int) = bytes[i].toInt() and 255
    fun u16(i: Int) = u8(i) or (u8(i + 1) shl 8)
    val flags = u8(0)
    if (flags and 0xe0 != 0) return null
    var i = 1
    val hr16 = flags and 1 != 0
    if (hr16 && bytes.size < 3) return null
    val bpm = if (hr16) u16(i) else u8(i)
    i += if (hr16) 2 else 1
    val contact = if (flags and 4 == 0) "unknown" else if (flags and 2 != 0) "detected" else "poor"
    if (flags and 8 != 0) {
        if (bytes.size < i + 2) return null
        i += 2
    }
    val rr = mutableListOf<Int>()
    if (flags and 16 != 0) {
        if (bytes.size - i < 2 || (bytes.size - i) % 2 != 0) return null
        while (i < bytes.size) {
            rr.add(u16(i))
            i += 2
        }
    }
    if (i != bytes.size || rr.size > 64) return null
    return HeartPacket(bpm, contact, rr.toList())
}

internal data class Rmssd(val value: Double, val count: Int, val spanMs: Long)

internal class RrWindow {
    private data class Batch(val at: Long, val values: List<Double>)
    private val batches = ArrayDeque<Batch>()
    private var last: Long? = null
    fun clear() { batches.clear(); last = null }

    fun add(at: Long, packet: HeartPacket): Rmssd? {
        val rr = packet.rrMs
        if (packet.contact == "poor" || packet.bpm !in 1..300 || rr.isEmpty() ||
            rr.any { it !in 250.0..2500.0 }) {
            clear()
            return null
        }
        if (last?.let { at < it || at - it > 5000 } == true) clear()
        last = at
        batches.addLast(Batch(at, rr))
        while (batches.isNotEmpty() && at - batches.first().at > 60000) batches.removeFirst()
        if (batches.size > 300) { clear(); return null }
        val span = at - batches.first().at
        val values = batches.flatMap { it.values }
        if (span < 45000 || values.size < 30 || values.sum() !in 40000.0..65000.0) return null
        val sum = values.zipWithNext { a, b -> (a - b) * (a - b) }.average()
        return Rmssd(sqrt(sum), values.size, span)
    }
}
