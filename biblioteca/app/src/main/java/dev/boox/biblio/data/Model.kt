package dev.boox.biblio.data

data class Download(val label: String, val url: String, val mime: String? = null, val fileName: String? = null) {
    /** Texto del botón: "EPUB" o "PDF · progit.pdf" cuando hay varios archivos con nombre. */
    val display: String
        get() = fileName?.let { n -> "$label · " + if (n.length <= 28) n else n.take(25) + "…" } ?: label
}

data class Book(
    val sourceId: String,
    val id: String,
    val title: String,
    val authors: String,
    val year: String? = null,
    val language: String? = null,
    val coverUrl: String? = null,
    val description: String? = null,
    val formats: List<Download> = emptyList(),
    val extra: Map<String, String> = emptyMap(),
)

data class OpdsCatalog(val name: String, val url: String)

/** Orden de preferencia de formatos para lectura en e-ink. */
private val FORMAT_ORDER = listOf("EPUB", "PDF", "MOBI", "FB2", "AZW3", "CBZ", "DJVU", "TXT", "HTML")

fun List<Download>.sortedForReading(): List<Download> =
    distinctBy { it.url }.sortedBy { FORMAT_ORDER.indexOf(it.label).let { i -> if (i < 0) 99 else i } }

fun formatLabel(mime: String?, url: String): String {
    val m = (mime ?: "").lowercase()
    val u = url.lowercase().substringBefore('?')
    return when {
        "epub" in m || ".epub" in u -> "EPUB"
        "pdf" in m || u.endsWith(".pdf") -> "PDF"
        "mobipocket" in m || u.endsWith(".mobi") -> "MOBI"
        "azw3" in m || u.endsWith(".azw3") -> "AZW3"
        "fb2" in m || ".fb2" in u -> "FB2"
        "comicbook" in m || u.endsWith(".cbz") -> "CBZ"
        "djvu" in m || u.endsWith(".djvu") -> "DJVU"
        m.startsWith("text/plain") || u.endsWith(".txt") -> "TXT"
        "html" in m -> "HTML"
        else -> m.substringAfter('/').substringBefore(';').uppercase().ifBlank { "ARCHIVO" }
    }
}

fun mimeFor(label: String): String? = when (label) {
    "EPUB" -> "application/epub+zip"
    "PDF" -> "application/pdf"
    "MOBI" -> "application/x-mobipocket-ebook"
    "AZW3" -> "application/vnd.amazon.ebook"
    "FB2" -> "application/x-fictionbook+xml"
    "CBZ" -> "application/vnd.comicbook+zip"
    "DJVU" -> "image/vnd.djvu"
    "TXT" -> "text/plain"
    "HTML" -> "text/html"
    else -> null
}

fun cleanHtml(s: String?): String? {
    if (s.isNullOrBlank()) return null
    return android.text.Html.fromHtml(s, android.text.Html.FROM_HTML_MODE_COMPACT)
        .toString().replace(Regex("\\n{3,}"), "\n\n").trim().ifBlank { null }
}

/** Idiomas del filtro: código ISO 639-1 -> nombre. "" = todos. */
val LANGUAGES = listOf(
    "" to "Todos", "es" to "Español", "en" to "Inglés", "fr" to "Francés",
    "de" to "Alemán", "it" to "Italiano", "pt" to "Portugués", "la" to "Latín",
)

private val ISO3 = mapOf(
    "spa" to "es", "eng" to "en", "fre" to "fr", "fra" to "fr", "ger" to "de", "deu" to "de",
    "ita" to "it", "por" to "pt", "lat" to "la", "rus" to "ru", "chi" to "zh", "zho" to "zh",
    "jpn" to "ja", "cat" to "ca", "dut" to "nl", "nld" to "nl", "gre" to "el", "ell" to "el",
)

/** "spa", "es-ES", "ES" -> "es" */
fun normLang(code: String): String {
    val c = code.trim().lowercase().substringBefore('-').substringBefore('_')
    return ISO3[c] ?: c.take(2)
}

/** Código MARC (el que usa Open Library): "es" -> "spa" */
fun marcLang(iso1: String): String? =
    mapOf("es" to "spa", "en" to "eng", "fr" to "fre", "de" to "ger", "it" to "ita", "pt" to "por", "la" to "lat")[iso1]

/** true si el libro está en ese idioma o no sabemos su idioma. */
fun Book.matchesLang(lang: String?): Boolean {
    if (lang.isNullOrEmpty() || language.isNullOrBlank()) return true
    return language.split(',').any { normLang(it) == lang }
}
