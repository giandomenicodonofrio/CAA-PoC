package com.giandomenicodonofrio.aac_adaptive_poc

import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID
import kotlin.math.abs

internal class SensorySession(
    val mode: String, val engine: SensoryEngine,
    val started: Long, private var anchor: Long?, private val dir: File
) {
    val id = UUID.randomUUID().toString().replace("-", "").take(16)
    private val rows = JSONArray()
    private var lastSample = -1000L
    private var lastMs = 0L
    private var alertId = 0
    private var reviewed = true
    val canReview get() = alertId > 0 && !reviewed
    val full get() = rows.length() >= 2999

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
        val ms = elapsed(now).coerceAtLeast(lastMs)
        if (anchor?.let { abs(wall - it - (now - started)) > 2000 } == true) anchor = null
        val copy = JSONArray(rows.toString()).put(row(ms, "end", code = reason))
        val data = JSONObject().put("schema", 1).put("id", id).put("mode", mode)
            .put("signal_version", "native-pcm-v1")
            .put("noise_threshold", engine.noiseThreshold).put("motion_threshold", engine.motionThreshold)
            .put("activation_s", engine.activationMs / 1000).put("recovery_s", engine.recoveryMs / 1000)
            .put("wearable_start_ms", anchor ?: JSONObject.NULL).put("wearable_points", JSONArray())
            .put("rows", copy)
        check(dir.exists() || dir.mkdirs()) { "Archive unavailable" }
        val atomic = AtomicFile(File(dir, "$id.json"))
        val stream = atomic.startWrite()
        try {
            stream.write(data.toString().toByteArray(Charsets.UTF_8))
            atomic.finishWrite(stream)
        } catch (e: Exception) {
            atomic.failWrite(stream)
            throw e
        }
    }
}
