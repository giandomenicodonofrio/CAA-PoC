package com.giandomenicodonofrio.aac_adaptive_poc

import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import kotlin.math.abs

internal class SensorySession(
    val mode: String, val engine: SensoryEngine,
    val started: Long, private var anchor: Long?, private val archive: TelemetryArchive,
    val captureBle: Boolean = false,
    val shadowModel: ShadowModel? = null
) {
    val id = UUID.randomUUID().toString().replace("-", "").take(16)
    private val rows = JSONArray()
    private val blePackets = JSONArray()
    private val shadowPoints = JSONArray()
    private val envSamples = mutableListOf<EnvSample>()
    private val cardiacSamples = mutableListOf<CardiacSample>()
    private var lastShadowMs = 5000L
    var latestShadow: ShadowEstimate? = null
        private set
    private var lastBleMs = -1L

    fun cardiac(at: Long, segment: Int, packet: HeartPacket, rmssd: Rmssd?) {
        if (!captureBle || full || at < started) return
        val ms = elapsed(at)
        if (ms < lastBleMs) return
        lastBleMs = ms
        blePackets.put(JSONObject().put("ms", ms).put("segment", segment)
            .put("bpm", packet.bpm).put("contact", packet.contact)
            .put("rr_ticks", JSONArray(packet.rrTicks))
            .put("rmssd_ms", rmssd?.value ?: JSONObject.NULL)
            .put("rmssd_count", rmssd?.count ?: JSONObject.NULL)
            .put("rmssd_span_ms", rmssd?.spanMs ?: JSONObject.NULL))
        if (shadowModel != null) cardiacSamples.add(CardiacSample(ms, segment, packet.bpm,
            packet.contact, rmssd?.value, rmssd?.count, rmssd?.spanMs))
    }
    private var lastSample = -1000L
    private var lastMs = 0L
    private var alertId = 0
    private var reviewed = true
    val canReview get() = alertId > 0 && !reviewed
    val full get() = rows.length() >= 2999 || blePackets.length() >= 3000

    fun elapsed(now: Long) = (now - started).coerceIn(0L, 900000L)
    private fun row(ms: Long, kind: String, state: String = "", code: String = "",
                    noise: Double? = null, motion: Double? = null, tts: Boolean = false): JSONObject =
        JSONObject().put("ms", ms).put("kind", kind).put("state", state).put("code", code)
            .put("noise", noise ?: JSONObject.NULL).put("motion", motion ?: JSONObject.NULL)
            .put("alert_id", if (alertId > 0 && kind != "annotation" && kind != "end") alertId else JSONObject.NULL)
            .put("tts", tts)
    private fun add(ms: Long, value: JSONObject) {
        if (!full && ms >= lastMs) { rows.put(value); lastMs = ms }
    }

    fun sample(now: Long, tts: Boolean) {
        val ms = elapsed(now)
        if (ms - lastSample < 1000 || full) return
        add(ms, row(ms, "sample", engine.state, noise = if (tts) null else engine.noise,
            motion = engine.motion, tts = tts))
        lastSample = ms
        val model = shadowModel ?: return
        envSamples.add(EnvSample(ms, if (tts) null else engine.noise, engine.motion, tts))
        if (ms - lastShadowMs >= 5000) {
            lastShadowMs = ms
            val point = estimateShadow(model, ms, envSamples, cardiacSamples, rows.length(), blePackets.length())
            latestShadow = point
            shadowPoints.put(point.json())
        }
    }

    fun transition(now: Long) {
        if (full) return
        if (engine.state == "alert") { alertId++; reviewed = false }
        val ms = elapsed(now)
        add(ms, row(ms, "transition", engine.state, engine.state))
    }

    fun annotate(now: Long, code: String) {
        if (full) return
        val ms = elapsed(now)
        when (code) {
            "observed_discomfort", "observed_no_discomfort", "uncertain" ->
                add(ms, row(ms, "annotation", code = code))
            "confirmed_by_observer", "not_confirmed_by_observer", "review_uncertain" -> {
                if (canReview) {
                    add(ms, row(ms, "review", code = if (code == "review_uncertain") "uncertain" else code))
                    reviewed = true
                }
            }
        }
    }

    // Every checkpoint is a complete legacy-compatible session. A process kill
    // leaves a readable partial session with an explicit interruption marker.
    fun save(now: Long, wall: Long, reason: String) {
        val ms = elapsed(now).coerceAtLeast(maxOf(lastMs, lastBleMs))
        if (anchor?.let { abs(wall - it - (now - started)) > 2000 } == true) anchor = null
        val copy = JSONArray(rows.toString()).put(row(ms, "end", code = reason))
        val data = JSONObject().put("schema", 1).put("id", id).put("mode", mode)
            .put("signal_version", "native-pcm-v1")
            .put("noise_threshold", engine.noiseThreshold).put("motion_threshold", engine.motionThreshold)
            .put("activation_s", engine.activationMs / 1000).put("recovery_s", engine.recoveryMs / 1000)
            .put("wearable_start_ms", anchor ?: JSONObject.NULL).put("wearable_points", JSONArray())
            .put("rows", copy).put("ble_enabled", captureBle).put("ble_packets", blePackets)
        if (shadowModel != null) {
            data.put("shadow_model", shadowModel.json()).put("shadow_points", shadowPoints)
        }
        archive.checkpoint(data)
    }
}
