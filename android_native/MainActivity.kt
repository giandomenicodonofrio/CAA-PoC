package com.giandomenicodonofrio.aac_adaptive_poc

import android.app.Activity
import android.content.Intent
import android.nfc.NfcAdapter
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.zip.ZipOutputStream
import java.util.zip.ZipEntry
import org.json.JSONObject

class MainActivity : FlutterFragmentActivity() {
    private val health by lazy { HealthBridge(this) }

    override fun onCreate(savedInstanceState: Bundle?) {
        health.register()
        super.onCreate(savedInstanceState)
    }
    private lateinit var channel: MethodChannel
    private var reading = false
    private var generation = 0
    private var pending: MethodChannel.Result? = null
    private var exportBytes: ByteArray? = null
    private val limit = 16 * 1024 * 1024
    private val nfc get() = NfcAdapter.getDefaultAdapter(this)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "caa/device")
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "healthStatus", "healthPermission", "healthRead", "healthSettings" -> health.handle(call, result)
                    "bleStatus" -> result.success(SensoryService.bleStatus() + ("supported" to
                        (android.os.Build.VERSION.SDK_INT >= 31 &&
                            packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_BLUETOOTH_LE))))
                    "bleScan", "bleChoose" -> {
                        check(lifecycle.currentState.isAtLeast(androidx.lifecycle.Lifecycle.State.RESUMED)) {
                            "Open the app before selecting a wearable"
                        }
                        if (call.method == "bleScan") SensoryService.bleScan()
                        else SensoryService.bleChoose(call.arguments as String)
                        result.success(null)
                    }
                    "bleStopScan" -> { SensoryService.bleStopScan(); result.success(null) }
                    "bleDisconnect" -> { SensoryService.bleDisconnect(); result.success(null) }
                    "archiveCount", "archiveIds", "archiveRead", "archiveWearable",
                    "archiveAssign", "archiveDelete", "archiveDeleteAll", "archiveReplay" -> {
                        SensoryService.requireArchiveIdle()
                        val archive = TelemetryArchive.of(this)
                        when (call.method) {
                            "archiveCount" -> result.success(archive.count())
                            "archiveIds" -> result.success(archive.ids())
                            "archiveRead" -> result.success(archive.read(call.arguments as String).toString())
                            "archiveReplay" -> result.success(archive.replay(call.arguments as String))
                            "archiveWearable" -> { archive.updateWearable(JSONObject(call.arguments as String)); result.success(null) }
                            "archiveAssign" -> result.success(archive.assign(
                                call.argument<String>("id") ?: error("Missing id"), call.argument<String>("selection")))
                            "archiveDelete" -> { archive.delete(call.arguments as String); result.success(null) }
                            "archiveDeleteAll" -> { archive.deleteAll(); result.success(null) }
                        }
                    }
                    "sensoryStatus" -> result.success(SensoryService.snapshot())
                    "sensoryStart" -> {
                        check(lifecycle.currentState.isAtLeast(androidx.lifecycle.Lifecycle.State.RESUMED)) {
                            "Open the app before starting monitoring"
                        }
                        SensoryService.start(this, call.arguments as? Map<*, *> ?: emptyMap<String, Any>())
                        result.success(null)
                    }
                    "sensoryStop" -> { SensoryService.stop(this); result.success(null) }
                    "sensorySession" -> {
                        SensoryService.beginSession(call.arguments as String)
                        result.success(null)
                    }
                    "shadowSession" -> {
                        check(lifecycle.currentState.isAtLeast(androidx.lifecycle.Lifecycle.State.RESUMED))
                        SensoryService.beginSession(call.argument<String>("mode") ?: error("Missing mode"),
                            call.argument<String>("baseline"), call.argument<String>("participant"))
                        result.success(null)
                    }
                    "sensoryAnnotate" -> {
                        SensoryService.annotate(call.argument<String>("id") ?: "", call.argument<String>("code") ?: "")
                        result.success(null)
                    }
                    "sensorySpeech" -> {
                        SensoryService.speech(call.arguments == true)
                        result.success(null)
                    }
                    "nfcStatus" -> result.success(when {
                        nfc == null -> "unavailable"
                        nfc?.isEnabled != true -> "disabled"
                        else -> "ready"
                    })
                    "startNfc" -> {
                        val adapter = nfc
                        if (adapter == null || !adapter.isEnabled) {
                            result.error("NFC", "NFC unavailable", null)
                        } else {
                            stopReader()
                            val current = ++generation
                            reading = true
                            val flags = NfcAdapter.FLAG_READER_NFC_A or
                                NfcAdapter.FLAG_READER_NFC_B or NfcAdapter.FLAG_READER_NFC_F or
                                NfcAdapter.FLAG_READER_NFC_V or NfcAdapter.FLAG_READER_SKIP_NDEF_CHECK
                            adapter.enableReaderMode(this, { tag ->
                                val id = tag.id?.joinToString("") { "%02X".format(it.toInt() and 255) }
                                if (!id.isNullOrEmpty()) {
                                    runOnUiThread {
                                        if (reading && current == generation) channel.invokeMethod("tag", id)
                                    }
                                }
                            }, flags, Bundle())
                            result.success(null)
                        }
                    }
                    "stopNfc" -> { stopReader(); result.success(null) }
                    "exportFile", "exportCsv", "exportDataset", "importFile" -> {
                        if (pending != null) {
                            result.error("BUSY", "File operation already in progress", null)
                        } else {
                            val exporting = call.method != "importFile"
                            val csv = call.method == "exportCsv"
                            val dataset = call.method == "exportDataset"
                            val bytes = if (dataset) {
                                SensoryService.requireArchiveIdle()
                                zipDataset(call.arguments as? Map<*, *> ?: error("Invalid dataset"))
                            } else if (exporting) call.arguments as? ByteArray else null
                            if (exporting && (bytes == null || bytes.size > limit)) {
                                result.error("FILE", "Invalid backup", null)
                            } else {
                                val intent = Intent(if (exporting) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                                intent.addCategory(Intent.CATEGORY_OPENABLE)
                                intent.type = if (dataset) "application/zip" else if (csv) "text/csv" else if (exporting) "application/json" else "*/*"
                                if (exporting) intent.putExtra(Intent.EXTRA_TITLE,
                                    if (dataset) "caa-dataset.zip" else if (csv) "caa-telemetry.csv" else "caa-profile.json")
                                pending = result
                                exportBytes = bytes
                                try {
                                    startActivityForResult(intent, if (exporting) 701 else 702)
                                } catch (e: Exception) {
                                    pending = null
                                    exportBytes = null
                                    result.error("FILE", "File picker unavailable", null)
                                }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                if (call.method == "startNfc") stopReader()
                result.error("DEVICE", e.message, null)
            }
        }
    }

    private fun zipDataset(entries: Map<*, *>): ByteArray {
        require(entries.size in 3..23)
        val output = ByteArrayOutputStream()
        var total = 0L
        ZipOutputStream(output).use { zip ->
            for ((key, value) in entries) {
                val name = key as? String ?: error("Invalid file name")
                val bytes = value as? ByteArray ?: error("Invalid file")
                require(name in listOf("manifest.csv", "quality.csv", "README.txt") ||
                    Regex("sessions/[0-9a-f]{16}\\.csv").matches(name))
                total += bytes.size
                require(total <= limit)
                zip.putNextEntry(ZipEntry(name).apply { time = 0L })
                zip.write(bytes)
                zip.closeEntry()
            }
        }
        return output.toByteArray()
    }

    private fun stopReader() {
        generation++
        if (reading) {
            reading = false
            try { nfc?.disableReaderMode(this) } catch (_: Exception) {}
        }
    }

    override fun onPause() {
        SensoryService.bleStopScan()
        health.cancelRead()
        stopReader()
        super.onPause()
    }

    override fun onDestroy() {
        health.close()
        super.onDestroy()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 701 && requestCode != 702) return
        val reply = pending ?: return
        val bytes = exportBytes
        exportBytes = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pending = null
            reply.success(if (requestCode == 701) false else null)
            return
        }
        Thread {
            try {
                val value: Any = if (requestCode == 701) {
                    val out = contentResolver.openOutputStream(uri, "wt") ?: error("No output stream")
                    out.use { it.write(bytes ?: error("Missing backup")) }
                    true
                } else {
                    val input = contentResolver.openInputStream(uri) ?: error("No input stream")
                    input.use {
                        val output = ByteArrayOutputStream()
                        val buffer = ByteArray(8192)
                        while (true) {
                            val n = it.read(buffer)
                            if (n < 0) break
                            if (output.size() + n > limit) error("File too large")
                            output.write(buffer, 0, n)
                        }
                        output.toByteArray()
                    }
                }
                runOnUiThread { pending = null; reply.success(value) }
            } catch (e: Exception) {
                runOnUiThread { pending = null; reply.error("FILE", "File operation failed", null) }
            }
        }.start()
    }
}
