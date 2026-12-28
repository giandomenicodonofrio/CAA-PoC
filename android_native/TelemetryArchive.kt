package com.giandomenicodonofrio.aac_adaptive_poc

import android.content.ContentValues
import android.content.Context
import android.database.DatabaseUtils
import android.database.sqlite.SQLiteDatabase
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

/**
 * One authoritative SQLite archive shared by the activity and the service.
 * All production calls are serialized on the Android main thread. A checkpoint
 * appends only new stream rows and replaces its previous end marker atomically.
 * The JSON representation remains the stable bridge/migration format.
 */
class TelemetryArchive(database: File, private val legacy: File) {
    companion object {
        const val MAX_SESSIONS = 20
        private const val MAX_JSON_BYTES = 8 * 1024 * 1024
        private val idPattern = Regex("^[0-9a-f]{16}$")
        private val participantPattern = Regex("^P-[0-9a-f]{12}$")
        private val streams = listOf("rows", "ble_packets", "wearable_points", "shadow_points")
        private val limits = mapOf("rows" to 3000, "ble_packets" to 3000, "wearable_points" to 10000, "shadow_points" to 180)
        private var instance: TelemetryArchive? = null

        fun of(context: Context): TelemetryArchive {
            return instance ?: TelemetryArchive(
                File(context.noBackupFilesDir, "telemetry-v2.db"),
                File(context.filesDir, "telemetry-v1")
            ).also { instance = it }
        }
    }

    private val db = SQLiteDatabase.openOrCreateDatabase(database, null)

    init {
        try {
            db.setForeignKeyConstraintsEnabled(true)
            db.rawQuery("PRAGMA secure_delete=ON", null).use {
                check(it.moveToFirst() && it.getInt(0) == 1) { "Unable to enable secure_delete" }
            }
            check(db.version in 0..1) { "Unsupported archive version" }
            transaction {
                db.execSQL("""CREATE TABLE IF NOT EXISTS sessions (
                    id TEXT PRIMARY KEY, mode TEXT NOT NULL, signal_version TEXT NOT NULL,
                    duration_ms INTEGER NOT NULL, participant_id TEXT, updated_ms INTEGER NOT NULL,
                    metadata TEXT NOT NULL)""")
                db.execSQL("""CREATE TABLE IF NOT EXISTS streams (
                    session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
                    stream TEXT NOT NULL, ordinal INTEGER NOT NULL, elapsed_ms INTEGER NOT NULL,
                    kind TEXT NOT NULL, payload TEXT NOT NULL,
                    PRIMARY KEY(session_id, stream, ordinal))""")
                db.execSQL("CREATE INDEX IF NOT EXISTS streams_time ON streams(session_id, stream, elapsed_ms)")
                db.execSQL("CREATE INDEX IF NOT EXISTS sessions_participant ON sessions(participant_id)")
                db.execSQL("CREATE TABLE IF NOT EXISTS archive_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)")
                db.version = 1
            }
            migrate()
        } catch (e: Exception) {
            db.close()
            throw e
        }
    }

    private fun <T> transaction(action: () -> T): T {
        db.beginTransaction()
        try {
            val result = action()
            db.setTransactionSuccessful()
            return result
        } finally { db.endTransaction() }
    }

    private fun migrated(): Boolean = db.rawQuery(
        "SELECT value FROM archive_meta WHERE key='legacy_migrated'", null
    ).use { it.moveToFirst() && it.getString(0) == "1" }

    private fun legacyFiles(): Map<String, List<File>> {
        if (!legacy.exists()) return emptyMap()
        check(legacy.isDirectory) { "Legacy archive unavailable" }
        val files = legacy.listFiles() ?: error("Legacy archive unavailable")
        return files.filter { it.isFile && Regex("^[0-9a-f]{16}\\.json(?:\\.(?:bak|new|tmp))?$").matches(it.name) }
            .groupBy { it.name.substringBefore(".json") }
    }

