package dev.punchtracker.punch_tracker

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.SystemClock
import org.json.JSONObject
import java.io.BufferedWriter
import java.io.File
import java.util.UUID
import kotlin.math.abs
import kotlin.math.pow

/** All sensor callbacks, file operations and status reads run on the same worker. */
class SensorRecorder(context: Context, private val handler: Handler) : SensorEventListener {
    private val manager = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val acceleration = manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
    private val gyroscope = manager.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
    private val directory = File(context.filesDir, "recordings")
    private val accelRate = Rate()
    private val gyroRate = Rate()
    private var accel: FloatArray? = null
    private var gyro: FloatArray? = null
    private var gravity: DoubleArray? = null
    private var accelTime = 0L
    private var gyroTime = 0L
    private var listening = false
    private var recording: Recording? = null
    private var lastSaved: String? = null
    private var error: String? = null
    private var clipCount = 0L
    var sampleListener: ((DoubleArray) -> Unit)? = null

    fun open() {
        if (listening) return
        error = null
        if (acceleration == null || gyroscope == null) {
            error = "Accelerometer or gyroscope unavailable."
            return
        }
        accelRate.reset()
        gyroRate.reset()
        accel = null
        gyro = null
        gravity = null
        accelTime = 0
        gyroTime = 0
        clipCount = 0
        try {
            // 5 ms requested period (200 Hz), no batching latency.
            val a = manager.registerListener(this, acceleration, 5000, 0, handler)
            val g = manager.registerListener(this, gyroscope, 5000, 0, handler)
            listening = a && g
            if (!listening) {
                manager.unregisterListener(this)
                error = "Could not start both sensors."
            }
        } catch (e: Exception) {
            manager.unregisterListener(this)
            error = e.message ?: "Could not start sensors."
        }
    }

    fun close() {
        manager.unregisterListener(this)
        listening = false
        try {
            stop()
        } catch (e: Exception) {
            error = e.message ?: "Could not save recording."
        }
    }

    fun start(label: String, wrist: String) {
        check(listening) { error ?: "Sensors are not running." }
        check(recording == null) { "Already recording." }
        require(label.isNotBlank() && wrist in listOf("left", "right"))
        check(directory.isDirectory || directory.mkdirs()) { "Cannot create recordings folder." }
        val slug = label.lowercase().replace(Regex("[^a-z0-9]+"), "-").trim('-').take(40)
        val name = "${System.currentTimeMillis()}_${wrist}_${slug}_${UUID.randomUUID().toString().take(8)}"
        val file = File(directory, "$name.csv.partial")
        val writer = file.bufferedWriter()
        try {
            writer.write("t_ms,ax,ay,az,gx,gy,gz,gravity_x,gravity_y,gravity_z,accel_t_ms,gyro_t_ms,event,accel_clipped,gyro_clipped\n")
            recording = Recording(name, label, wrist, SystemClock.elapsedRealtimeNanos(), file, writer)
            error = null
            clipCount = 0
        } catch (e: Exception) {
            writer.close()
            throw e
        }
    }

