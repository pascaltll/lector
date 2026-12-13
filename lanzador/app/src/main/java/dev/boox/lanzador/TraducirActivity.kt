package dev.boox.lanzador

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.Gravity
import android.view.View
import java.io.File
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.TranslateRemoteModel
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.Translator
import com.google.mlkit.nl.translate.TranslatorOptions

/**
 * Traduce una frase dentro de la Boox, sin internet (español, inglés y ruso).
 * Solo la primera vez hace falta conexión, para bajar los idiomas.
 *
 * Llega por biblioteca://traducir?texto=… (KOReader), por el menú de selección
 * de Android o por "Compartir" (NeoReader). Sin texto, solo baja los idiomas.
 */
class TraducirActivity : Activity() {
    private val idiomas = linkedMapOf(
        TranslateLanguage.SPANISH to "Español",
        TranslateLanguage.ENGLISH to "Inglés",
        TranslateLanguage.RUSSIAN to "Ruso",
    )
    private var texto = ""
    private var origen = TranslateLanguage.ENGLISH
    private var destino = TranslateLanguage.SPANISH
    private var traductor: Translator? = null
    // El modelo grande (Opus-MT) es el respaldo cuando el ligero (ML Kit) traduce mal; se elige a mano.
    private var grande = false
    private var generacion = 0 // para ignorar el resultado de una traducción que ya no es la pedida
    private val opus by lazy { OpusMt(File(getExternalFilesDir(null), "opus")) }
    private lateinit var resultado: TextView
    private lateinit var titulo: TextView
    private lateinit var botones: LinearLayout
    private var acento = Color.BLACK

    // La misma letra que usa Biblioteca en KOReader, si está.
    private val serif: Typeface by lazy {
        try {
            Typeface.createFromFile("/storage/emulated/0/koreader/fonts/Literata-Regular.ttf")
        } catch (e: Exception) {
            Typeface.SERIF
        }
    }

    private fun dp(n: Int) = (n * resources.displayMetrics.density).toInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        texto = leer(intent).replace(Regex("\\s+"), " ").trim().take(4000)
        if (intent.data?.getQueryParameter("tema") == "estudio") acento = Color.rgb(0x1F, 0x4E, 0x79)