    private fun migrate() {
        val files = legacyFiles()
        if (!migrated()) {
            check(files.size <= MAX_SESSIONS) { "Legacy archive exceeds capacity" }
            transaction {
                for ((id, paths) in files) {
                    val base = File(legacy, "$id.json")
                    // Recover the old AtomicFile backup without altering source files
                    // before the entire migration transaction commits.
                    val backup = paths.firstOrNull { it.name.endsWith(".bak") }
                    val source = backup ?: base
                    check(source.isFile && source.length() in 1L..MAX_JSON_BYTES.toLong()) {
                        "Incomplete legacy session; original files retained"
                    }
                    val data = JSONObject(source.readText(Charsets.UTF_8))
                    check(data.getString("id") == id) { "Legacy session ID mismatch" }
                    write(data, checkpoint = false, updated = source.lastModified())
                }
                db.execSQL("INSERT INTO archive_meta(key,value) VALUES('legacy_migrated','1')")
            }
        }
        // A crash between SQL commit and cleanup cannot re-import stale files.
        // Do not open the archive for mutation until old copies are removed.
        for ((id, paths) in files) {
            check(exists(id)) { "Unmigrated legacy session; original files retained" }
            for (file in paths) check(!file.exists() || file.delete()) { "Legacy cleanup failed" }
        }
    }

    fun count(): Int = DatabaseUtils.longForQuery(db, "SELECT COUNT(*) FROM sessions", null).toInt()

    private fun exists(id: String): Boolean = db.rawQuery(
        "SELECT 1 FROM sessions WHERE id=?", arrayOf(id)).use { it.moveToFirst() }

    fun ids(): List<String> = db.rawQuery(
        "SELECT id FROM sessions ORDER BY updated_ms DESC, id", null
    ).use { c -> buildList { while (c.moveToNext()) add(c.getString(0)) } }

    private fun array(data: JSONObject, name: String): JSONArray =
        if (data.has(name)) data.getJSONArray(name) else JSONArray()

    private fun validate(data: JSONObject): Long {
        require(data.getInt("schema") == 1 && idPattern.matches(data.getString("id")))
        require(data.getString("mode") in listOf("observation", "baseline"))
        require(data.optString("signal_version", "legacy-flutter-v1") in listOf("native-pcm-v1", "legacy-flutter-v1"))
        require(data.getDouble("noise_threshold") in 40.0..100.0)
        require(data.getDouble("motion_threshold") in 1.0..20.0)
        require(data.getInt("activation_s") in 1..10 && data.getInt("recovery_s") in 3..30)
        val model = if (data.isNull("shadow_model")) null else readShadowModel(data.getJSONObject("shadow_model"))
        require(model == null || data.getString("mode") == "observation")
        require(model == null || data.optString("signal_version") == "native-pcm-v1")
        require(model == null || model.mode == "environment" || data.optBoolean("ble_enabled"))
        val rows = data.getJSONArray("rows")
        val duration = if (rows.length() == 0) 0L else rows.getJSONObject(rows.length() - 1).getLong("ms")
        require(duration in 0..900000)
        for (stream in streams) {
            val values = array(data, stream)
            require(values.length() <= limits.getValue(stream))
            var previous = -1L
            for (i in 0 until values.length()) {
                val value = values.getJSONObject(i)
                require(value.get("ms") is Int || value.get("ms") is Long)
                val at = value.getLong("ms")
                require(at in 0..duration)
                if (stream != "wearable_points") require(at >= previous)
                previous = at
                if (stream == "rows") {
                    require(value.getString("kind") in listOf("sample", "transition", "annotation", "review", "end"))
                    require(value.get("state") is String && value.get("code") is String &&
                        value.get("tts") is Boolean)
                    for (field in listOf("noise", "motion")) {
                        require(value.isNull(field) || value.get(field) is Number && value.getDouble(field).isFinite())
                    }
                    require(value.isNull("alert_id") || value.get("alert_id") is Int || value.get("alert_id") is Long)
                } else if (stream == "ble_packets") {
                    require(data.optBoolean("ble_enabled") && value.getInt("segment") > 0)
                    require(value.getInt("bpm") in 0..65535)
                    require(value.getString("contact") in listOf("unknown", "detected", "poor"))
                    val rr = value.getJSONArray("rr_ticks")
                    require(rr.length() <= 64)
                    for (j in 0 until rr.length()) require(rr.get(j) is Int && rr.getInt(j) in 0..65535)
                    if (value.isNull("rmssd_ms")) {
                        require(value.isNull("rmssd_count") && value.isNull("rmssd_span_ms"))
                    } else {
                        require(value.getDouble("rmssd_ms") in 0.0..2250.0 &&
                            value.getInt("bpm") in 1..300 && value.getString("contact") != "poor" &&
                            rr.length() > 0 && value.getInt("rmssd_count") in 30..19200 &&
                            value.getLong("rmssd_span_ms") in 45000L..60000L)
                    }
                    if (i > 0) require(value.getInt("segment") >= values.getJSONObject(i - 1).getInt("segment"))
                } else if (stream == "shadow_points") {
                    require(model != null)
                    require(value.getString("status") in listOf("reference", "deviation", "abstain"))
                    require(value.getInt("row_count") in 0 until rows.length())
                    require(value.getInt("packet_count") in 0..array(data, "ble_packets").length())
                    require(value.getJSONObject("features").length() <= 4 && value.getJSONObject("deviations").length() <= 4)
                    require(value.isNull("score") || value.getDouble("score").isFinite() && value.getDouble("score") >= 0)
                    require((value.getString("status") == "abstain") == value.isNull("score"))
                } else {
                    require(!data.isNull("wearable_start_ms"))
                    require(value.getString("metric") in listOf("heart_rate_bpm", "hrv_rmssd_ms"))
                    require(value.getDouble("value") > 0 && value.getDouble("value") <= 1000)
                    require(value.getLong("age_at_read_ms") >= 0)
                    val source = value.getString("source")
                    require(source.length <= 200 && Regex("^[A-Za-z0-9_][A-Za-z0-9_.]*$").matches(source))
                }
            }
        }
        return duration
    }

