package com.giandomenicodonofrio.aac_adaptive_poc

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.os.SystemClock
import java.util.UUID

// All mutable state belongs to the service main thread. GATT callback payloads
// are copied at receipt and marshalled to that thread; late callbacks are ignored.
@SuppressLint("MissingPermission")
internal class BleHeartClient(
    private val context: Context,
    private val onPacket: (Long, Int, HeartPacket, Rmssd?) -> Unit,
) {
    companion object {
        val HRS: UUID = UUID.fromString("0000180d-0000-1000-8000-00805f9b34fb")
        val HRM: UUID = UUID.fromString("00002a37-0000-1000-8000-00805f9b34fb")
        val CCCD: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
        fun allowed(c: Context): Boolean = Build.VERSION.SDK_INT >= 31 &&
            c.checkSelfPermission(Manifest.permission.BLUETOOTH_SCAN) == PackageManager.PERMISSION_GRANTED &&
            c.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
    }

    private val handler = Handler(Looper.getMainLooper())
    private val adapter get() = context.getSystemService(BluetoothManager::class.java)?.adapter
    private fun available(): Boolean = try {
        allowed(context) && adapter?.isEnabled == true
    } catch (_: Exception) { false }
    private data class Found(val device: BluetoothDevice, val name: String, val rssi: Int)
    private val found = linkedMapOf<String, Found>()
    private var scanner: ScanCallback? = null
    private var gatt: BluetoothGatt? = null
    private var selected: BluetoothDevice? = null
    private var selectedName: String? = null
    private var state = "idle"
    private var retries = 0
    private var generation = 0
    private var segment = 0
    private var ready = false
    private var lastAt: Long? = null
    private var notBefore = 0L
    private var lastPacket: HeartPacket? = null
    private var lastRmssd: Rmssd? = null
    private val window = RrWindow()
    private var deadline: Runnable? = null
    private var reconnect: Runnable? = null
    private var scanDeadline: Runnable? = null
    val hasSelection get() = selected != null
    val isReady get() = ready

    fun snapshot(locked: Boolean): Map<String, Any?> {
        val at = lastAt
        val fresh = at != null && SystemClock.elapsedRealtime() - at <= 5000 && ready
        val p = if (fresh) lastPacket else null
        val rm = if (fresh) lastRmssd else null
        return mapOf("state" to state, "scanning" to (scanner != null),
            "selected" to selectedName, "ready" to ready, "locked" to locked,
            "bpm" to p?.let { packet -> packet.bpm.takeIf { it in 1..300 && packet.contact != "poor" } },
            "contact" to p?.contact, "rr_count" to p?.rrTicks?.size,
            "rmssd" to rm?.value, "rmssd_count" to rm?.count,
            "age_ms" to if (fresh) SystemClock.elapsedRealtime() - at!! else null,
            "devices" to found.entries.map { (id, v) ->
                mapOf("id" to id, "name" to v.name, "rssi" to v.rssi)
            })
    }

    fun scan() {
        check(allowed(context)) { "Bluetooth permissions required (Android 12+)" }
        check(available()) { "Bluetooth disabled" }
        check(selected == null && gatt == null) { "Disconnect first" }
        stopScan()
        found.clear()
        val callback = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, result: ScanResult) {
                handler.post {
                    if (scanner !== this || !allowed(context)) return@post
                    val device = result.device
                    val existing = found.entries.firstOrNull { it.value.device == device }?.key
                    if (existing == null && found.size >= 30) return@post
                    val id = existing ?: UUID.randomUUID().toString()
                    val name = result.scanRecord?.deviceName?.take(64)?.ifBlank { "Sensore cardiaco" }
                        ?: "Sensore cardiaco"
                    found[id] = Found(device, name, result.rssi)
                }
            }
            override fun onScanFailed(errorCode: Int) {
                handler.post { if (scanner === this) { stopScan(); state = "scan_error" } }
            }
        }
        scanner = callback
        state = "scanning"
        try {
            val le = adapter?.bluetoothLeScanner ?: error("Scanner unavailable")
            le.startScan(listOf(ScanFilter.Builder().setServiceUuid(ParcelUuid(HRS)).build()),
                ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_BALANCED).build(), callback)
            val timeout = Runnable { stopScan() }
            scanDeadline = timeout
            handler.postDelayed(timeout, 12000)
        } catch (e: Exception) {
            stopScan()
            state = "scan_error"
            throw e
        }
    }

    fun stopScan() {
        scanDeadline?.let { handler.removeCallbacks(it) }
        scanDeadline = null
        val old = scanner
        scanner = null
        if (old != null) {
            try { adapter?.bluetoothLeScanner?.stopScan(old) } catch (_: Exception) {}
            if (state == "scanning") state = "idle"
        }
    }

    fun choose(id: String) {
        check(allowed(context) && selected == null)
        val item = found[id] ?: error("Device no longer available")
        stopScan()
        found.clear()
        selected = item.device
        selectedName = item.name
        retries = 0
        connect()
    }

    private fun connect() {
        val device = selected ?: return
        if (!available()) { disconnect("unavailable"); return }
        closeGatt()
        val token = ++generation
        state = "connecting"
        val callback = object : BluetoothGattCallback() {
            private fun dispatch(g: BluetoothGatt, task: () -> Unit) {
                handler.post {
                    if (token == generation && gatt === g && allowed(context)) {
                        try { task() } catch (_: Exception) { lost("gatt_error") }
                    }
                }
            }
            override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) {
                dispatch(g) {
                    if (status != BluetoothGatt.GATT_SUCCESS || newState == BluetoothProfile.STATE_DISCONNECTED) {
                        lost("disconnected")
                    } else if (newState == BluetoothProfile.STATE_CONNECTED) {
                        state = "discovering"
                        if (!g.discoverServices()) lost("gatt_error")
                    }
                }
            }
            override fun onServicesDiscovered(g: BluetoothGatt, status: Int) {
                dispatch(g) {
                    val characteristic = g.getService(HRS)?.getCharacteristic(HRM)
                    val descriptor = characteristic?.getDescriptor(CCCD)
                    if (status != BluetoothGatt.GATT_SUCCESS || characteristic == null ||
                        descriptor == null || characteristic.properties and BluetoothGattCharacteristic.PROPERTY_NOTIFY == 0) {
                        disconnect("unsupported")
                    } else {
                        state = "subscribing"
                        check(g.setCharacteristicNotification(characteristic, true))
                        val bytes = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                        val ok = if (Build.VERSION.SDK_INT >= 33) {
                            g.writeDescriptor(descriptor, bytes) == BluetoothStatusCodes.SUCCESS
                        } else {
                            @Suppress("DEPRECATION")
                            descriptor.value = bytes
                            @Suppress("DEPRECATION")
                            g.writeDescriptor(descriptor)
                        }
                        if (!ok) lost("subscribe_error")
                    }
                }
            }
            override fun onDescriptorWrite(g: BluetoothGatt, d: BluetoothGattDescriptor, status: Int) {
                dispatch(g) {
                    if (d.uuid == CCCD && d.characteristic.uuid == HRM) {
                        if (status == BluetoothGatt.GATT_SUCCESS) {
                            deadline?.let { handler.removeCallbacks(it) }
                            deadline = null
                            ready = true
                            segment++
                            state = "connected"
                            // Do not replenish retry budget after brief reconnections.
                            resetWindow()
                            armDataTimeout()
                        } else lost("subscribe_error")
                    }
                }
            }
            override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray) {
                val at = SystemClock.elapsedRealtime()
                val copy = value.copyOf()
                dispatch(g) { if (c.uuid == HRM) receive(at, copy) }
            }
            @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
            override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic) {
                val at = SystemClock.elapsedRealtime()
                val copy = c.value?.copyOf() ?: return
                dispatch(g) { if (c.uuid == HRM) receive(at, copy) }
            }
        }
        try {
            gatt = device.connectGatt(context, false, callback, BluetoothDevice.TRANSPORT_LE)
            check(gatt != null)
            val timeout = Runnable { if (token == generation && !ready) lost("connect_timeout") }
            deadline = timeout
            handler.postDelayed(timeout, 15000)
        } catch (_: Exception) {
            lost("connect_error")
        }
    }

    private fun armDataTimeout() {
        deadline?.let { handler.removeCallbacks(it) }
        val token = generation
        val task = Runnable { if (token == generation && ready) lost("no_data") }
        deadline = task
        handler.postDelayed(task, 15000)
    }

    private fun receive(at: Long, value: ByteArray) {
        if (!ready || at < notBefore || SystemClock.elapsedRealtime() - at > 1000) return
        val packet = parseHeartRate(value)
        if (packet == null) {
            resetWindow()
            return
        }
        armDataTimeout()
        val rm = window.add(at, packet)
        lastAt = at
        lastPacket = packet
        lastRmssd = rm
        onPacket(at, segment, packet, rm)
    }

    fun resetWindow(boundary: Long = SystemClock.elapsedRealtime()) {
        notBefore = boundary
        window.clear()
        lastAt = null
        lastPacket = null
        lastRmssd = null
    }

    private fun closeGatt() {
        generation++
        deadline?.let { handler.removeCallbacks(it) }
        deadline = null
        ready = false
        resetWindow()
        val old = gatt
        gatt = null
        try { old?.disconnect() } catch (_: Exception) {}
        try { old?.close() } catch (_: Exception) {}
    }

    private fun lost(reason: String) {
        closeGatt()
        if (selected == null || !available() || retries >= 3) {
            disconnect(reason)
            return
        }
        retries++
        state = "reconnecting"
        val token = generation
        val task = Runnable {
            reconnect = null
            if (token == generation && selected != null) connect()
        }
        reconnect?.let { handler.removeCallbacks(it) }
        reconnect = task
        handler.postDelayed(task, retries * 2000L)
    }

    fun checkPermission() {
        if ((scanner != null || selected != null) &&
            !available()) disconnect("unavailable")
    }

    fun disconnect(reason: String = "idle") {
        stopScan()
        reconnect?.let { handler.removeCallbacks(it) }
        reconnect = null
        selected = null
        selectedName = null
        closeGatt()
        found.clear()
        state = reason
    }

    fun close() { disconnect(); handler.removeCallbacksAndMessages(null) }
}