    fun stop() {
        val current = recording ?: return
        recording = null
        current.writer.close()
        val csv = File(directory, "${current.name}.csv")
        val metadata = JSONObject()
            .put("v", 1)
            .put("label", current.label)
            .put("wrist", current.wrist)
            .put("sampleHz", current.accelRate.hz)
            .put("gyroHz", current.gyroRate.hz)
            .put("maxRangeG", acceleration!!.maximumRange / SensorManager.GRAVITY_EARTH)
            .put("gyroMaxRangeRadS", gyroscope!!.maximumRange)
            .put("rows", current.rows)
            .put("clippedAccelSamples", clipCount)
            .put("csv", csv.name)
        File(directory, "${current.name}.json").writeText(metadata.toString(2))
        check(current.file.renameTo(csv)) { "Could not finalize CSV; partial file retained." }
        lastSaved = csv.name
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (!listening) return
        val isAccel = event.sensor.type == Sensor.TYPE_ACCELEROMETER
        if (isAccel) {
            val previous = accelTime
            accelTime = event.timestamp
            accel = event.values.copyOf(3)
            accelRate.add(accelTime)
            val estimate = gravity
            if (estimate == null) {
                gravity = DoubleArray(3) { accel!![it].toDouble() }
            } else {
                // Equivalent to alpha=0.1 at 100 Hz, adjusted for actual timing.
                val dt = ((accelTime - previous) / 1e9).coerceAtLeast(0.0)
                val alpha = 1.0 - 0.9.pow(dt / 0.01)
                for (axis in 0..2) estimate[axis] += alpha * (accel!![axis] - estimate[axis])
            }
        } else {
            gyroTime = event.timestamp
            gyro = event.values.copyOf(3)
            gyroRate.add(gyroTime)
        }
        val accelClipped = clipped(accel, acceleration)
        val gyroClipped = clipped(gyro, gyroscope)
        if (isAccel && gyro != null && kotlin.math.abs(accelTime - gyroTime) <= 50_000_000L) {
            val a = accel!!
            val g = gyro!!
            sampleListener?.invoke(doubleArrayOf(
                accelTime / 1e6, a[0].toDouble(), a[1].toDouble(), a[2].toDouble(),
                g[0].toDouble(), g[1].toDouble(), g[2].toDouble(),
                acceleration!!.maximumRange / SensorManager.GRAVITY_EARTH.toDouble(),
                if (accelClipped) 1.0 else 0.0
            ))
        }
        val current = recording ?: return
        if (event.timestamp < current.started) return // Ignore pre-start queued events.
        if (isAccel && accelClipped) clipCount++
        try {
            val rate = if (isAccel) current.accelRate else current.gyroRate
            rate.add(event.timestamp)
            fun time(timestamp: Long) = if (timestamp == 0L) "" else (timestamp - current.started) / 1e6
            fun vector(values: FloatArray?) = values?.joinToString(",") ?: ",,"
            current.writer.append(
                "${time(event.timestamp)},${vector(accel)},${vector(gyro)}," +
                    "${gravity?.joinToString(",") ?: ",,"},${time(accelTime)},${time(gyroTime)}," +
                    "${if (isAccel) "accel" else "gyro"},${if (accelClipped) 1 else 0},${if (gyroClipped) 1 else 0}\n"
            )
            current.rows++
            if (current.rows % 200 == 0L) current.writer.flush()
        } catch (e: Exception) {
            recording = null
            runCatching { current.writer.close() }
            error = "Recording interrupted: ${e.message}"
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    private fun clipped(values: FloatArray?, sensor: Sensor?): Boolean =
        values != null && sensor != null && values.any { abs(it) >= 0.95f * sensor.maximumRange }

    fun status(): Map<String, Any?> = mapOf(
        "listening" to listening,
        "sampleHz" to (recording?.accelRate ?: accelRate).hz,
        "gyroHz" to (recording?.gyroRate ?: gyroRate).hz,
        "maxRangeG" to acceleration?.maximumRange?.div(SensorManager.GRAVITY_EARTH),
        "gyroMaxRangeRadS" to gyroscope?.maximumRange,
        "recording" to (recording != null),
        "elapsedSec" to (recording?.let { (SystemClock.elapsedRealtimeNanos() - it.started) / 1_000_000_000L } ?: 0L),
        "rows" to (recording?.rows ?: 0L),
        "clipCount" to clipCount,
        "lastSaved" to lastSaved,
        "savedCount" to (directory.listFiles()?.count { it.extension == "csv" } ?: 0),
        "error" to error
    )

    private class Rate {
        private var first = 0L
        private var last = 0L
        private var count = 0L
        fun reset() { first = 0; last = 0; count = 0 }
        fun add(timestamp: Long) {
            if (count == 0L) first = timestamp
            last = timestamp
            count++
        }
        val hz: Double get() = if (last > first) (count - 1) * 1e9 / (last - first) else 0.0
    }

    private class Recording(
        val name: String, val label: String, val wrist: String, val started: Long,
        val file: File, val writer: BufferedWriter
    ) {
        val accelRate = Rate()
        val gyroRate = Rate()
        var rows = 0L
    }
}