    private fun insertStream(id: String, stream: String, values: JSONArray, from: Int = 0) {
        val stmt = db.compileStatement("INSERT INTO streams(session_id,stream,ordinal,elapsed_ms,kind,payload) VALUES(?,?,?,?,?,?)")
        stmt.use { s ->
            for (i in from until values.length()) {
                val value = values.getJSONObject(i)
                s.clearBindings()
                s.bindString(1, id); s.bindString(2, stream); s.bindLong(3, i.toLong())
                s.bindLong(4, value.getLong("ms"))
                s.bindString(5, if (stream == "rows") value.getString("kind") else stream)
                s.bindString(6, value.toString())
                s.executeInsert()
            }
        }
    }

    private fun metadataOf(data: JSONObject): JSONObject = JSONObject().apply {
        val keys = data.keys()
        while (keys.hasNext()) {
            val key = keys.next()
            if (key !in streams && key != "participant_id") put(key, data.get(key))
        }
    }

    private fun write(data: JSONObject, checkpoint: Boolean, updated: Long) {
        val duration = validate(data)
        val id = data.getString("id")
        val present = exists(id)
        if (!present) check(count() < MAX_SESSIONS) { "Archive full" }
        val metadata = metadataOf(data)
        val fields = ContentValues().apply {
            put("mode", data.getString("mode")); put("duration_ms", duration)
            put("signal_version", data.optString("signal_version", "legacy-flutter-v1"))
            put("updated_ms", updated); put("metadata", metadata.toString())
        }
        if (present) {
            db.update("sessions", fields, "id=?", arrayOf(id))
        } else {
            fields.put("id", id)
            if (!data.isNull("shadow_model")) {
                fields.put("participant_id", readShadowModel(data.getJSONObject("shadow_model")).participant)
            }
            db.insertOrThrow("sessions", null, fields)
        }
        for (stream in streams) {
            val values = array(data, stream)
            var from = 0
            if (present && checkpoint) {
                if (stream == "rows") db.delete("streams",
                    "session_id=? AND stream=? AND kind='end'", arrayOf(id, stream))
                from = DatabaseUtils.longForQuery(db,
                    "SELECT COUNT(*) FROM streams WHERE session_id=? AND stream=?",
                    arrayOf(id, stream)).toInt()
                check(from <= values.length()) { "Non-append-only checkpoint" }
            } else {
                db.delete("streams", "session_id=? AND stream=?", arrayOf(id, stream))
            }
            insertStream(id, stream, values, from)
        }
    }

