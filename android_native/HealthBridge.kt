package com.giandomenicodonofrio.aac_adaptive_poc

import android.content.Intent
import androidx.activity.result.ActivityResultLauncher
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.HeartRateVariabilityRmssdRecord
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.time.Instant

class HealthBridge(private val activity: MainActivity) {
    private val scope = MainScope()
    private var readJob: Job? = null
    private var permissionResult: MethodChannel.Result? = null
    private lateinit var launcher: ActivityResultLauncher<Set<String>>
    private val hr = HealthPermission.getReadPermission(HeartRateRecord::class)
    private val hrv = HealthPermission.getReadPermission(HeartRateVariabilityRmssdRecord::class)

    fun register() {
        launcher = activity.registerForActivityResult(
            PermissionController.createRequestPermissionResultContract()
        ) { granted ->
            permissionResult?.success(metrics(granted))
            permissionResult = null
        }
    }

    private fun metrics(granted: Set<String>): List<String> = buildList {
        if (hr in granted) add("heart_rate_bpm")
        if (hrv in granted) add("hrv_rmssd_ms")
    }

    private fun status(): String = when (HealthConnectClient.getSdkStatus(activity)) {
        HealthConnectClient.SDK_AVAILABLE -> "ready"
        HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> "update"
        else -> "unavailable"
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "healthStatus" -> result.success(status())
            "healthSettings" -> {
                activity.startActivity(Intent(HealthConnectClient.getHealthConnectSettingsAction()))
                result.success(null)
            }
            "healthPermission" -> {
                if (status() != "ready" || permissionResult != null || readJob?.isActive == true) {
                    result.error("HEALTH", "Unavailable or busy", null)
                    return
                }
                val permission = when (call.arguments as? String) {
                    "heart_rate_bpm" -> hr
                    "hrv_rmssd_ms" -> hrv
                    else -> { result.error("HEALTH", "Invalid metric", null); return }
                }
                permissionResult = result
                try {
                    launcher.launch(setOf(permission))
                } catch (_: Exception) {
                    permissionResult = null
                    result.error("HEALTH", "Permission request failed", null)
                }
            }
            "healthRead" -> {
                val start = call.argument<Number>("start_ms")?.toLong()
                val end = call.argument<Number>("end_ms")?.toLong()
                if (status() != "ready" || start == null || end == null || start <= 0 ||
                    end <= start || end - start > 900000 || end > System.currentTimeMillis() + 2000 ||
                    readJob?.isActive == true || permissionResult != null) {
                    result.error("HEALTH", "Invalid window or unavailable", null)
                    return
                }
                readJob = scope.launch {
                    try {
                        result.success(read(start, end))
                    } catch (_: CancellationException) {
                        result.error("HEALTH", "Read cancelled", null)
                    } catch (_: Exception) {
                        result.error("HEALTH", "Read failed or permission missing", null)
                    }
                }
            }
        }
    }

    private suspend fun read(start: Long, end: Long): Map<String, Any> {
        val client = HealthConnectClient.getOrCreate(activity)
        val granted = client.permissionController.getGrantedPermissions()
        if (hr !in granted && hrv !in granted) error("No permissions")
        val window = TimeRangeFilter.between(Instant.ofEpochMilli(start), Instant.ofEpochMilli(end))
        val points = mutableListOf<Map<String, Any>>()
        fun add(time: Instant, metric: String, value: Double, source: String) {
            val ms = time.toEpochMilli()
            if (ms < start || ms > end) return
            if (points.size >= 10000) error("Too many samples")
            points.add(mapOf("time_ms" to ms, "metric" to metric, "value" to value, "source" to source))
        }
        if (hr in granted) {
            var token: String? = null
            var pages = 0
            do {
                if (++pages > 30) error("Too many pages")
                val response = client.readRecords(ReadRecordsRequest(
                    HeartRateRecord::class, window, pageSize = 500, pageToken = token))
                for (record in response.records) {
                    for (sample in record.samples) {
                        add(sample.time, "heart_rate_bpm", sample.beatsPerMinute.toDouble(),
                            record.metadata.dataOrigin.packageName)
                    }
                }
                token = response.pageToken
            } while (!token.isNullOrEmpty())
        }
        if (hrv in granted) {
            var token: String? = null
            var pages = 0
            do {
                if (++pages > 30) error("Too many pages")
                val response = client.readRecords(ReadRecordsRequest(
                    HeartRateVariabilityRmssdRecord::class, window, pageSize = 500, pageToken = token))
                for (record in response.records) {
                    add(record.time, "hrv_rmssd_ms", record.heartRateVariabilityMillis,
                        record.metadata.dataOrigin.packageName)
                }
                token = response.pageToken
            } while (!token.isNullOrEmpty())
        }
        return mapOf("records" to points, "granted" to metrics(granted), "read_ms" to System.currentTimeMillis())
    }

    fun cancelRead() { readJob?.cancel() }
    fun close() {
        scope.cancel()
        permissionResult?.error("HEALTH", "Activity closed", null)
        permissionResult = null
    }
}
