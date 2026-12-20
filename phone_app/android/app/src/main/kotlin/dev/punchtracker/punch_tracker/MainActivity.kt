package dev.punchtracker.punch_tracker

import android.net.Uri
import android.view.WindowManager
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.DataClient
import com.google.android.gms.wearable.DataMapItem
import com.google.android.gms.wearable.MessageClient
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.Wearable
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class MainActivity : FlutterActivity(), MessageClient.OnMessageReceivedListener {
    private val executor = Executors.newSingleThreadExecutor()
    private val storage = Executors.newSingleThreadExecutor()
    private lateinit var channel: MethodChannel
    private val messages by lazy { Wearable.getMessageClient(this) }
    private val data by lazy { Wearable.getDataClient(this) }
    private val capabilities by lazy { Wearable.getCapabilityClient(this) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "punch_tracker/wear")
        messages.addListener(this)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "nodes" -> perform(result) {
                    val advertised = Tasks.await(capabilities.getCapability("punch_tracker_watch",
                        CapabilityClient.FILTER_REACHABLE), 8, TimeUnit.SECONDS).nodes
                    val nodes = if (advertised.isNotEmpty()) advertised.toList() else
                        Tasks.await(Wearable.getNodeClient(this).connectedNodes, 8, TimeUnit.SECONDS)
                    nodes.map { mapOf("id" to it.id, "name" to it.displayName) }
                }
                "send" -> {
                    val node = call.argument<String>("node")!!
                    val path = call.argument<String>("path")!!
                    val payload = call.argument<String>("payload")!!
                    perform(result) {
                        Tasks.await(messages.sendMessage(node, path, payload.toByteArray(Charsets.UTF_8)),
                            10, TimeUnit.SECONDS)
                    }
                }
                "recordings" -> perform(result) { receiveRecordings() }
                "storePunch" -> {
                    val node = call.argument<String>("node")!!
                    val payload = call.argument<String>("payload")!!
                    perform(result, storage) { storePunch(node, payload) }
                }
                "keepScreenOn" -> {
                    if (call.argument<Boolean>("enabled") == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    result.success(null)
                }
                "history" -> perform(result, storage) { loadHistory() }
                "addManual" -> perform(result, storage) { addManual() }
                "undoManual" -> {
                    val id = call.argument<String>("id")!!
                    perform(result, storage) { undoManual(id) }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun perform(result: MethodChannel.Result, worker: ExecutorService = executor, action: () -> Any?) {
        worker.execute {
            try {
                val value = action()
                runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                runOnUiThread { result.error("WEAR_LINK", e.cause?.message ?: e.message, null) }
            }
        }
    }

    override fun onMessageReceived(event: MessageEvent) {
        runOnUiThread {
            if (::channel.isInitialized) channel.invokeMethod("message", mapOf(
                "node" to event.sourceNodeId,
                "path" to event.path,
                "payload" to String(event.data, Charsets.UTF_8)
            ))
        }
    }

    private fun storePunch(node: String, payload: String): Boolean {
        val json = JSONObject(payload)
        check(json.optInt("v") == 1)
        val key = "$node:${json.getString("sessionId")}:${json.getLong("tWatchMs")}"
        val digest = MessageDigest.getInstance("SHA-256").digest(key.toByteArray())
            .joinToString("") { "%02x".format(it) }
        val directory = File(filesDir, "punch_events")
        check(directory.isDirectory || directory.mkdirs())
        val file = File(directory, "$digest.json")
        if (file.exists()) return false
        val partial = File(directory, "$digest.partial")
        partial.writeText(json.put("sourceId", node).put("receivedAtMs", System.currentTimeMillis()).toString())
        check(partial.renameTo(file))
        return true
    }

    private fun loadHistory(): List<Map<String, Any>> =
        listOf("punch_events", "manual_punches").flatMap { folder ->
            File(filesDir, folder).listFiles().orEmpty()
                .filter { it.extension == "json" }.mapNotNull { file ->
                    runCatching {
                        mapOf("payload" to file.readText(), "savedAtMs" to file.lastModified())
                    }.getOrNull()
                }
        }

    private fun addManual(): Map<String, Any> {
        val directory = File(filesDir, "manual_punches")
        check(directory.isDirectory || directory.mkdirs())
        val id = UUID.randomUUID().toString()
        val now = System.currentTimeMillis()
        val json = JSONObject().put("v", 1).put("manual", true)
            .put("id", id).put("occurredAtMs", now)
        val file = File(directory, "$id.json")
        val partial = File(directory, "$id.partial")
        partial.writeText(json.toString())
        check(partial.renameTo(file))
        return mapOf("payload" to json.toString(), "savedAtMs" to now)
    }

    private fun undoManual(id: String): Boolean {
        require(id.matches(Regex("[0-9a-f-]{36}")))
        return File(filesDir, "manual_punches/$id.json").delete()
    }

    /** The Data Layer retains assets across disconnects. Save an independent local copy. */
    private fun receiveRecordings(): List<Map<String, String>> {
        val directory = File(filesDir, "recordings")
        check(directory.isDirectory || directory.mkdirs())
        val items = Tasks.await(data.getDataItems(Uri.parse("wear://*/debug/recording/"),
            DataClient.FILTER_PREFIX), 8, TimeUnit.SECONDS)
        try {
            for (item in items) {
                val map = DataMapItem.fromDataItem(item).dataMap
                val metadata = map.getString("metadata") ?: continue
                val info = runCatching { JSONObject(metadata) }.getOrNull() ?: continue
                if (info.optInt("v") != 1) continue
                val name = info.optString("csv")
                if (!name.matches(Regex("[a-zA-Z0-9_-]+\\.csv"))) continue
                val source = item.uri.host?.replace(Regex("[^A-Za-z0-9_-]"), "_") ?: continue
                val sourceDirectory = File(directory, source)
                check(sourceDirectory.isDirectory || sourceDirectory.mkdirs())
                val csv = File(sourceDirectory, name)
                val json = File(sourceDirectory, "${csv.nameWithoutExtension}.json")
                if (csv.exists() && json.exists()) continue
                val asset = map.getAsset("csv") ?: continue
                val partial = File(sourceDirectory, "$name.partial")
                try {
                    val response = Tasks.await(data.getFdForAsset(asset), 12, TimeUnit.SECONDS)
                    response.inputStream?.use { input ->
                        partial.outputStream().use { output -> input.copyTo(output) }
                    } ?: continue
                    check(partial.renameTo(csv)) { "Could not save recording" }
                    json.writeText(metadata)
                } catch (_: Exception) {
                    partial.delete() // Will retry on the next sync.
                }
            }
        } finally {
            items.release()
        }
        return directory.walkTopDown().filter { it.isFile && it.extension == "json" }.mapNotNull { json ->
            val csv = File(json.parentFile, "${json.nameWithoutExtension}.csv")
            if (csv.isFile) mapOf("path" to csv.absolutePath, "metadata" to json.readText(),
                "metadataPath" to json.absolutePath) else null
        }.sortedByDescending { it["path"] }.toList()
    }

    override fun onDestroy() {
        messages.removeListener(this)
        executor.shutdown()
        storage.shutdown()
        super.onDestroy()
    }
}