    fun checkpoint(data: JSONObject) = transaction {
        write(data, checkpoint = true, updated = System.currentTimeMillis())
    }

    fun read(id: String): JSONObject {
        require(idPattern.matches(id))
        val data = db.rawQuery("SELECT metadata,participant_id FROM sessions WHERE id=?", arrayOf(id)).use { c ->
            check(c.moveToFirst()) { "Session not found" }
            JSONObject(c.getString(0)).put("participant_id", if (c.isNull(1)) JSONObject.NULL else c.getString(1))
        }
        for (stream in streams) {
            val values = JSONArray()
            db.rawQuery("SELECT payload FROM streams WHERE session_id=? AND stream=? ORDER BY ordinal",
                arrayOf(id, stream)).use { c -> while (c.moveToNext()) values.put(JSONObject(c.getString(0))) }
            data.put(stream, values)
        }
        return data
    }

    // Flutter edits only retrospective Health Connect data; acquisition rows,
    // BLE packets and participant assignment cannot be overwritten by the UI.
    fun updateWearable(input: JSONObject) = transaction {
        val id = input.getString("id")
        val original = read(id)
        val values = array(input, "wearable_points")
        original.put("wearable_points", values)
        original.put("wearable_start_ms", input.opt("wearable_start_ms") ?: JSONObject.NULL)
        validate(original)
        check(values.length() == 0 || !original.isNull("wearable_start_ms"))
        val metadata = metadataOf(original)
        db.update("sessions", ContentValues().apply { put("metadata", metadata.toString()) }, "id=?", arrayOf(id))
        db.delete("streams", "session_id=? AND stream='wearable_points'", arrayOf(id))
        insertStream(id, "wearable_points", values)
    }

    internal fun fitModel(id: String, participant: String, mode: String): ShadowModel {
        val data = read(id)
        require(data.getString("mode") == "baseline" && data.optString("signal_version") == "native-pcm-v1")
        require(data.optString("participant_id") == participant && participantPattern.matches(participant))
        val rows = data.getJSONArray("rows")
        require(rows.length() > 0)
        val end = rows.getJSONObject(rows.length() - 1)
        require(end.getString("kind") == "end" &&
            end.getString("code") in listOf("user_stop", "notification_stop", "session_limit", "monitor_limit"))
        return fitShadow(id, participant, mode, end.getLong("ms"), readEnv(rows),
            readCardiac(data.optJSONArray("ble_packets") ?: JSONArray()))
    }

    fun replay(id: String): Map<String, Any> = replayShadowSession(read(id))

    fun assign(id: String, selection: String?): String? = transaction {
        require(idPattern.matches(id) && exists(id))
        check(read(id).isNull("shadow_model")) { "Shadow session identity is frozen; delete if incorrectly assigned" }
        val code = when {
            selection == null -> null
            selection == "new" -> generateSequence { "P-" + UUID.randomUUID().toString().replace("-", "").take(12) }
                .first { !participantExists(it) }
            else -> {
                require(participantPattern.matches(selection) && participantExists(selection))
                selection
            }
        }
        val fields = ContentValues().apply {
            if (code == null) putNull("participant_id") else put("participant_id", code)
        }
        check(db.update("sessions", fields, "id=?", arrayOf(id)) == 1)
        code
    }

    private fun participantExists(code: String): Boolean = db.rawQuery(
        "SELECT 1 FROM sessions WHERE participant_id=? LIMIT 1", arrayOf(code)
    ).use { it.moveToFirst() }

    fun delete(id: String) {
        require(idPattern.matches(id))
        transaction { db.delete("sessions", "id=?", arrayOf(id)) }
    }

    fun deleteAll() { transaction { db.delete("sessions", null, null) } }
    fun close() { db.close() }
}
