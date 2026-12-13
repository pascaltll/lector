package dev.boox.lanzador

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.nio.LongBuffer
import java.text.Normalizer

/**
 * El «modelo grande» del traductor: Opus-MT (Marian) en formato ONNX, que corre dentro de la Boox sin internet.
 * Es el respaldo del modelo ligero de ML Kit: traduce mejor frases largas y literarias, pero tarda más y ocupa
 * ~115 MB por dirección (español→inglés, inglés→ruso, etc.), que se bajan una sola vez, la primera que se pida.
 *
 * Cada dirección vive en `<carpeta>/<origen>-<destino>/` con cuatro archivos:
 * encoder.onnx, decoder.onnx (con memoria de claves/valores), vocab.json y source.spm (el vocabulario de partir
 * el texto en piezas). Se descargan de Hugging Face (Xenova/opus-mt-XX-YY, ya convertidos y cuantizados).
 */
class OpusMt(private val carpeta: File) {
    companion object {
        private const val PAD = 65000L // también arranca el decodificador
        private const val EOS = 0L
        private const val BASE = "https://huggingface.co/Xenova/opus-mt-%s/resolve/main/%s"
        private val ARCHIVOS = linkedMapOf(
            "encoder.onnx" to "onnx/encoder_model_quantized.onnx",
            "decoder.onnx" to "onnx/decoder_model_merged_quantized.onnx",
            "vocab.json" to "vocab.json",
            "source.spm" to "source.spm",
        )
    }

    private class Par(val encoder: OrtSession, val decoder: OrtSession, val vocab: Map<String, Long>,
                      val inverso: Array<String?>, val unigram: Unigram)

    private val env: OrtEnvironment by lazy { OrtEnvironment.getEnvironment() }
    private var cargado: Pair<String, Par>? = null // el último par usado: otro idioma lo sustituye

    private fun dir(par: String) = File(carpeta, par)

    fun disponible(par: String) = ARCHIVOS.keys.all { File(dir(par), it).length() > 0 }

    /** Baja los archivos de una dirección (bloquea: llamar desde un hilo). `progreso` recibe 0..100. */
    fun bajar(par: String, progreso: (Int) -> Unit) {
        val d = dir(par).apply { mkdirs() }
        val total = ARCHIVOS.size
        var hecho = 0
        for ((local, remoto) in ARCHIVOS) {
            val destino = File(d, local)
            if (destino.length() == 0L) {
                val tmp = File(d, "$local.parte")
                val con = URL(BASE.format(par, remoto)).openConnection() as HttpURLConnection
                con.connectTimeout = 20000
                con.readTimeout = 30000
                con.instanceFollowRedirects = true
                val tam = con.contentLengthLong
                con.inputStream.use { entrada ->
                    tmp.outputStream().use { salida ->
                        val buf = ByteArray(64 * 1024)
                        var leidos = 0L
                        while (true) {
                            val n = entrada.read(buf)
                            if (n < 0) break
                            salida.write(buf, 0, n)
                            leidos += n
                            if (tam > 0) progreso(((hecho + leidos.toDouble() / tam) * 100 / total).toInt())
                        }
                    }
                }
                if (!tmp.renameTo(destino)) throw IllegalStateException("no se pudo guardar $local")
            }
            hecho++
            progreso(hecho * 100 / total)
        }
    }

    private fun cargar(par: String): Par {
        cargado?.let { if (it.first == par) return it.second }
        liberar()
        val d = dir(par)
        val opciones = OrtSession.SessionOptions().apply { setIntraOpNumThreads(4) }
        val json = JSONObject(File(d, "vocab.json").readText())
        val vocab = HashMap<String, Long>(json.length() * 2)
        var mayor = 0L
        for (k in json.keys()) { val v = json.getLong(k); vocab[k] = v; if (v > mayor) mayor = v }
        val inverso = arrayOfNulls<String>((mayor + 1).toInt())
        for ((k, v) in vocab) inverso[v.toInt()] = k
        val p = Par(
            env.createSession(File(d, "encoder.onnx").path, opciones),
            env.createSession(File(d, "decoder.onnx").path, opciones),
            vocab, inverso, Unigram(File(d, "source.spm").readBytes()),
        )
        cargado = par to p
        return p
    }

    /** Suelta los modelos de la memoria (la Boox tiene poca). */
    fun liberar() {
        cargado?.second?.let { it.encoder.close(); it.decoder.close() }
        cargado = null
    }

