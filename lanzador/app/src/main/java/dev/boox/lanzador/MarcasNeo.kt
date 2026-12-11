package dev.boox.lanzador

import android.content.Context
import android.net.Uri
import android.os.Environment
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Copia los subrayados y notas de NeoReader a koreader/biblioteca_neoreader_marcas.json,
 * de donde los recoge el plugin Biblioteca. Solo lee: NeoReader no se toca.
 *
 * {"ruta del libro": [{"id", "page" (desde 1), "text", "note", "color", "time" (ms),
 *                      "boxes": [{x, y, w, h}]}]}   (cajas en puntos de la página)
 * Un libro con la lista vacía es uno cuyos subrayados se borraron.
 */
object MarcasNeo {
    private const val BASE = "content://com.onyx.content.database.ContentProvider"

    fun guardar(context: Context) {
        try {
            val rutas = HashMap<String, String>()
            context.contentResolver.query(Uri.parse("$BASE/Metadata"), arrayOf("uuid", "nativeAbsolutePath"), null, null, null)?.use { c ->
                while (c.moveToNext()) {
                    val id = c.getString(0) ?: continue
                    val ruta = c.getString(1) ?: continue
                    if (!ruta.contains("/.ksync/")) rutas[id] = ruta
                }
            }
            val out = JSONObject()
            val columnas = arrayOf("idString", "uuid", "quote", "note", "pageNumber", "rectangles", "color", "status", "createdAt")
            val cursor = context.contentResolver.query(Uri.parse("$BASE/Annotation"), columnas, null, null, null) ?: return
            cursor.use { c ->
                while (c.moveToNext()) {
                    val ruta = rutas[c.getString(0) ?: continue] ?: continue
                    val lista = out.optJSONArray(ruta) ?: JSONArray().also { out.put(ruta, it) }
                    if (c.getInt(7) != 0) continue // borrado
                    lista.put(
                        JSONObject()
                            .put("id", c.getString(1) ?: continue)
                            .put("page", c.getInt(4) + 1)
                            .put("text", c.getString(2) ?: "")
                            .put("note", c.getString(3) ?: "")
                            .put("color", c.getInt(6))
                            .put("time", c.getLong(8))
                            .put("boxes", cajas(c.getString(5))),
                    )
                }
            }
            val dir = File(Environment.getExternalStorageDirectory(), "koreader")
            File(dir, "biblioteca_neoreader_marcas.json.tmp").apply {
                writeText(out.toString())
                renameTo(File(dir, "biblioteca_neoreader_marcas.json"))
            }
        } catch (e: Exception) {
            // Sin NeoReader o sin permiso: se queda la copia anterior.
        }
    }

    private fun cajas(texto: String?): JSONArray {
        val out = JSONArray()
        val rects = try { JSONArray(texto ?: "[]") } catch (e: Exception) { JSONArray() }
        for (i in 0 until rects.length()) {
            val r = rects.optJSONObject(i) ?: continue
            val x = r.optDouble("left")
            val y = r.optDouble("top")
            val w = r.optDouble("right") - x
            val h = r.optDouble("bottom") - y
            if (w > 0 && h > 0) out.put(JSONObject().put("x", x).put("y", y).put("w", w).put("h", h))
        }
        return out
    }
}
