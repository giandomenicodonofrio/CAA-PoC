package com.giandomenicodonofrio.aac_adaptive_poc

import kotlin.math.abs
import kotlin.math.sqrt

internal val shadowChannels = listOf("noise", "motion", "hr", "rmssd")
internal const val SHADOW_VERSION = "robust-window-v1"
internal const val SHADOW_THRESHOLD = 3.0
internal data class EnvSample(val ms: Long, val noise: Double?, val motion: Double?, val tts: Boolean)
internal data class CardiacSample(val ms: Long, val segment: Int, val bpm: Int,
    val contact: String, val rmssd: Double?, val rrCount: Int?, val span: Long?)
internal data class ShadowChannel(val center: Double, val scale: Double, val count: Int)
internal data class ShadowModel(val baseline: String, val participant: String, val mode: String,
    val channels: Map<String, ShadowChannel>)
internal data class ShadowEstimate(val ms: Long, val features: Map<String, Double>,
    val deviations: Map<String, Double>, val score: Double?, val status: String,
    val reason: String, val rowCount: Int, val packetCount: Int)

internal fun requiredChannels(mode: String): List<String> = when (mode) {
    "environment" -> shadowChannels.take(2)
    "environment_hr" -> shadowChannels.take(3)
    "environment_hr_rmssd" -> shadowChannels
    else -> error("Unknown shadow mode")
}

internal fun shadowMedian(input: List<Double>): Double {
    require(input.isNotEmpty())
    val v = input.sorted()
    return if (v.size % 2 == 1) v[v.size / 2] else (v[v.size / 2 - 1] + v[v.size / 2]) / 2
}

// One valid value per elapsed-second bin, preserving the last sample in
// each bin. Never impute or carry a measurement across a missing window.
internal fun shadowFeatures(t: Long, environment: List<EnvSample>,
                            cardiac: List<CardiacSample>, mode: String): Map<String, Double> {
    val result = linkedMapOf<String, Double>()
    if (t < 10000) return result
    val recent = environment.filter { it.ms > t - 10000 && it.ms <= t }
    fun channel(get: (EnvSample) -> Double?): Double? {
        val valid = recent.mapNotNull { r -> get(r)?.takeIf { it.isFinite() }?.let { r.ms to it } }
        val bins = valid.groupBy { it.first / 1000 }.values.map { it.last() }
        if (bins.size < 7 || t - bins.last().first > 1500) return null
        return shadowMedian(bins.map { it.second })
    }
    channel { if (it.tts) null else it.noise }?.let { result["noise"] = it }
    channel { it.motion }?.let { result["motion"] = it }
    if (mode == "environment") return result
    val heart = cardiac.filter { it.ms > t - 10000 && it.ms <= t }
    if (heart.isEmpty() || t - heart.last().ms > 5000 ||
        heart.map { it.segment }.distinct().size != 1 ||
        heart.any { it.contact !in listOf("unknown", "detected") || it.bpm !in 1..300 }) return result
    val hr = heart.groupBy { it.ms }.values.map { shadowMedian(it.map { p -> p.bpm.toDouble() }) }
    if (hr.size >= 2 && heart.zipWithNext().all { (a, b) -> b.ms - a.ms <= 5000 }) {
        result["hr"] = shadowMedian(hr)
    }
    if (mode != "environment_hr_rmssd" || t < 60000) return result
    val last = heart.last()
    val span = last.span ?: return result
    val rmssd = last.rmssd ?: return result
    val count = last.rrCount ?: return result
    if (!rmssd.isFinite() || rmssd !in 0.0..2250.0 || count !in 30..19200 ||
        span !in 45000L..60000L || last.ms - span < t - 60000) return result
    val support = cardiac.filter { it.ms >= last.ms - span && it.ms <= last.ms }
    if (support.isNotEmpty() && support.first().ms <= last.ms - span + 1000 &&
        support.all { it.segment == last.segment && it.contact in listOf("unknown", "detected") &&
            it.bpm in 1..300 } &&
        support.zipWithNext().all { (a, b) -> b.ms - a.ms <= 5000 }) {
        result["rmssd"] = rmssd
    }
    return result
}

internal fun fitShadow(baseline: String, participant: String, mode: String, duration: Long,
                       env: List<EnvSample>, cardiac: List<CardiacSample>): ShadowModel {
    val required = requiredChannels(mode)
    // Fit on disjoint complete windows, not the current observation.
    val width = if (mode == "environment_hr_rmssd") 60000L else 10000L
    val minimum = if (width == 60000L) 3 else 6
    val windows = (width..duration step width).map { shadowFeatures(it, env, cardiac, mode) }
        .filter { it.keys.containsAll(required) }
    require(windows.size >= minimum) { "Insufficient complete calibration windows" }
    val floors = mapOf("noise" to 2.0, "motion" to .2, "hr" to 5.0, "rmssd" to 5.0)
    val channels = required.associateWith { key ->
        val v = windows.map { it.getValue(key) }
        val center = shadowMedian(v)
        val scale = maxOf(floors.getValue(key), 1.4826 * shadowMedian(v.map { abs(it - center) }))
        ShadowChannel(center, scale, v.size)
    }
    return ShadowModel(baseline, participant, mode, channels)
}

internal fun estimateShadow(model: ShadowModel, t: Long, env: List<EnvSample>,
                            cardiac: List<CardiacSample>, rows: Int, packets: Int): ShadowEstimate {
    val features = shadowFeatures(t, env, cardiac, model.mode)
    val required = requiredChannels(model.mode)
    val deviations = required.mapNotNull { k -> features[k]?.let {
        k to abs(it - model.channels.getValue(k).center) / model.channels.getValue(k).scale
    } }.toMap()
    val missing = required.filter { it !in deviations }
    val score = if (missing.isEmpty()) sqrt(deviations.values.map { it * it }.average()) else null
    return ShadowEstimate(t, features, deviations, score,
        if (score == null) "abstain" else if (score >= SHADOW_THRESHOLD) "deviation" else "reference",
        if (missing.isEmpty()) "" else "missing_" + missing.joinToString("_"), rows, packets)
}
