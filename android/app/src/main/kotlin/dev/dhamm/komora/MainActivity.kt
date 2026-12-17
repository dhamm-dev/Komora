package dev.dhamm.komora

import android.content.Intent
import android.net.Uri
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.StatFs
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import android.Manifest
import android.content.pm.PackageManager
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.ExistingWorkPolicy
import androidx.work.WorkManager
import java.util.concurrent.TimeUnit

class MainActivity : FlutterActivity() {
    private var notificationPermissionResult: MethodChannel.Result? = null
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.hasExtra("komora_comic_id")) {
            flutterEngine?.let { MethodChannel(it.dartExecutor.binaryMessenger, "dev.dhamm.komora/updates").invokeMethod("notificationOpened", null) }
        }
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 501) {
            notificationPermissionResult?.success(null)
            notificationPermissionResult = null
        }
    }
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.dhamm.komora/updates")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "version" -> result.success(packageManager.getPackageInfo(packageName, 0).versionName)
                    "pendingComic" -> {
                        val id = intent?.getStringExtra("komora_comic_id")
                        intent?.removeExtra("komora_comic_id")
                        result.success(id)
                    }
                    "path" -> result.success(File(cacheDir, "komora-update.apk").absolutePath)
                    "freeBytes" -> result.success(StatFs(filesDir.absolutePath).availableBytes)
                    "syncFavorites" -> {
                        val prefs = getSharedPreferences("komora_notifications", MODE_PRIVATE)
                        synchronized(ChapterWorker.syncLock) {
                            val json = call.argument<String>("favorites") ?: "[]"
                            val favorites = org.json.JSONArray(json)
                            val ids = (0 until favorites.length()).mapNotNull { favorites.optJSONObject(it)?.optString("id") }.toSet()
                            val known = try { org.json.JSONObject(prefs.getString("known", "{}") ?: "{}") } catch (_: Exception) { org.json.JSONObject() }
                            val obsolete = known.keys().asSequence().filter { it !in ids }.toList()
                            obsolete.forEach { known.remove(it) }
                            prefs.edit().putString("favorites", json).putString("known", known.toString()).commit()
                        }
                        val constraints = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()
                        val request = PeriodicWorkRequestBuilder<ChapterWorker>(1, TimeUnit.HOURS)
                            .setConstraints(constraints).build()
                        WorkManager.getInstance(this).enqueueUniquePeriodicWork("komora_chapter_updates", ExistingPeriodicWorkPolicy.KEEP, request)
                        val initial = OneTimeWorkRequestBuilder<ChapterWorker>().setConstraints(constraints).build()
                        WorkManager.getInstance(this).enqueueUniqueWork("komora_chapter_initial", ExistingWorkPolicy.KEEP, initial)
                        result.success(null)
                    }
                    "notificationPermission" -> {
                        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            if (notificationPermissionResult != null) {
                                result.error("permission_pending", "Permintaan izin sedang berlangsung", null)
                            } else {
                                notificationPermissionResult = result
                                ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 501)
                            }
                        } else {
                            result.success(null)
                        }
                    }
                    "notificationsEnabled" -> result.success(NotificationManagerCompat.from(this).areNotificationsEnabled())
                    "notificationEvents" -> result.success(getSharedPreferences("komora_notifications", MODE_PRIVATE).getString("events", "[]"))
                    "clearNotificationEvents" -> {
                        synchronized(ChapterWorker.syncLock) { getSharedPreferences("komora_notifications", MODE_PRIVATE).edit().remove("events").commit() }
                        result.success(null)
                    }
                    "notificationSettings" -> {
                        val settings = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                        } else {
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                        }
                        startActivity(settings)
                        result.success(null)
                    }
                    "network" -> {
                        val manager = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
                        val capabilities = manager.getNetworkCapabilities(manager.activeNetwork)
                        result.success(when {
                            capabilities == null || !capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) -> "none"
                            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
                            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobile"
                            else -> "other"
                        })
                    }
                    "install" -> {
                        val file = File(cacheDir, "komora-update.apk")
                        if (!file.isFile) {
                            result.error("missing", "File pembaruan tidak ditemukan", null)
                        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                            result.success(false)
                        } else {
                            try {
                                val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
                                startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
                                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("install", e.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