        // Una hoja pegada abajo, como las de Biblioteca; tocar fuera la cierra.
        val hoja = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.WHITE)
            isClickable = true
        }
        hoja.addView(View(this).apply { setBackgroundColor(Color.BLACK) }, LinearLayout.LayoutParams(-1, dp(2)))
        val caja = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(22), dp(14), dp(22), dp(16))
        }
        hoja.addView(caja)

        titulo = TextView(this).apply {
            textSize = 13f
            setTextColor(acento)
            setTypeface(Typeface.DEFAULT, Typeface.BOLD)
            text = "Traducir sin internet"
        }
        caja.addView(titulo)
        val cuerpo = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        if (texto.isNotEmpty()) {
            cuerpo.addView(TextView(this).apply {
                text = "«" + (if (texto.length > 220) texto.take(220) + "…" else texto) + "»"
                textSize = 16f
                typeface = serif
                setTextColor(Color.rgb(0x33, 0x33, 0x33))
                setPadding(0, dp(8), 0, 0)
            })
        }
        resultado = TextView(this).apply {
            textSize = 24f
            typeface = serif
            setTextColor(Color.BLACK)
            setTextIsSelectable(true)
            setLineSpacing(0f, 1.15f)
            setPadding(0, dp(10), 0, 0)
        }
        cuerpo.addView(resultado)
        // un texto largo se desplaza dentro de la hoja sin pasar de media pantalla
        val tope = (resources.displayMetrics.heightPixels * 0.5).toInt()
        caja.addView(object : ScrollView(this) {
            override fun onMeasure(ancho: Int, alto: Int) =
                super.onMeasure(ancho, MeasureSpec.makeMeasureSpec(tope, MeasureSpec.AT_MOST))
        }.apply { addView(cuerpo) })

        botones = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, dp(14), 0, 0)
        }
        caja.addView(botones)
        caja.addView(
            boton("Cerrar", true) { finish() },
            LinearLayout.LayoutParams(-1, dp(46)).apply { topMargin = dp(10) },
        )

        setContentView(FrameLayout(this).apply {
            setOnClickListener { finish() }
            addView(hoja, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM))
        })

        if (texto.isEmpty()) {
            bajarIdiomas()
        } else {
            origen = detectar(texto, intent.data?.getQueryParameter("idioma"))
            val guardado = getPreferences(MODE_PRIVATE).getString("destino", null) ?: TranslateLanguage.SPANISH
            destino = if (guardado != origen) guardado
                else if (origen == TranslateLanguage.SPANISH) TranslateLanguage.ENGLISH
                else TranslateLanguage.SPANISH
            traducir()
        }
    }

    /** Botón plano con borde; relleno cuando es el elegido. */
    private fun boton(nombre: String, elegido: Boolean, alTocar: () -> Unit) = TextView(this).apply {
        text = nombre
        textSize = 15f
        gravity = Gravity.CENTER
        setTypeface(Typeface.DEFAULT, Typeface.BOLD)
        setTextColor(if (elegido) Color.WHITE else Color.BLACK)
        background = GradientDrawable().apply {
            setColor(if (elegido) acento else Color.WHITE)
            if (!elegido) setStroke(dp(1), Color.BLACK)
        }
        setOnClickListener { alTocar() }
    }

    private fun leer(intent: Intent): String =
        intent.data?.getQueryParameter("texto")
            ?: intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)?.toString()
            ?: intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
            ?: ""

    /** Ruso por el alfabeto; entre español e inglés, por las palabras más comunes. */
    private fun detectar(s: String, pista: String?): String {
        if (s.count { it in 'Ѐ'..'ӿ' } > s.count { it.isLetter() } / 2) return TranslateLanguage.RUSSIAN
        val palabras = s.lowercase().split(Regex("[^\\p{L}']+"))
        val es = setOf("el", "la", "los", "las", "de", "que", "y", "en", "un", "una", "es", "por", "con", "para", "se", "del", "al", "su", "como", "más", "pero", "lo")
        val en = setOf("the", "of", "and", "to", "is", "it", "that", "was", "for", "with", "you", "are", "this", "be", "as", "on", "not", "we", "which", "their", "an", "by")
        var puntos = palabras.count { it in es } - palabras.count { it in en }
        if (s.any { it in "áéíóúñ¿¡ÁÉÍÓÚÑ" }) puntos += 2
        // sin señales claras (una palabra suelta), manda el idioma del libro
        if (puntos == 0 && (pista == "es" || pista == "en")) return pista
        return if (puntos > 0) TranslateLanguage.SPANISH else TranslateLanguage.ENGLISH
    }

    private fun pintarBotones() {
        botones.removeAllViews()
        fun poner(v: View) = botones.addView(v, LinearLayout.LayoutParams(0, dp(46), 1f).apply {
            if (botones.childCount > 0) leftMargin = dp(8)
        })
        poner(boton("De: ${idiomas[origen]}  ⇄", false) { // por si se detectó mal
            val lista = idiomas.keys.toList()
            reintentado = true // lo elige la persona: no se corrige solo
            origen = lista[(lista.indexOf(origen) + 1) % lista.size]
            if (origen == destino) destino = lista[(lista.indexOf(origen) + 1) % lista.size]
            traducir()
        })
        for ((codigo, nombre) in idiomas) {
            if (codigo == origen) continue
            poner(boton("→ $nombre", codigo == destino) {
                destino = codigo
                getPreferences(MODE_PRIVATE).edit().putString("destino", codigo).apply()
                traducir()
            })
        }
        poner(boton(if (grande) "Modelo ligero" else "Modelo grande", grande) {
            grande = !grande
            traducir()
        })
    }

    /** Traduce con Opus-MT. La primera vez de cada dirección baja el modelo (hace falta wifi). */
    private fun traducirGrande() {
        val par = "$origen-$destino"
        val mia = ++generacion
        fun ahora(f: () -> Unit) = runOnUiThread { if (mia == generacion) f() }
        Thread {
            try {
                if (!opus.disponible(par)) {
                    ahora { resultado.text = "Bajando el modelo grande (${idiomas[origen]} → ${idiomas[destino]}, ≈115 MB)…" }
                    var ultimo = -1
                    opus.bajar(par) { pct ->
                        if (pct != ultimo) { ultimo = pct; ahora { resultado.text = "Bajando el modelo grande… $pct %" } }
                    }
                }
                ahora { resultado.text = "Traduciendo con el modelo grande…" }
                val inicio = System.nanoTime()
                val fuera = opus.traducir(par, texto)
                val seg = (System.nanoTime() - inicio) / 100_000_000 / 10.0 // décimas de segundo
                ahora {
                    resultado.text = fuera.ifEmpty { "No salió ninguna traducción." }
                    titulo.text = titulo.text.toString() + " · $seg s"
                }
            } catch (e: Throwable) {
                ahora {
                    resultado.text = "No se pudo con el modelo grande: ${e.message ?: e.javaClass.simpleName}. " +
                        "Si es la primera vez, conecta el wifi."
                }
            }
        }.start()
    }

    // Si el idioma de origen se detectó mal (una palabra suelta en español tomada por inglés), la «traducción»
    // sale igual que el texto. Entonces se intercambian origen y destino una sola vez, en vez de
    // enseñar el mismo texto como si fuera una traducción.
    private var reintentado = false

    private fun traducir() {
        pintarBotones()
        titulo.text = "${idiomas[origen]} → ${idiomas[destino]}".uppercase()
        resultado.text = "Traduciendo…"
        traductor?.close()
        traductor = null
        generacion++
        if (grande) {
            titulo.text = titulo.text.toString() + " · MODELO GRANDE"
            traducirGrande()
            return
        }
        val t = Translation.getClient(
            TranslatorOptions.Builder().setSourceLanguage(origen).setTargetLanguage(destino).build(),
        )
        traductor = t
        // si ya están bajados, esto no usa la red
        t.downloadModelIfNeeded(DownloadConditions.Builder().build())
            .addOnSuccessListener {
                t.translate(texto)
                    .addOnSuccessListener {
                        if (t !== traductor) return@addOnSuccessListener
                        val igual = it.trim().lowercase() == texto.trim().lowercase()
                        if (igual && !reintentado) {
                            reintentado = true
                            // ya estaba en el idioma de destino: ese pasa a ser el origen, y se traduce al que se había detectado
                            val antes = origen
                            origen = destino
                            destino = antes
                            traducir()
                            return@addOnSuccessListener
                        }
                        resultado.text = it
                    }
                    .addOnFailureListener { if (t === traductor) resultado.text = "No se pudo traducir: ${it.message}" }
            }
            .addOnFailureListener {
                if (t === traductor) resultado.text = "Falta bajar este idioma. Conecta el wifi una vez y vuelve a intentar."
            }
    }

    private fun bajarIdiomas() {
        botones.visibility = View.GONE
        resultado.text = "Bajando español, inglés y ruso…"
        val gestor = RemoteModelManager.getInstance()
        val faltan = idiomas.keys.toMutableSet()
        for (codigo in idiomas.keys) {
            gestor.download(TranslateRemoteModel.Builder(codigo).build(), DownloadConditions.Builder().build())
                .addOnSuccessListener {
                    faltan.remove(codigo)
                    if (faltan.isEmpty()) resultado.text = "Listo. Ya puedes traducir sin internet."
                }
                .addOnFailureListener { resultado.text = "No se pudo bajar ${idiomas[codigo]}: ${it.message}" }
        }
    }

    override fun onDestroy() {
        traductor?.close()
        generacion++
        if (grande) Thread { opus.liberar() }.start()
        super.onDestroy()
    }
}
