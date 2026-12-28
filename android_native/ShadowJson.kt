package com.giandomenicodonofrio.aac_adaptive_poc

import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.abs

internal fun JSONObject.optionalDouble(key: String): Double? =
    if (isNull(key)) null else getDouble(key)
internal fun JSONObject.optionalInt(key: String): Int? =
    if (isNull(key)) null else getInt(key)
internal fun JSONObject.optionalLong(key: String): Long? =
    if (isNull(key)) null else getLong(key)

internal fun readEnv(rows: JSONArray, count: Int = rows.length()): List<EnvSample> =
    (0 until count).mapNotNull { i ->
        val r = rows.getJSONObject(i)
        if (r.getString("kind") != "sample") null else EnvSample(r.getLong("ms"),
            r.optionalDouble("noise"), r.optionalDouble("motion"), r.getBoolean("tts"))
    }

internal fun readCardiac(packets: JSONArray, count: Int = packets.length()): List<CardiacSample> =
    (0 until count).map { i ->
        val p = packets.getJSONObject(i)
        CardiacSample(p.getLong("ms"), p.getInt("segment"), p.getInt("bpm"),
            p.getString("contact"), p.optionalDouble("rmssd_ms"), p.optionalInt("rmssd_count"),
            p.optionalLong("rmssd_span_ms"))
    }

internal fun ShadowModel.json(): JSONObject = JSONObject()
    .put("algorithm", SHADOW_VERSION).put("baseline_id", baseline)
    .put("participant_id", participant).put("mode", mode).put("threshold", SHADOW_THRESHOLD)
    .put("channels", JSONObject().apply {
        for ((key, c) in channels) put(key, JSONObject().put("center", c.center)
            .put("scale", c.scale).put("count", c.count))
    })

internal fun readShadowModel(j: JSONObject): ShadowModel {
    require(j.getString("algorithm") == SHADOW_VERSION && j.getDouble("threshold") == SHADOW_THRESHOLD)
    val mode = j.getString("mode")
    val keys = requiredChannels(mode)
    val c = j.getJSONObject("channels")
    require(c.length() == keys.size)
    val baseline = j.getString("baseline_id")
    val participant = j.getString("participant_id")
    require(Regex("^[0-9a-f]{16}$").matches(baseline) && Regex("^P-[0-9a-f]{12}$").matches(participant))
    val channels = keys.associateWith { key ->
        val v = c.getJSONObject(key)
        val channel = ShadowChannel(v.getDouble("center"), v.getDouble("scale"), v.getInt("count"))
        require(channel.center.isFinite() && channel.scale.isFinite() && channel.scale > 0 &&
            channel.count in (if (mode == "environment_hr_rmssd") 3 else 6)..90)
        channel
    }
    return ShadowModel(baseline, participant, mode, channels)
}

internal fun ShadowEstimate.json(): JSONObject = JSONObject().put("ms", ms)
    .put("features", JSONObject(features)).put("deviations", JSONObject(deviations))
    .put("score", score ?: JSONObject.NULL).put("status", status).put("reason", reason)
    .put("row_count", rowCount).put("packet_count", packetCount)

internal fun ShadowEstimate.bridge(): Map<String, Any?> = mapOf("ms" to ms,
    "features" to features, "deviations" to deviations, "score" to score,
    "status" to status, "reason" to reason, "row_count" to rowCount, "packet_count" to packetCount)

// Replay the exact available prefix, not later-arriving packets with an
// earlier receipt timestamp. A baseline snapshot survives deletion of source.
internal fun replayShadowSession(data: JSONObject): Map<String, Any> {
    val model = readShadowModel(data.getJSONObject("shadow_model"))
    val rows = data.getJSONArray("rows")
    val packets = data.optJSONArray("ble_packets") ?: JSONArray()
    val points = data.getJSONArray("shadow_points")
    fun equalMap(a: Map<String, Double>, b: JSONObject): Boolean =
        a.size == b.length() && a.all { (key, value) ->
            b.has(key) && abs(value - b.getDouble(key)) <= 1e-8
        }
    var mismatches = 0
    var evaluated = 0
    for (i in 0 until points.length()) {
        val p = points.getJSONObject(i)
        val rowCount = p.getInt("row_count")
        val packetCount = p.getInt("packet_count")
        require(rowCount in 0..rows.length() && packetCount in 0..packets.length())
        val expected = estimateShadow(model, p.getLong("ms"), readEnv(rows, rowCount),
            readCardiac(packets, packetCount), rowCount, packetCount)
        val stored = p.optionalDouble("score")
        if (expected.score != null) evaluated++
        val sameScore = if (stored == null) expected.score == null else
            expected.score != null && abs(stored - expected.score) <= 1e-8
        if (!sameScore || expected.status != p.getString("status") ||
            expected.reason != p.getString("reason") ||
            !equalMap(expected.features, p.getJSONObject("features")) ||
            !equalMap(expected.deviations, p.getJSONObject("deviations"))) mismatches++
    }
    return mapOf("points" to points.length(), "evaluated" to evaluated, "mismatches" to mismatches)
}
