package com.giandomenicodonofrio.aac_adaptive_poc

import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.sqrt

internal class SensoryEngine(
    val noiseThreshold: Double, val motionThreshold: Double,
    val activationMs: Long, val recoveryMs: Long
) {
    var state = "calm"
        private set
    var noise: Double? = null
        private set
    var motion: Double? = null
        private set
    private var noiseAt: Long? = null
    private var motionAt: Long? = null
    private var noiseHigh: Long? = null
    private var motionHigh: Long? = null
    private var quiet: Long? = null

    fun updateNoise(value: Double, now: Long) {
        if (!value.isFinite()) { clearNoise(); return }
        if (noiseAt == null || now - noiseAt!! > 1000) noiseHigh = null
        noise = value
        noiseAt = now
        noiseHigh = if (value >= noiseThreshold) noiseHigh ?: now else null
    }

    fun updateMotion(value: Double, now: Long) {
        if (!value.isFinite()) { clearMotion(); return }
        if (motionAt == null || now - motionAt!! > 1000) motionHigh = null
        motion = value
        motionAt = now
        motionHigh = if (value >= motionThreshold) motionHigh ?: now else null
    }

    fun clearNoise() { noise = null; noiseAt = null; noiseHigh = null }
    fun clearMotion() { motion = null; motionAt = null; motionHigh = null }

    fun tick(now: Long) {
        if (noiseAt?.let { now - it > 1000 } == true) clearNoise()
        if (motionAt?.let { now - it > 1000 } == true) clearMotion()
        if (noiseHigh != null || motionHigh != null) {
            quiet = null
            if (noiseHigh?.let { now - it >= activationMs } == true ||
                motionHigh?.let { now - it >= activationMs } == true) state = "alert"
        } else {
            // Missing data is not evidence of quiet. Clear the technical alert,
            // but never infer comfort from missing channels.
            if (quiet == null) quiet = now
            if (now - quiet!! >= recoveryMs) state = "calm"
        }
    }

    fun reset() { state = "calm"; clearNoise(); clearMotion(); quiet = null }
}

// Uncalibrated relative PCM amplitude. No waveform leaves the capture thread.
internal fun pcmLevel(buffer: ShortArray, count: Int): Double? {
    if (count <= 0 || count > buffer.size) return null
    var sum = 0.0
    for (i in 0 until count) sum += abs(buffer[i].toInt()).toDouble()
    if (sum == 0.0) return null // digital silence can mean microphone privacy/silencing
    return 20.0 * log10(sum / count)
}

internal fun motionMagnitude(x: Float, y: Float, z: Float): Double =
    sqrt(x.toDouble() * x + y.toDouble() * y + z.toDouble() * z)
