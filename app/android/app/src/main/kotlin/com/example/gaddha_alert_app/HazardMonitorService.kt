package com.example.gaddha_alert_app

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.media.RingtoneManager
import android.os.Build
import android.os.IBinder
import android.speech.tts.TextToSpeech
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import java.util.Locale
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Android Foreground Location Service that continues warning riders/drivers
 * ("Pothole zone ahead. Slow down.") via voice + heads-up notification even when
 * Google Maps is in the foreground or the screen is off.
 *
 * Uses strictly the phone's own GPS + cached pothole zones (never reads Google Maps).
 */
class HazardMonitorService : Service(), LocationListener, TextToSpeech.OnInitListener {

    companion object {
        const val ACTION_START = "in.gaddhaalert.app.START_MONITOR"
        const val ACTION_STOP = "in.gaddhaalert.app.STOP_MONITOR"
        const val ACTION_UPDATE_ZONES = "in.gaddhaalert.app.UPDATE_ZONES"
        const val EXTRA_ZONES_JSON = "zones_json"

        private const val MONITOR_CHANNEL_ID = "gaddha_monitor_bg"
        private const val ALERT_CHANNEL_ID = "gaddha_hazard_alert"
        private const val MONITOR_NOTIF_ID = 4101
        private const val ALERT_NOTIF_ID = 4102
        private const val COOLDOWN_MS = 20_000L
        private const val PREFS_NAME = "gaddha_monitor_prefs"
        private const val PREFS_ZONES_KEY = "zones_json"

        @Volatile
        var isRunning: Boolean = false
            private set

        @Volatile
        private var cachedZones: List<HazardZone> = emptyList()
    }

    private data class HazardZone(val id: String, val lat: Double, val lon: Double, val label: String)

    private var locationManager: LocationManager? = null
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private val lastAlertAt = mutableMapOf<String, Long>()

    override fun onCreate() {
        super.onCreate()
        createChannels()
        tts = TextToSpeech(this, this)
        locationManager = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        if (cachedZones.isEmpty()) {
            loadZonesFromDisk()
        }
    }

    override fun onInit(status: Int) {
        ttsReady = status == TextToSpeech.SUCCESS
        if (ttsReady) {
            tts?.language = Locale.ENGLISH
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopMonitoring()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_UPDATE_ZONES -> {
                intent.getStringExtra(EXTRA_ZONES_JSON)?.let { saveAndParseZones(it) }
                return START_NOT_STICKY
            }
            else -> {
                intent?.getStringExtra(EXTRA_ZONES_JSON)?.let { saveAndParseZones(it) }
                if (cachedZones.isEmpty()) {
                    loadZonesFromDisk()
                }
                // On Android 12+, starting a location foreground service after a background
                // restart can throw SecurityException or ForegroundServiceStartNotAllowedException.
                try {
                    startForeground(MONITOR_NOTIF_ID, buildMonitorNotification())
                } catch (_: Exception) {
                    isRunning = false
                    stopSelf()
                    return START_NOT_STICKY
                }
                startLocationUpdates()
                isRunning = true
            }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        stopMonitoring()
        tts?.shutdown()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun saveAndParseZones(raw: String) {
        if (parseZones(raw)) {
            getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putString(PREFS_ZONES_KEY, raw)
                .apply()
        }
    }

    private fun loadZonesFromDisk() {
        val raw = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(PREFS_ZONES_KEY, null) ?: return
        parseZones(raw)
    }

    private fun parseZones(raw: String): Boolean {
        return try {
            val arr = JSONArray(raw)
            val parsed = ArrayList<HazardZone>(arr.length())
            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)
                parsed.add(
                    HazardZone(
                        id = obj.getString("id"),
                        lat = obj.getDouble("lat"),
                        lon = obj.getDouble("lon"),
                        label = obj.optString("label", "Pothole zone"),
                    )
                )
            }
            cachedZones = parsed
            true
        } catch (_: Exception) {
            // Keep previous zones on malformed update
            false
        }
    }

    private fun startLocationUpdates() {
        val lm = locationManager ?: return
        val hasFine = ActivityCompat.checkSelfPermission(
            this, Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        if (!hasFine) return
        try {
            lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, 1500L, 3f, this)
        } catch (_: Exception) {
            // Ignore if GPS provider unavailable on emulator
        }
    }

