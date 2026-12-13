package dev.boox.lanzador

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.StrictMode
import android.widget.Toast

/**
 * "Biblioteca": abre Lector directamente en el plugin Biblioteca.
 *
 * KOReader lee la ruta del intent VIEW que lo abre. Le pasamos una ruta especial
 * que no existe en disco, /biblioteca/abrir/<marca de tiempo>, que el plugin
 * reconoce. La marca de tiempo hace que cada toque cuente como una orden nueva
 * (KOReader conserva el último intent aunque se reanude por otros motivos).
 */
class AbrirActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Android prohíbe pasar URIs file:// entre apps; esta ruta no apunta a ningún archivo.
        StrictMode.setVmPolicy(StrictMode.VmPolicy.Builder().build())
        MarcasNeo.guardar(this) // lo subrayado en NeoReader desde la última vez
        val uri = Uri.parse("file:///biblioteca/abrir/" + System.currentTimeMillis())
        val abierto = listOf("dev.boox.lector", "dev.boox.lector.dev", "org.koreader.launcher", "org.koreader.launcher.fdroid").any { pkg ->
            try {
                startActivity(Intent(Intent.ACTION_VIEW, uri).apply {
                    setClassName(pkg, "org.koreader.launcher.MainActivity")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                })
                true
            } catch (e: Exception) {
                false
            }
        }
        if (!abierto) {
            // Una app congelada por la Boox no se puede abrir desde otra: se dice cómo descongelarla.
            val congelada = listOf("dev.boox.lector", "dev.boox.lector.dev").any {
                try { !packageManager.getApplicationInfo(it, 0).enabled } catch (e: Exception) { false }
            }
            val aviso = if (congelada) "Lector está congelada. Descongélala en Aplicaciones → Configuración de congelación."
                else "Instala Lector para usar Biblioteca"
            Toast.makeText(this, aviso, Toast.LENGTH_LONG).show()
        }
        finish()
    }
}
