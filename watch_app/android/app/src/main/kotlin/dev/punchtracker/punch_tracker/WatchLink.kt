package dev.punchtracker.punch_tracker

import android.content.Context
import android.os.BatteryManager
import android.os.ParcelFileDescriptor
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.wearable.Asset
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.MessageClient
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/** Data Layer work stays off the sensor handler and the UI thread. */
class WatchLink(
    private val context: Context,
    private val onStatusRequested: (String) -> Unit,
    private val onConfigReceived: (String) -> Unit
) : MessageClient.OnMessageReceivedListener {
    private val executor = Executors.newSingleThreadExecutor()
    private val punchExecutor = Executors.newSingleThreadExecutor()
    private val calibrationExecutor = Executors.newSingleThreadExecutor()
    private val discoveringCalibrationTarget = AtomicBoolean(false)
    @Volatile private var phoneIds: List<String> = emptyList()
    private val messages = Wearable.getMessageClient(context)
    private val capabilities = Wearable.getCapabilityClient(context)
    private val data = Wearable.getDataClient(context)
    @Volatile var phoneNames: List<String> = emptyList()
        private set
    @Volatile var transferStatus = ""
        private set

    fun open() {
        messages.addListener(this)
    }

    fun close() {
        messages.removeListener(this)
        executor.shutdown()
        punchExecutor.shutdown()
        calibrationExecutor.shutdown()
    }

    private fun phones(): List<com.google.android.gms.wearable.Node> {
        val advertised = Tasks.await(
            capabilities.getCapability("punch_tracker_phone", CapabilityClient.FILTER_REACHABLE),
            8, TimeUnit.SECONDS
        ).nodes
        return if (advertised.isNotEmpty()) advertised.toList() else
            Tasks.await(Wearable.getNodeClient(context).connectedNodes, 8, TimeUnit.SECONDS)
    }

    fun report(snapshot: Map<String, Any?>, replyTo: String? = null) {
        if (executor.isShutdown) return
        activeSnapshot = snapshot
        executor.execute {
            try {
                val nodes = phones()
                phoneNames = nodes.map { it.displayName }
                phoneIds = nodes.map { it.id }
                val payload = statusPayload(context, snapshot, true)
                val targets = replyTo?.let { listOf(it) } ?: nodes.map { it.id }
                for (node in targets) messages.sendMessage(node, "/status", payload)
                if (!punchExecutor.isShutdown) punchExecutor.execute { flushPunches(phoneIds) }
            } catch (_: Exception) {
                phoneNames = emptyList()
                phoneIds = emptyList()
            }
        }
    }

    /** Send prompts immediately without waiting for the recording transfer queue. */
    fun publishCalibration(payload: String) {
        val update = JSONObject(payload)
        require(update.optInt("v") == 1)
        latestCalibration = update
        publishLive("/calibration/status", payload)
    }

    fun publishPractice(payload: String) {
        val update = JSONObject(payload)
        require(update.optInt("v") == 1)
        latestPractice = update
        publishLive("/practice/status", payload)
    }

    private fun publishLive(path: String, payload: String) {
        val targets = phoneIds
        if (targets.isNotEmpty()) {
            for (node in targets) messages.sendMessage(node, path, payload.toByteArray(Charsets.UTF_8))
        } else if (!calibrationExecutor.isShutdown && discoveringCalibrationTarget.compareAndSet(false, true)) {
            calibrationExecutor.execute {
                try {
                    val nodes = phones()
                    phoneIds = nodes.map { it.id }
                    phoneNames = nodes.map { it.displayName }
                    latestCalibration?.toString()?.toByteArray(Charsets.UTF_8)?.let { latest ->
                        for (node in phoneIds) messages.sendMessage(node, "/calibration/status", latest)
                    }
                    latestPractice?.toString()?.toByteArray(Charsets.UTF_8)?.let { latest ->
                        for (node in phoneIds) messages.sendMessage(node, "/practice/status", latest)
                    }
                } catch (_: Exception) {
                    // The periodic status report also includes the latest stage.
                } finally {
                    discoveringCalibrationTarget.set(false)
                }
            }
        }
    }

    /** Data items are durable and synchronize once connectivity returns. */
    fun publishRecordings() {
        if (executor.isShutdown) return
        executor.execute {
            var count = 0
            try {
                val directory = File(context.filesDir, "recordings")
                for (csv in directory.listFiles().orEmpty().filter { it.extension == "csv" }) {
                    val metadata = File(directory, "${csv.nameWithoutExtension}.json")
                    if (!metadata.isFile) continue
                    val marker = File(directory, "${csv.nameWithoutExtension}.published")
                    if (marker.exists()) continue
                    ParcelFileDescriptor.open(csv, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
                        val request = PutDataMapRequest.create("/debug/recording/${csv.nameWithoutExtension}")
                        request.dataMap.putString("metadata", metadata.readText())
                        request.dataMap.putAsset("csv", Asset.createFromFd(fd))
                        Tasks.await(data.putDataItem(request.asPutDataRequest().setUrgent()), 30, TimeUnit.SECONDS)
                    }
                    marker.writeText("1")
                    count++
                }
                transferStatus = if (count == 0) "Recordings queued" else "$count queued for phone"
            } catch (e: Exception) {
                transferStatus = "Transfer pending: ${e.cause?.message ?: e.message}"
            }
        }
    }

    private val outbox = File(context.filesDir, "punch_outbox")

    private fun punchKey(json: JSONObject): String {
        val key = "${json.getString("sessionId")}:${json.getLong("tWatchMs")}"
        return MessageDigest.getInstance("SHA-256").digest(key.toByteArray())
            .joinToString("") { "%02x".format(it) }
    }

    fun queuePunch(payload: String, complete: (Exception?) -> Unit) {
        if (punchExecutor.isShutdown) {
            complete(IllegalStateException("Punch link closed"))
            return
        }
        punchExecutor.execute {
            runCatching {
                val json = JSONObject(payload)
                check(json.optInt("v") == 1)
                check(outbox.isDirectory || outbox.mkdirs())
                val key = punchKey(json)
                val partial = File(outbox, "$key.partial")
                partial.writeText(payload)
                check(partial.renameTo(File(outbox, "$key.json")))
            }.onSuccess {
                complete(null)
                for (node in phoneIds) messages.sendMessage(node, "/punch", payload.toByteArray())
            }.onFailure {
                transferStatus = "Punch sync pending: ${it.message}"
                complete(it as? Exception ?: IllegalStateException(it))
            }
        }
    }

    private fun flushPunches(nodes: List<String>) {
        if (nodes.isEmpty()) return
        for (file in outbox.listFiles().orEmpty().filter { it.extension == "json" }.sortedBy { it.lastModified() }.take(32)) {
            val bytes = file.readBytes()
            for (node in nodes) messages.sendMessage(node, "/punch", bytes)
        }
    }

    companion object {
        @Volatile var activeSnapshot: Map<String, Any?>? = null
        @Volatile private var latestCalibration: JSONObject? = null
        @Volatile private var latestPractice: JSONObject? = null

        fun statusPayload(context: Context, snapshot: Map<String, Any?>, awake: Boolean): ByteArray {
            val battery = context.getSystemService(Context.BATTERY_SERVICE) as BatteryManager
            return JSONObject(snapshot)
                .put("v", 1)
                .put("inGuard", snapshot["inGuard"] ?: JSONObject.NULL)
                .put("battery", battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY))
                .put("detectorReady", snapshot["detectorReady"] ?: false)
                .put("watchAppAwake", awake)
                .put("calibration", latestCalibration ?: JSONObject.NULL)
                .put("practice", latestPractice ?: JSONObject.NULL)
                .toString().toByteArray(Charsets.UTF_8)
        }
    }

    override fun onMessageReceived(event: MessageEvent) {
        val body = runCatching { JSONObject(String(event.data, Charsets.UTF_8)) }.getOrNull() ?: return
        if (body.optInt("v") != 1) return
        when (event.path) {
            "/config/update" -> onConfigReceived(body.toString())
            "/punch/ack" -> punchExecutor.execute {
                runCatching { File(outbox, "${punchKey(body)}.json").delete() }
            }
            "/debug/request-recordings" -> {
                // Re-publish existing data items on an explicit request, e.g. after phone reinstall.
                executor.execute {
                    File(context.filesDir, "recordings").listFiles().orEmpty()
                        .filter { it.extension == "published" }.forEach { it.delete() }
                }
                publishRecordings()
                onStatusRequested(event.sourceNodeId)
            }
        }
    }
}
