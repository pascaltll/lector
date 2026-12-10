package dev.boox.biblio.data

import android.app.DownloadManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Environment

data class DlState(val id: Long, val progress: Int = 0, val done: Boolean = false, val error: String? = null)

class Downloader(private val ctx: Context) {
    private val dm = ctx.getSystemService(DownloadManager::class.java)

    companion object {
        const val FOLDER = "Libros"
    }

    fun enqueue(book: Book, d: Download): Long {
        val ext = when (d.label) {
            "ARCHIVO" -> d.url.substringBefore('?').substringAfterLast('.', "bin").take(5)
            else -> d.label.lowercase()
        }
        val base = if (d.fileName != null) "${book.title} - ${d.fileName.substringBeforeLast('.')}"
            else listOf(book.title, book.authors).filter { it.isNotBlank() }.joinToString(" - ")
        val name = base.replace(Regex("[\\\\/:*?\"<>|\\n\\r]"), " ").replace(Regex("\\s+"), " ").trim().take(120)
        val req = DownloadManager.Request(Uri.parse(d.url))
            .setTitle(book.title)
            .setDescription(d.label)
            .addRequestHeader("User-Agent", Http.UA)
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
            .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, "$FOLDER/$name.$ext")
        (d.mime?.substringBefore(';')?.takeIf { it.isNotBlank() } ?: mimeFor(d.label))?.let { req.setMimeType(it) }
        return dm.enqueue(req)
    }

    fun query(id: Long): DlState? {
        dm.query(DownloadManager.Query().setFilterById(id)).use { c ->
            if (!c.moveToFirst()) return null
            val status = c.getInt(c.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
            val total = c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
            val sofar = c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
            val pct = if (total > 0) (sofar * 100 / total).toInt() else 0
            return when (status) {
                DownloadManager.STATUS_SUCCESSFUL -> DlState(id, 100, done = true)
                DownloadManager.STATUS_FAILED -> DlState(
                    id, pct,
                    error = "Falló (código ${c.getInt(c.getColumnIndexOrThrow(DownloadManager.COLUMN_REASON))})",
                )
                else -> DlState(id, pct)
            }
        }
    }

    /** Abre el archivo con el lector del sistema. Devuelve un mensaje de error o null. */
    fun open(id: Long): String? {
        val uri = dm.getUriForDownloadedFile(id) ?: return "Archivo no encontrado"
        val mime = dm.getMimeTypeForDownloadedFile(id) ?: "*/*"
        val i = Intent(Intent.ACTION_VIEW).setDataAndType(uri, mime)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        return try { ctx.startActivity(i); null } catch (e: ActivityNotFoundException) {
            "No hay ninguna app para abrir este formato"
        }
    }
}