    /** Traduce un texto cualquiera: lo parte en frases y traduce cada una. Bloquea: llamar desde un hilo. */
    fun traducir(par: String, texto: String): String {
        val p = cargar(par)
        val frases = partir(texto)
        return frases.joinToString(" ") { traducirFrase(p, it) }.trim()
    }

    /** Frases de unos 300 caracteres como mucho: el modelo está hecho para frases, no para párrafos. */
    private fun partir(texto: String): List<String> {
        val salida = ArrayList<String>()
        for (trozo in texto.split(Regex("(?<=[.!?…])\\s+|\\n+"))) {
            var resto = trozo.trim()
            while (resto.length > 300) {
                var corte = resto.lastIndexOf(' ', 300)
                if (corte < 100) corte = 300
                salida.add(resto.substring(0, corte).trim())
                resto = resto.substring(corte).trim()
            }
            if (resto.isNotEmpty()) salida.add(resto)
        }
        return salida
    }

    private fun tensor(datos: LongArray, forma: LongArray) = OnnxTensor.createTensor(env, LongBuffer.wrap(datos), forma)

    private fun traducirFrase(p: Par, frase: String): String {
        val desconocido = p.vocab["<unk>"] ?: 1L
        val entrada = p.unigram.piezas(frase).map { p.vocab[it] ?: desconocido }.toMutableList()
        if (entrada.size > 250) return frase // demasiado larga para una sola vez
        entrada.add(EOS)
        val ids = entrada.toLongArray()
        val n = ids.size.toLong()
        val abiertos = ArrayList<AutoCloseable>()
        try {
            val idsT = tensor(ids, longArrayOf(1, n)).also { abiertos.add(it) }
            val maskT = tensor(LongArray(ids.size) { 1 }, longArrayOf(1, n)).also { abiertos.add(it) }
            val oculto = p.encoder.run(mapOf("input_ids" to idsT, "attention_mask" to maskT)).also { abiertos.add(it) }
            val hiddenT = oculto.get(0) as OnnxTensor

            // memoria del decodificador: vacía al principio (0 posiciones pasadas)
            val vacio = ByteBuffer.allocateDirect(0).order(ByteOrder.nativeOrder()).asFloatBuffer()
            val pasadas = HashMap<String, OnnxTensor>()
            for (nombre in p.decoder.inputNames) {
                if (nombre.startsWith("past_key_values")) {
                    pasadas[nombre] = OnnxTensor.createTensor(env, vacio, longArrayOf(1, 8, 0, 64)).also { abiertos.add(it) }
                }
            }
            val salidaNombres = p.decoder.outputNames.toList()
            val generados = ArrayList<Long>()
            var ultimo = PAD
            var primero: OrtSession.Result? = null
            var anterior: OrtSession.Result? = null
            val tope = minOf(256, ids.size * 2 + 16)
            for (paso in 0 until tope) {
                val usaMemoria = paso > 0
                val entradaT = tensor(longArrayOf(ultimo), longArrayOf(1, 1))
                val memT = OnnxTensor.createTensor(env, booleanArrayOf(usaMemoria))
                val feed = HashMap<String, OnnxTensor>(pasadas)
                feed["encoder_attention_mask"] = maskT
                feed["encoder_hidden_states"] = hiddenT
                feed["input_ids"] = entradaT
                feed["use_cache_branch"] = memT
                val res = p.decoder.run(feed)
                entradaT.close(); memT.close()

                val logits = res.get(0) as OnnxTensor
                val forma = logits.info.shape
                val v = forma[2].toInt()
                val buf: FloatBuffer = logits.floatBuffer
                val inicio = (forma[1].toInt() - 1) * v
                var mejor = 0
                var mejorV = Float.NEGATIVE_INFINITY
                for (i in 0 until v) {
                    if (i.toLong() == PAD) continue
                    val x = buf.get(inicio + i)
                    if (x > mejorV) { mejorV = x; mejor = i }
                }
                // la memoria nueva sustituye a la vieja; la del codificador solo se toma del primer paso
                for (i in 1 until salidaNombres.size) {
                    val nombre = salidaNombres[i]
                    if (paso > 0 && nombre.contains(".encoder.")) continue
                    pasadas[nombre.replace("present", "past_key_values")] = res.get(i) as OnnxTensor
                }
                if (paso == 0) primero = res else { anterior?.close(); anterior = res }
                if (mejor.toLong() == EOS) break
                generados.add(mejor.toLong())
                ultimo = mejor.toLong()
            }
            anterior?.close()
            primero?.close()
            return generados.joinToString("") { p.inverso.getOrNull(it.toInt()) ?: "" }
                .replace("▁", " ").replace("<pad>", "").trim()
        } finally {
            for (a in abiertos.asReversed()) try { a.close() } catch (_: Exception) {}
        }
    }

