package dev.punchtracker.punch_tracker

import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.EventChannel
import org.json.JSONObject
import java.io.File

class MainActivity : FlutterActivity() {
    private val worker = HandlerThread("punch-sensors").apply { start() }
    private val handler = Handler(worker.looper)
    private lateinit var recorder: SensorRecorder
    private var debugOpen = false
    private lateinit var link: WatchLink
    private lateinit var detectionChannel: MethodChannel
    private val preferences by lazy { getSharedPreferences("detection", MODE_PRIVATE) }
    @Volatile private var sampleSink: EventChannel.EventSink? = null
    private val pendingSamples = ArrayList<DoubleArray>(6)
    @Volatile private var inGuard = false
    @Volatile private var detecting = false

    private fun calibratedWrists() = listOf("left", "right").filter {
        preferences.contains("guard_$it")
    }

    private fun snapshot(): Map<String, Any?> = recorder.status() + mapOf(
        "inGuard" to inGuard,
        "detecting" to detecting,
        "detectorReady" to calibratedWrists().isNotEmpty(),
        "calibratedWrists" to calibratedWrists()
    )
    private val ui = Handler(Looper.getMainLooper())
    private val report = object : Runnable {
        override fun run() {
            if (::link.isInitialized) handler.post { link.report(snapshot()) }
            ui.postDelayed(this, 3000)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        recorder = SensorRecorder(this, handler)
        link = WatchLink(this,
            onStatusRequested = { node -> handler.post { link.report(snapshot(), node) } },
            onConfigReceived = { config ->
                preferences.edit().putString("config", config).apply()
                runOnUiThread { detectionChannel.invokeMethod("config", config) }
            }
        )
        detectionChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "punch_tracker/detection")
        detectionChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "load" -> result.success(mapOf(
                    "left" to preferences.getString("guard_left", null),
                    "right" to preferences.getString("guard_right", null),
                    "config" to preferences.getString("config", null)
                ))
                "saveCalibration" -> {
                    val json = call.argument<String>("json")!!
                    val wrist = JSONObject(json).getString("wrist")
                    if (wrist !in listOf("left", "right")) {
                        result.error("CALIBRATION", "Invalid wrist", null)
                    } else {
                        val directory = File(filesDir, "calibrations")
                        try {
                            check(directory.isDirectory || directory.mkdirs())
                            File(directory, "$wrist.json").writeText(json)
                            preferences.edit().putString("guard_$wrist", json).apply()
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("CALIBRATION", e.message, null)
                        }
                    }
                }
                "saveConfig" -> {
                    preferences.edit().putString("config", call.argument<String>("json")).apply()
                    result.success(null)
                }
                "state" -> {
                    detecting = call.argument<Boolean>("detecting") ?: false
                    inGuard = call.argument<Boolean>("inGuard") ?: false
                    result.success(null)
                }
                "calibrationState" -> {
                    try {
                        link.publishCalibration(call.argument<String>("json")!!)
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("CALIBRATION_SYNC", e.message, null)
                    }
                }
                "practiceState" -> {
                    try {
                        link.publishPractice(call.argument<String>("json")!!)
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("PRACTICE_SYNC", e.message, null)
                    }
                }
                "punch" -> {
                    link.queuePunch(call.argument<String>("json")!!) { error ->
                        runOnUiThread {
                            if (error == null) result.success(null)
                            else result.error("PUNCH", error.message, null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "punch_tracker/samples")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    sampleSink = events
                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    handler.post {
                        pendingSamples.clear()
                        recorder.sampleListener = { sample ->
                            pendingSamples.add(sample)
                            if (pendingSamples.size >= 6) {
                                val batch = pendingSamples.toList()
                                pendingSamples.clear()
                                val sink = sampleSink
                                runOnUiThread { if (sampleSink === sink) sink?.success(batch) }
                            }
                        }
                        recorder.open()
                        if (recorder.status()["listening"] != true) {
                            runOnUiThread { events.error("SENSORS", "Could not open both sensors", null) }
                        }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    sampleSink = null
                    detecting = false
                    inGuard = false
                    if (!debugOpen) window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    handler.post {
                        recorder.sampleListener = null
                        pendingSamples.clear()
                        if (!debugOpen) recorder.close()
                    }
                }
            })
        link.open()
        link.publishRecordings()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "punch_tracker/watch_link")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(mapOf("phones" to link.phoneNames, "transfer" to link.transferStatus))
                    "send" -> { link.publishRecordings(); result.success(null) }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "punch_tracker/recorder")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "open" -> {
                        debugOpen = true
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        perform(result) { recorder.open(); recorder.status() }
                    }
                    "close" -> {
                        debugOpen = false
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        perform(result) { recorder.close(); link.publishRecordings(); null }
                    }
                    "status" -> perform(result) { recorder.status() + ("transfer" to link.transferStatus) }
                    "start" -> {
                        val label = call.argument<String>("label").orEmpty()
                        val wrist = call.argument<String>("wrist").orEmpty()
                        perform(result) { recorder.start(label, wrist); recorder.status() }
                    }
                    "stop" -> perform(result) { recorder.stop(); link.publishRecordings(); recorder.status() }
                    else -> result.notImplemented()
                }
            }
    }

    private fun perform(result: MethodChannel.Result, action: () -> Any?) {
        handler.post {
            try {
                val value = action()
                runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                runOnUiThread { result.error("RECORDER", e.message ?: e.toString(), null) }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        ui.removeCallbacks(report)
        ui.post(report)
        if ((debugOpen || sampleSink != null) && ::recorder.isInitialized) handler.post { recorder.open() }
    }

    override fun onPause() {
        ui.removeCallbacks(report)
        if (::recorder.isInitialized) handler.post { pendingSamples.clear(); recorder.close(); WatchLink.activeSnapshot = null; link.publishRecordings() }
        super.onPause()
    }

    override fun onDestroy() {
        ui.removeCallbacks(report)
        if (::recorder.isInitialized) handler.post { recorder.close(); WatchLink.activeSnapshot = null; link.close() }
        worker.quitSafely()
        super.onDestroy()
    }
}
