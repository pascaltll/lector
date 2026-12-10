package dev.boox.biblio.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.IOException
import java.net.URL
import java.net.URLEncoder
import java.util.concurrent.TimeUnit

object Http {
    const val UA = "Biblioteca-eink/0.1 (Android; Boox)"

    val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(40, TimeUnit.SECONDS)
        .build()

    suspend fun get(url: String, headers: Map<String, String> = emptyMap()): String = withContext(Dispatchers.IO) {
        val b = Request.Builder().url(url).header("User-Agent", UA)
        headers.forEach { (k, v) -> b.header(k, v) }
        client.newCall(b.build()).execute().use { r ->
            if (r.code == 403 && r.header("X-RateLimit-Remaining") == "0") {
                throw IOException("Límite de peticiones agotado (añade un token en Ajustes)")
            }
            if (!r.isSuccessful) throw IOException("HTTP ${r.code}")
            r.body?.string().orEmpty()
        }
    }

    fun enc(s: String): String = URLEncoder.encode(s, "UTF-8")

    fun resolve(base: String, href: String): String =
        try { URL(URL(base), href).toString() } catch (e: Exception) { href }
}