    /**
     * Partir un texto en las piezas de SentencePiece (modelo «unigram»): la mejor partición según las
     * puntuaciones del archivo .spm, por programación dinámica (Viterbi). El .spm es un protobuf; solo se leen
     * las piezas y su puntuación.
     */
    private class Unigram(spm: ByteArray) {
        private val puntos = HashMap<String, Float>()
        private var maximo = 1

        init {
            var i = 0
            fun varint(): Long {
                var r = 0L; var s = 0
                while (true) {
                    val b = spm[i++].toInt()
                    r = r or ((b and 0x7F).toLong() shl s)
                    if (b and 0x80 == 0) return r
                    s += 7
                }
            }
            bucle@ while (i < spm.size) {
                val tag = varint()
                val campo = (tag shr 3).toInt()
                when ((tag and 7).toInt()) {
                    0 -> varint()
                    1 -> i += 8
                    5 -> i += 4
                    2 -> {
                        val largo = varint().toInt()
                        if (campo == 1) leerPieza(spm, i, i + largo)
                        i += largo
                    }
                    else -> break@bucle
                }
            }
        }

        private fun leerPieza(b: ByteArray, desde: Int, hasta: Int) {
            var i = desde
            var pieza: String? = null
            var puntuacion = 0f
            var tipo = 1L
            fun varint(): Long {
                var r = 0L; var s = 0
                while (true) {
                    val x = b[i++].toInt()
                    r = r or ((x and 0x7F).toLong() shl s)
                    if (x and 0x80 == 0) return r
                    s += 7
                }
            }
            while (i < hasta) {
                val tag = varint()
                when ((tag and 7).toInt()) {
                    0 -> { val v = varint(); if ((tag shr 3).toInt() == 3) tipo = v }
                    5 -> {
                        if ((tag shr 3).toInt() == 2) {
                            puntuacion = java.lang.Float.intBitsToFloat(
                                (b[i].toInt() and 0xFF) or ((b[i + 1].toInt() and 0xFF) shl 8) or
                                    ((b[i + 2].toInt() and 0xFF) shl 16) or ((b[i + 3].toInt() and 0xFF) shl 24))
                        }
                        i += 4
                    }
                    1 -> i += 8
                    2 -> {
                        val largo = varint().toInt()
                        if ((tag shr 3).toInt() == 1) pieza = String(b, i, largo, Charsets.UTF_8)
                        i += largo
                    }
                    else -> return
                }
            }
            // tipo 1 = normal, 4 = definida por el usuario; 2 = desconocida, 3 = de control: no se usan para partir
            if (pieza != null && (tipo == 1L || tipo == 4L)) {
                puntos[pieza] = puntuacion
                if (pieza.length > maximo) maximo = pieza.length
            }
        }

        fun piezas(texto: String): List<String> {
            val limpio = Normalizer.normalize(texto, Normalizer.Form.NFKC).trim().replace(Regex("\\s+"), "▁")
            val s = "▁$limpio"
            val n = s.length
            val mejor = FloatArray(n + 1) { Float.NEGATIVE_INFINITY }
            val desde = IntArray(n + 1)
            mejor[0] = 0f
            for (i in 0 until n) {
                if (mejor[i] == Float.NEGATIVE_INFINITY) continue
                for (largo in 1..minOf(maximo, n - i)) {
                    val pto = puntos[s.substring(i, i + largo)] ?: continue
                    if (mejor[i] + pto > mejor[i + largo]) { mejor[i + largo] = mejor[i] + pto; desde[i + largo] = i }
                }
                // un carácter que ninguna pieza cubre: «desconocido» con mala nota, para no romper la frase
                if (mejor[i] - 100f > mejor[i + 1]) { mejor[i + 1] = mejor[i] - 100f; desde[i + 1] = i }
            }
            val salida = ArrayList<String>()
            var fin = n
            while (fin > 0) {
                val ini = desde[fin]
                val pieza = s.substring(ini, fin)
                salida.add(if (puntos.containsKey(pieza)) pieza else "<unk>")
                fin = ini
            }
            salida.reverse()
            return salida
        }
    }
}
