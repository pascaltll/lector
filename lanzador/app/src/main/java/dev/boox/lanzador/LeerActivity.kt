package dev.boox.lanzador

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Environment
import android.os.StrictMode
import android.widget.Toast
import org.json.JSONObject
import java.io.File

/**
 * Abre un libro en el lector de Boox (NeoReader) y, al cerrarlo, apunta la página.
 *
 * KOReader solo sabe abrir enlaces, así que el plugin Biblioteca abre
 * biblioteca://leer?ruta=<ruta del archivo>. Esta actividad (invisible) abre
 * NeoReader encima de ella, en la misma tarea que KOReader. Cuando se cierra el
 * libro vuelve a esta actividad, que lee el progreso de NeoReader (su proveedor
 * de contenidos, el mismo que usa la biblioteca de Boox), lo guarda en
 * koreader/biblioteca_neoreader.json y se cierra: se vuelve a Biblioteca con
 * "Seguir leyendo" al día.
 */
class LeerActivity : Activity() {
    private var abierto = false
    private var tapado = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        StrictMode.setVmPolicy(StrictMode.VmPolicy.Builder().build()) // permitir file://
        if (intent?.data?.host == "progreso") { guardarProgreso(); finish(); return }
        if (intent?.data?.host == "salir") { // salir de Biblioteca: a la pantalla de inicio de la Boox
            startActivity(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            finish(); overridePendingTransition(0, 0); return
        }
        val archivo = intent?.data?.getQueryParameter("ruta")?.let { File(it) }
        if (archivo == null || !archivo.isFile) {
            Toast.makeText(this, "No se encuentra el archivo", Toast.LENGTH_LONG).show()
            finish(); return
        }
        val tipo = when (archivo.extension.lowercase()) {
            "pdf" -> "application/pdf"
            "epub" -> "application/epub+zip"
            "djvu" -> "image/vnd.djvu"
            "mobi" -> "application/x-mobipocket-ebook"
            "txt" -> "text/plain"
            "cbz" -> "application/vnd.comicbook+zip"
            else -> "*/*"
        }
        val ver = Intent(Intent.ACTION_VIEW).setDataAndType(Uri.fromFile(archivo), tipo)
        abierto = try {
            startActivity(Intent(ver).setClassName("com.onyx.kreader", "com.onyx.kreader.ui.ReaderHomeActivity"))
            true
        } catch (e: Exception) {
            try { startActivity(Intent.createChooser(ver, "Abrir con")); true } catch (e2: Exception) { false }
        }
        if (!abierto) {
            Toast.makeText(this, "No hay ningún lector para este archivo", Toast.LENGTH_LONG).show()
            finish()
        }
    }

    override fun onStop() { super.onStop(); tapado = true }

    override fun onResume() {
        super.onResume()
        if (abierto && tapado) { // se cerró el libro
            guardarProgreso()
            finish()
            overridePendingTransition(0, 0)
        }
    }

    /** {"ruta": {"p": página, "n": páginas, "t": último acceso en ms}} de los libros abiertos en NeoReader. */
    private fun guardarProgreso() {
        MarcasNeo.guardar(this)
        try {
            val out = JSONObject()
            contentResolver.query(
                Uri.parse("content://com.onyx.content.database.ContentProvider/Metadata"),
                arrayOf("nativeAbsolutePath", "progress", "lastAccess"), null, null, null,
            )?.use { c ->
                while (c.moveToNext()) {
                    val ruta = c.getString(0) ?: continue
                    if (ruta.contains("/.ksync/")) continue
                    val pn = (c.getString(1) ?: "").split("/")
                    val p = pn.getOrNull(0)?.trim()?.toIntOrNull() ?: continue
                    val n = pn.getOrNull(1)?.trim()?.toIntOrNull() ?: continue
                    out.put(ruta, JSONObject().put("p", p).put("n", n).put("t", c.getLong(2)))
                }
            }
            val dir = File(Environment.getExternalStorageDirectory(), "koreader")
            File(dir, "biblioteca_neoreader.json.tmp").apply {
                writeText(out.toString())
                renameTo(File(dir, "biblioteca_neoreader.json"))
            }
        } catch (e: Exception) {
            // Sin permiso de archivos o sin NeoReader: Biblioteca seguirá con el progreso de KOReader.
        }
    }
}
