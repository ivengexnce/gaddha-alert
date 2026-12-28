package com.example.gaddha_alert_app

import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "in.gaddhaalert.app/bg_monitor"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val zonesJson = call.argument<String>("zonesJson") ?: "[]"
                        val intent = Intent(this, HazardMonitorService::class.java).apply {
                            action = HazardMonitorService.ACTION_START
                            putExtra(HazardMonitorService.EXTRA_ZONES_JSON, zonesJson)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(true)
                    }
                    "updateZones" -> {
                        val zonesJson = call.argument<String>("zonesJson") ?: "[]"
                        val intent = Intent(this, HazardMonitorService::class.java).apply {
                            action = HazardMonitorService.ACTION_UPDATE_ZONES
                            putExtra(HazardMonitorService.EXTRA_ZONES_JSON, zonesJson)
                        }
                        startService(intent)
                        result.success(true)
                    }
                    "stop" -> {
                        val intent = Intent(this, HazardMonitorService::class.java).apply {
                            action = HazardMonitorService.ACTION_STOP
                        }
                        startService(intent)
                        result.success(true)
                    }
                    "isRunning" -> result.success(HazardMonitorService.isRunning)
                    else -> result.notImplemented()
                }
            }
    }
}
