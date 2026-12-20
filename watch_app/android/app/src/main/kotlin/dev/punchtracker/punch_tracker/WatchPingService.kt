package dev.punchtracker.punch_tracker

import android.hardware.Sensor
import android.hardware.SensorManager
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.Wearable
import com.google.android.gms.wearable.WearableListenerService
import org.json.JSONObject
import java.util.concurrent.TimeUnit

/** Respond to a phone connection check without starting motion capture. */
class WatchPingService : WearableListenerService() {
    override fun onMessageReceived(event: MessageEvent) {
        if (event.path != "/debug/ping") return
        val json = runCatching { JSONObject(String(event.data, Charsets.UTF_8)) }.getOrNull() ?: return
        if (json.optInt("v") != 1) return
        val active = WatchLink.activeSnapshot
        val manager = getSystemService(SENSOR_SERVICE) as SensorManager
        val preferences = getSharedPreferences("detection", MODE_PRIVATE)
        val wrists = listOf("left", "right").filter { preferences.contains("guard_$it") }
        val snapshot = active ?: mapOf(
            "detectorReady" to wrists.isNotEmpty(),
            "calibratedWrists" to wrists,
            "listening" to false,
            "recording" to false,
            "sampleHz" to 0,
            "gyroHz" to 0,
            "maxRangeG" to manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.maximumRange?.div(SensorManager.GRAVITY_EARTH),
            "gyroMaxRangeRadS" to manager.getDefaultSensor(Sensor.TYPE_GYROSCOPE)?.maximumRange
        )
        runCatching {
            Tasks.await(Wearable.getMessageClient(this).sendMessage(
                event.sourceNodeId, "/status", WatchLink.statusPayload(this, snapshot, active != null)
            ), 8, TimeUnit.SECONDS)
        }
    }
}
