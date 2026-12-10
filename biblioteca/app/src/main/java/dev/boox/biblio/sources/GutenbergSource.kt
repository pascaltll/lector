package dev.boox.biblio.sources

import dev.boox.biblio.data.Book
import dev.boox.biblio.data.Download
import dev.boox.biblio.data.Http
import dev.boox.biblio.data.sortedForReading
import org.json.JSONArray
import org.json.JSONObject

class GutenbergSource : BookSource {
    override val id = "gutenberg"
    override val name = "Project Gutenberg"
    override val description = "Más de 75.000 clásicos de dominio público"

    override suspend fun search(query: String, lang: String?): List<Book> {
        val l = lang?.let { "&languages=$it" }.orEmpty()
        val js = JSONObject(Http.get("https://gutendex.com/books/?search=${Http.enc(query)}$l"))
        val arr = js.optJSONArray("results") ?: return emptyList()
        return (0 until arr.length()).map { i ->
            val o = arr.getJSONObject(i)
            val dls = mutableListOf<Download>()
            var cover: String? = null
            o.optJSONObject("formats")?.let { f ->
                f.keys().forEach { mime ->
                    val url = f.getString(mime)
                    when {
                        mime.startsWith("image/") -> cover = url
                        mime == "application/epub+zip" -> dls.add(Download("EPUB", url, mime))
                        mime == "application/x-mobipocket-ebook" -> dls.add(Download("MOBI", url, mime))
                        mime.startsWith("text/plain") -> dls.add(Download("TXT", url, "text/plain"))
                    }
                }
            }
            Book(
                sourceId = id,
                id = o.optInt("id").toString(),
                title = o.optString("title"),
                authors = authorNames(o.optJSONArray("authors")),
                language = o.optJSONArray("languages")?.let { l -> (0 until l.length()).joinToString(", ") { l.getString(it) } },
                coverUrl = cover,
                description = o.optJSONArray("summaries")?.optString(0)?.takeIf { it.isNotBlank() },
                formats = dls.distinctBy { it.label }.sortedForReading(),
            )
        }
    }

    /** "Shelley, Mary Wollstonecraft" -> "Mary Wollstonecraft Shelley" */
    private fun authorNames(a: JSONArray?): String {
        if (a == null) return ""
        return (0 until a.length()).joinToString(", ") {
            val n = a.getJSONObject(it).optString("name")
            val parts = n.split(", ", limit = 2)
            if (parts.size == 2) "${parts[1]} ${parts[0]}" else n
        }
    }
}
