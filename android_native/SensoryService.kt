package com.giandomenicodonofrio.aac_adaptive_poc

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import java.util.concurrent.atomic.AtomicBoolean

class SensoryService : Service(), SensorEventListener {
    companion object {
        const val CHANNEL = "caa_sensory"
        private const val NOTIFICATION_ID = 9301
        private const val MAX_MONITOR_MS = 60 * 60 * 1000L
        private const val STOP = "caa.sensory.STOP"
        private const val START = "caa.sensory.START"
        private var active: SensoryService? = null
        private var pending = false
        private var status = "Sensori disattivati"
        private var lastSessionStatus = ""
        private var generation = 0

        fun snapshot(): Map<String, Any?> = active?.snapshotInternal() ?: mapOf(
            "active" to false, "starting" to pending, "status" to status,
            "recording_status" to lastSessionStatus, "state" to "calm")

        fun start(context: Context, args: Map<*, *>) {
            if (active != null || pending) return
            check(context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                "Microphone permission required"
            }
            val manager = context.getSystemService(NotificationManager::class.java)
            check(manager.areNotificationsEnabled()) { "Notifications must be enabled" }
            val channel = manager.getNotificationChannel(CHANNEL)
            check(channel == null || channel.importance != NotificationManager.IMPORTANCE_NONE) {
                "Monitoring notification disabled"
            }
            val noise = (args["noise"] as? Number)?.toDouble() ?: 72.0
            val motion = (args["motion"] as? Number)?.toDouble() ?: 6.5
            val activation = (args["activation"] as? Number)?.toInt() ?: 2
            val recovery = (args["recovery"] as? Number)?.toInt() ?: 8
            require(noise in 40.0..100.0 && motion in 1.0..20.0 && activation in 1..10 && recovery in 3..30)
            pending = true
            status = "Avvio servizio…"
            val token = ++generation
            try {
                context.startForegroundService(Intent(context, SensoryService::class.java).apply {
                    action = START
                    putExtra("generation", token)
                    putExtra("noise", noise); putExtra("motion", motion)
                    putExtra("activation", activation); putExtra("recovery", recovery)
                })
            } catch (e: Exception) {
                pending = false
                status = "Avvio servizio non riuscito"
                throw e
            }
        }

        fun stop(context: Context) {
            generation++
            pending = false
            active?.finish("user_stop") ?: run {
                context.stopService(Intent(context, SensoryService::class.java))
                status = "Sensori disattivati"
            }
        }

        fun bleStatus(): Map<String, Any?> {
            val service = active
            return service?.ble?.snapshot(service.session != null) ?: mapOf(
                "state" to if (service != null) "idle" else "service_off",
                "locked" to (service?.session != null),
                "ready" to false, "devices" to emptyList<Any>())
        }

        fun bleScan() {
            val service = active ?: error("Start sensory monitoring first")
            check(service.session == null) { "Stop session before selecting another sensor" }
            service.enableBle().scan()
        }

        fun bleChoose(id: String) {
            val service = active ?: error("Service stopped")
            check(service.session == null) { "Stop session before selecting another sensor" }
            service.enableBle().choose(id)
        }

        fun bleStopScan() { active?.ble?.stopScan() }
        fun bleDisconnect() { active?.ble?.disconnect() }

        fun requireArchiveIdle() {
            check(active?.session == null && !pending) { "Stop the recording before opening the archive" }
        }

        fun beginSession(mode: String, baseline: String? = null, participant: String? = null) {
            (active ?: error("Service not active")).begin(mode, baseline, participant)
        }

        fun annotate(id: String, code: String) {
            val service = active ?: return
            if (service.session?.id == id) service.session?.annotate(SystemClock.elapsedRealtime(), code)
        }

        fun speech(enabled: Boolean) {
            active?.setSpeech(enabled)
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private lateinit var sensors: SensorManager
    private lateinit var engine: SensoryEngine
    private var session: SensorySession? = null
    private var ble: BleHeartClient? = null

    private fun enableBle(): BleHeartClient {
        check(Build.VERSION.SDK_INT >= 31 && BleHeartClient.allowed(this)) {
            "Bluetooth permissions required (Android 12+)"
        }
        val existing = ble
        if (existing != null) return existing
        startForeground(NOTIFICATION_ID, notification(true),
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE or
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        return BleHeartClient(this) { at, segment, packet, rmssd ->
            val current = session
            if (current != null && current.captureBle && at >= current.started) {
                current.cardiac(at, segment, packet, rmssd)
            }
        }.also { ble = it }
    }
    private var started = 0L
    private var lastCheckpoint = 0L
    private var running = false
    private var motionAvailable = false
    private var wakeLock: PowerManager.WakeLock? = null
    private var speechActive = false
    private var suppressUntil = 0L
    private var speechDeadline = 0L
    private var audio: AudioRecord? = null
    private val capturing = AtomicBoolean(false)
    // Only numeric summaries are shared with the main thread.
    private data class Reading(val value: Double?, val at: Long)
    @Volatile private var reading: Reading? = null
    @Volatile private var audioFailed = false
    private var lastAudioAt = -1L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP) {
            finish("notification_stop")
            return START_NOT_STICKY
        }
        if (running) return START_NOT_STICKY
        if (intent?.action != START || !pending || intent.getIntExtra("generation", -1) != generation) {
            stopSelf()
            return START_NOT_STICKY
        }
        pending = false
        try {
            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel(CHANNEL, "Monitoraggio sensoriale", NotificationManager.IMPORTANCE_LOW))
            val notification = notification()
            if (Build.VERSION.SDK_INT >= 30) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            engine = SensoryEngine(intent.getDoubleExtra("noise", 72.0),
                intent.getDoubleExtra("motion", 6.5),
                intent.getIntExtra("activation", 2) * 1000L,
                intent.getIntExtra("recovery", 8) * 1000L)
            started = SystemClock.elapsedRealtime()
            sensors = getSystemService(SensorManager::class.java)
            val sensor = sensors.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)
            motionAvailable = sensor != null && sensors.registerListener(this, sensor, 100000, handler)
            wakeLock = getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "CAA:Sensory").apply {
                    setReferenceCounted(false)
                    acquire(MAX_MONITOR_MS + 10000)
                }
            startAudio()
            running = true
            active = this
            status = "Monitoraggio in background attivo"
            handler.post(ticker)
        } catch (_: Exception) {
            status = "Avvio sensori non riuscito"
            release()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun notification(includeBle: Boolean = ble != null): Notification {
        val open = PendingIntent.getActivity(this, 9301,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val stop = PendingIntent.getService(this, 9302,
            Intent(this, SensoryService::class.java).setAction(STOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle("Monitoraggio sensoriale CAA")
            .setContentText(if (includeBle) "Microfono e movimento · BLE abilitato" else "Microfono e movimento · elaborazione locale")
            .setContentIntent(open).setOngoing(true).setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .addAction(Notification.Action.Builder(android.R.drawable.ic_media_pause, "Ferma", stop).build())
            .build()
    }

    private fun startAudio() {
        val rate = 16000
        val minimum = AudioRecord.getMinBufferSize(rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        check(minimum > 0) { "Microphone unsupported" }
        val recorder = AudioRecord(MediaRecorder.AudioSource.MIC, rate,
            AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, maxOf(minimum, 6400))
        audio = recorder
        check(recorder.state == AudioRecord.STATE_INITIALIZED)
        recorder.startRecording()
        check(recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING)
        capturing.set(true)
        Thread({
            val buffer = ShortArray(1600)
            try {
                while (capturing.get()) {
                    val n = recorder.read(buffer, 0, buffer.size)
                    if (n <= 0) { audioFailed = true; break }
                    reading = Reading(pcmLevel(buffer, n), SystemClock.elapsedRealtime())
                    buffer.fill(0)
                }
            } catch (_: Exception) {
                if (capturing.get()) audioFailed = true
            } finally {
                buffer.fill(0)
                try { recorder.release() } catch (_: Exception) {}
            }
        }, "CAA-metric-audio").start()
    }

    private fun setSpeech(enabled: Boolean) {
        val now = SystemClock.elapsedRealtime()
        speechActive = enabled
        speechDeadline = if (enabled) now + 120000 else 0
        suppressUntil = now + 750
        engine.clearNoise()
        reading = null
    }

    private fun begin(mode: String, baseline: String?, participant: String?) {
        check(running && session == null) { "Session already active or service stopped" }
        require(mode in listOf("baseline", "observation", "wearable", "ble", "baseline_ble",
            "environment", "environment_hr", "environment_hr_rmssd"))
        val shadow = mode in listOf("environment", "environment_hr", "environment_hr_rmssd")
        val capture = mode in listOf("ble", "baseline_ble", "environment_hr", "environment_hr_rmssd")
        if (capture) check(ble?.isReady == true) { "Connect the heart sensor first" }
        ble?.stopScan()
        val archive = TelemetryArchive.of(this)
        check(archive.count() < TelemetryArchive.MAX_SESSIONS) { "Archive full" }
        val model = if (shadow) archive.fitModel(baseline ?: error("Select baseline"),
            participant ?: error("Select participant"), mode) else null
        val now = SystemClock.elapsedRealtime()
        ble?.resetWindow(now)
        engine.reset()
        val candidate = SensorySession(if (mode == "baseline" || mode == "baseline_ble") "baseline" else "observation",
            engine, now, if (mode == "wearable") System.currentTimeMillis() else null,
            archive, capture, model)
        candidate.save(now, System.currentTimeMillis(), "interrupted_checkpoint")
        session = candidate
        lastCheckpoint = now
        lastSessionStatus = ""
    }

    private val ticker = object : Runnable {
        override fun run() {
            if (!running) return
            val now = SystemClock.elapsedRealtime()
            if (now - started >= MAX_MONITOR_MS) { finish("monitor_limit"); return }
            if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED ||
                !getSystemService(NotificationManager::class.java).areNotificationsEnabled() ||
                getSystemService(NotificationManager::class.java).getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE) {
                finish("permission_revoked"); return
            }
            if (audioFailed) { finish("microphone_error"); return }
            ble?.checkPermission()
            // Never interpret TTS as environment. A lost completion callback
            // stops acquisition rather than accidentally including speech.
            if (speechActive && now >= speechDeadline) { finish("tts_timeout"); return }
            val muted = speechActive || now < suppressUntil
            val current = reading
            if (muted) engine.clearNoise()
            else if (current != null && current.at > lastAudioAt && now - current.at <= 1000) {
                lastAudioAt = current.at
                if (current.value == null) engine.clearNoise()
                else engine.updateNoise(current.value, current.at)
            }
            val before = engine.state
            engine.tick(now)
            val s = session
            if (s != null) {
                if (s.elapsed(now) >= 900000 || s.full) { finish("session_limit"); return }
                if (before != engine.state) s.transition(now)
                s.sample(now, muted)
                if (now - lastCheckpoint >= 5000) {
                    try {
                        s.save(now, System.currentTimeMillis(), "interrupted_checkpoint")
                        lastCheckpoint = now
                    } catch (_: Exception) { finish("storage_error"); return }
                }
            }
            handler.postDelayed(this, 200)
        }
    }

    private fun snapshotInternal(): Map<String, Any?> {
        val s = session
        val now = SystemClock.elapsedRealtime()
        return mapOf("active" to running, "starting" to false, "status" to status,
            "state" to engine.state, "noise" to engine.noise, "motion" to engine.motion,
            "motion_available" to motionAvailable,
            "recording_id" to s?.id, "mode" to s?.mode, "elapsed_ms" to (s?.elapsed(now) ?: 0),
            "can_review" to (s?.canReview ?: false), "recording_status" to lastSessionStatus,
            "shadow_mode" to s?.shadowModel?.mode, "shadow_point" to s?.latestShadow?.bridge())
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (!running || event.sensor.type != Sensor.TYPE_LINEAR_ACCELERATION) return
        val at = event.timestamp / 1000000L
        if (SystemClock.elapsedRealtime() - at > 1000) return
        engine.updateMotion(motionMagnitude(event.values[0], event.values[1], event.values[2]), at)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    private fun release() {
        running = false
        ble?.close()
        ble = null
        handler.removeCallbacksAndMessages(null)
        if (::sensors.isInitialized) sensors.unregisterListener(this)
        val wasCapturing = capturing.getAndSet(false)
        val recorder = audio
        audio = null
        try { recorder?.stop() } catch (_: Exception) {}
        // Capture thread releases the recorder after a blocking read returns.
        if (!wasCapturing) try { recorder?.release() } catch (_: Exception) {}
        reading = null
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        if (active === this) active = null
    }

    private fun finish(reason: String) {
        val s = session
        session = null
        if (s != null) {
            try {
                s.save(SystemClock.elapsedRealtime(), System.currentTimeMillis(), reason)
                lastSessionStatus = "Sessione salvata"
            } catch (_: Exception) {
                lastSessionStatus = "Salvataggio finale fallito: disponibile ultimo checkpoint"
            }
        }
        status = if (reason in listOf("microphone_error", "storage_error", "permission_revoked", "tts_timeout"))
            "Monitoraggio interrotto: $reason" else "Sensori disattivati"
        release()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        if (running) finish("service_destroyed") else release()
        super.onDestroy()
    }
}
