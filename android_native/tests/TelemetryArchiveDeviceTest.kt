package com.giandomenicodonofrio.aac_adaptive_poc

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.UUID

@RunWith(AndroidJUnit4::class)
class TelemetryArchiveDeviceTest {
    private val id = "0123456789abcdef"
    private val second = "1123456789abcdef"
    private fun fixture(id: String, end: Int = 1000, reason: String = "user_stop"): JSONObject {
        val rows = JSONArray()
        for (t in 0 until end step 1000) {
            rows.put(JSONObject().put("ms", t).put("kind", "sample")
                .put("state", "calm").put("code", "").put("tts", false)
                .put("noise", 40).put("motion", 1).put("alert_id", JSONObject.NULL))
        }
        rows.put(JSONObject().put("ms", end).put("kind", "end")
            .put("state", "").put("code", reason).put("tts", false)
            .put("noise", JSONObject.NULL).put("motion", JSONObject.NULL)
            .put("alert_id", JSONObject.NULL))
        return JSONObject().put("schema", 1).put("id", id).put("mode", "observation")
            .put("noise_threshold", 72).put("motion_threshold", 6.5)
            .put("activation_s", 2).put("recovery_s", 8).put("rows", rows)
            .put("wearable_start_ms", JSONObject.NULL).put("wearable_points", JSONArray())
    }

    private fun <T> withDirectory(test: (File, File) -> T): T {
        val root = File(InstrumentationRegistry.getInstrumentation().targetContext.cacheDir,
            "archive-test-" + UUID.randomUUID())
        check(root.mkdirs())
        val legacy = File(root, "legacy")
        check(legacy.mkdir())
        try { return test(File(root, "test.db"), legacy) }
        finally { root.deleteRecursively() }
    }

    @Test fun migrationCheckpointParticipantsAndDelete() = withDirectory { database, legacy ->
        val old = fixture(id)
        old.put("wearable_start_ms", 123456789L)
        old.put("wearable_points", JSONArray().put(JSONObject().put("ms", 500)
            .put("metric", "heart_rate_bpm").put("value", 75)
            .put("source", "test.watch").put("age_at_read_ms", 1000)))
        val file = File(legacy, "$id.json")
        file.writeText(old.toString())
        val archive = TelemetryArchive(database, legacy)
        try {
            assertEquals(1, archive.count())
            assertFalse(file.exists())
            assertEquals(500, archive.read(id).getJSONArray("wearable_points").getJSONObject(0).getInt("ms"))
            archive.checkpoint(fixture(second, 1000, "interrupted_checkpoint"))
            archive.checkpoint(fixture(second, 3000, "user_stop"))
            assertEquals(4, archive.read(second).getJSONArray("rows").length())
            val code = archive.assign(id, "new")!!
            archive.assign(second, code)
            assertEquals(code, archive.read(second).getString("participant_id"))
            val cleared = archive.read(id).put("wearable_points", JSONArray())
                .put("wearable_start_ms", JSONObject.NULL)
            archive.updateWearable(cleared)
            assertEquals(0, archive.read(id).getJSONArray("wearable_points").length())
            assertEquals(code, archive.read(id).getString("participant_id"))
            archive.delete(id)
            assertEquals(1, archive.count())
        } finally { archive.close() }
        val reopened = TelemetryArchive(database, legacy)
        try {
            assertEquals(listOf(second), reopened.ids())
            reopened.deleteAll()
            assertEquals(0, reopened.count())
        } finally { reopened.close() }
        val finalArchive = TelemetryArchive(database, legacy)
        try { assertEquals(0, finalArchive.count()) } finally { finalArchive.close() }
    }

    @Test fun shadowModelAndReplayPersistAfterBaselineDeletion() = withDirectory { database, legacy ->
        val archive = TelemetryArchive(database, legacy)
        try {
            val baseline = fixture(id, 70000).put("mode", "baseline")
                .put("signal_version", "native-pcm-v1")
            archive.checkpoint(baseline)
            val participant = archive.assign(id, "new")!!
            val model = archive.fitModel(id, participant, "environment")
            val observation = fixture(second, 12000)
                .put("signal_version", "native-pcm-v1").put("shadow_model", model.json())
            val rows = observation.getJSONArray("rows")
            val point = estimateShadow(model, 10000, readEnv(rows, 11), emptyList(), 11, 0)
            assertEquals("reference", point.status)
            observation.put("shadow_points", JSONArray().put(point.json()))
            archive.checkpoint(observation)
            archive.checkpoint(observation)
            assertEquals(participant, archive.read(second).getString("participant_id"))
            assertEquals(1, archive.read(second).getJSONArray("shadow_points").length())
            assertEquals(0, archive.replay(second)["mismatches"])
            archive.delete(id)
            assertEquals(0, archive.replay(second)["mismatches"])
            try {
                archive.assign(second, null)
                fail("Frozen participant assignment should be rejected")
            } catch (_: IllegalStateException) {}
        } finally { archive.close() }
        val reopened = TelemetryArchive(database, legacy)
        try {
            assertEquals(1, reopened.count())
            assertEquals(0, reopened.replay(second)["mismatches"])
        } finally { reopened.close() }
    }

    @Test fun invalidLegacyFileRollsBackAndKeepsOriginals() = withDirectory { database, legacy ->
        val valid = File(legacy, "$id.json")
        valid.writeText(fixture(id).toString())
        val corrupt = File(legacy, "$second.json")
        corrupt.writeText("{invalid")
        try {
            TelemetryArchive(database, legacy).close()
            fail("Migration should fail")
        } catch (_: Exception) {
            assertTrue(valid.exists())
            assertTrue(corrupt.exists())
        }
        corrupt.writeText(fixture(second).toString())
        val archive = TelemetryArchive(database, legacy)
        try {
            assertEquals(2, archive.count())
            assertFalse(valid.exists())
            assertFalse(corrupt.exists())
        } finally { archive.close() }
    }
}