    private fun stopMonitoring() {
        isRunning = false
        try {
            locationManager?.removeUpdates(this)
        } catch (_: Exception) {
        }
        stopForeground(STOP_FOREGROUND_REMOVE)
    }

    override fun onLocationChanged(location: Location) {
        val speedKmph = max(0.0, location.speed * 3.6)
        val thresholdM = warningDistanceM(speedKmph)
        val now = System.currentTimeMillis()
        val heading = if (location.hasBearing()) location.bearing.toDouble() else null

        for (zone in cachedZones) {
            val dist = haversineM(location.latitude, location.longitude, zone.lat, zone.lon)
            if (dist > thresholdM || dist < 1.0) continue
            if (heading != null && speedKmph > 5.0) {
                val brg = bearingDeg(location.latitude, location.longitude, zone.lat, zone.lon)
                if (angleDiffDeg(heading, brg) > 40.0) continue
            }
            val prev = lastAlertAt[zone.id] ?: 0L
            if (now - prev < COOLDOWN_MS) continue
            lastAlertAt[zone.id] = now
            fireHazardAlert(zone, dist.toInt())
            break
        }
    }

    private fun fireHazardAlert(zone: HazardZone, distM: Int) {
        val msg = "Pothole zone ahead. Slow down."
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val openIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val notif = NotificationCompat.Builder(this, ALERT_CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_dialog_alert)
            .setContentTitle("Caution · $distM m ahead")
            .setContentText("$msg (${zone.label})")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_NAVIGATION)
            .setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION))
            .setAutoCancel(true)
            .setContentIntent(openIntent)
            .build()
        try {
            nm.notify(ALERT_NOTIF_ID, notif)
        } catch (_: SecurityException) {
            // Notification permission revoked; voice warning still fires below
        }
        if (ttsReady) {
            tts?.speak(msg, TextToSpeech.QUEUE_FLUSH, null, "hazard_${zone.id}")
        }
    }

    private fun buildMonitorNotification(): Notification {
        val openIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return NotificationCompat.Builder(this, MONITOR_CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_menu_compass)
            .setContentTitle("Gaddha Alert active")
            .setContentText("Monitoring mapped potholes (works over Google Maps)")
            .setOngoing(true)
            .setContentIntent(openIntent)
            .build()
    }

    private fun createChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.createNotificationChannel(
            NotificationChannel(
                MONITOR_CHANNEL_ID,
                "Background Hazard Monitoring",
                NotificationManager.IMPORTANCE_LOW,
            )
        )
        nm.createNotificationChannel(
            NotificationChannel(
                ALERT_CHANNEL_ID,
                "Pothole Zone Alerts",
                NotificationManager.IMPORTANCE_HIGH,
            )
        )
    }

    private fun warningDistanceM(speedKmph: Double): Double {
        val v = max(speedKmph, 15.0) / 3.6
        val target = 20.0 / 3.6
        val brake = if (v > target) (v * v - target * target) / (2.0 * 4.0) else 0.0
        return max(35.0, v * 1.5 + brake + 15.0)
    }

    private fun haversineM(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        val r = 6371000.0
        val dLat = Math.toRadians(lat2 - lat1)
        val dLon = Math.toRadians(lon2 - lon1)
        val a = sin(dLat / 2) * sin(dLat / 2) +
            cos(Math.toRadians(lat1)) * cos(Math.toRadians(lat2)) *
            sin(dLon / 2) * sin(dLon / 2)
        return r * 2.0 * atan2(sqrt(a), sqrt(1.0 - a))
    }

    private fun bearingDeg(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        val p1 = Math.toRadians(lat1)
        val p2 = Math.toRadians(lat2)
        val dl = Math.toRadians(lon2 - lon1)
        val y = sin(dl) * cos(p2)
        val x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
        return (Math.toDegrees(atan2(y, x)) + 360.0) % 360.0
    }

    private fun angleDiffDeg(a: Double, b: Double): Double {
        val diff = (a - b + 540.0) % 360.0 - 180.0
        return abs(diff)
    }
}
