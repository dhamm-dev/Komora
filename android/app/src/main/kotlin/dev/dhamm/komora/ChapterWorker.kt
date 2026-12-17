package dev.dhamm.komora

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import org.jsoup.Jsoup
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

class ChapterWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result = withContext(Dispatchers.IO) {
        val prefs = applicationContext.getSharedPreferences("komora_notifications", Context.MODE_PRIVATE)
        val favorites = try { JSONArray(prefs.getString("favorites", "[]")) } catch (_: Exception) { return@withContext Result.failure() }
        val known = try { JSONObject(prefs.getString("known", "{}")) } catch (_: Exception) { JSONObject() }
        var failed = false
        for (i in 0 until favorites.length()) {
            val item = favorites.optJSONObject(i) ?: continue
            val id = item.optString("id")
            val title = item.optString("title", "Komik favorit")
            if (id.isBlank()) continue
            try {
                val chapters = latest(id)
                if (chapters.isEmpty()) continue
                val old = known.optJSONArray(id)
                if (old != null) {
                    val previous = (0 until old.length()).map { old.optString(it) }.toSet()
                    val fresh = chapters.firstOrNull { it.first !in previous }
                    if (fresh != null) notifyChapter(id, title, fresh.second)
                }
                known.put(id, JSONArray(chapters.map { it.first }))
                prefs.edit().putString("known", known.toString()).apply()
            } catch (_: Exception) { failed = true }
        }
        if (failed) Result.retry() else Result.success()
    }

    private fun latest(id: String): List<Pair<String, String>> {
        if (id.startsWith("komikindo:")) {
            val path = id.removePrefix("komikindo:")
            require(path.startsWith("/komik/") && !path.contains("..") && !path.startsWith("//"))
            val doc = Jsoup.connect("https://komikindo.sh$path").userAgent("Mozilla/5.0 Komora/1.0").timeout(20000).get()
            return doc.select(".lchx a").take(20).mapNotNull { a ->
                val uri = android.net.Uri.parse(a.absUrl("href"))
                if (uri.scheme != "https" || uri.host != "komikindo.sh") null else Pair(uri.path ?: return@mapNotNull null, a.text())
            }
        }
        require(Regex("^[a-zA-Z0-9-]+$").matches(id))
        val connection = URL("https://api.shinigami.io/v1/chapter/${URLEncoder.encode(id, "UTF-8")}/list?limit=20&sort_by=chapter_number&sort_order=desc").openConnection() as HttpURLConnection
        connection.connectTimeout = 15000; connection.readTimeout = 20000
        try {
            require(connection.responseCode == 200)
            val json = JSONObject(connection.inputStream.bufferedReader().use { it.readText() })
            val data = json.getJSONArray("data")
            return (0 until data.length()).mapNotNull { index ->
                val entry = data.optJSONObject(index) ?: return@mapNotNull null
                val chapterId = entry.optString("chapter_id")
                if (chapterId.isBlank()) null else Pair(chapterId, "Chapter ${entry.optString("chapter_number")}")
            }
        } finally { connection.disconnect() }
    }

    private fun notifyChapter(id: String, title: String, chapter: String) {
        val manager = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) manager.createNotificationChannel(NotificationChannel("chapter_updates", "Chapter baru", NotificationManager.IMPORTANCE_DEFAULT))
        val intent = Intent(applicationContext, MainActivity::class.java).putExtra("komora_comic_id", id).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val pending = PendingIntent.getActivity(applicationContext, id.hashCode(), intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val notification = NotificationCompat.Builder(applicationContext, "chapter_updates")
            .setSmallIcon(android.R.drawable.ic_dialog_info).setContentTitle(title).setContentText("$chapter sudah tersedia")
            .setAutoCancel(true).setContentIntent(pending).build()
        try { NotificationManagerCompat.from(applicationContext).notify(id.hashCode(), notification) } catch (_: SecurityException) { }
    }
}
