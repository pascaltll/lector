package dev.boox.biblio.sources

import dev.boox.biblio.data.Book
import dev.boox.biblio.data.Download
import dev.boox.biblio.data.Http
import dev.boox.biblio.data.cleanHtml
import dev.boox.biblio.data.marcLang
import dev.boox.biblio.data.sortedForReading
import org.json.JSONArray
import org.json.JSONObject

/** Open Library + Internet Archive: solo libros de acceso público (descargables). */
class OpenLibrarySource : BookSource {
    override val id = "openlibrary"
    override val name = "Open Library"
    override val description = "Internet Archive: libros escaneados de dominio público"
    override val needsDetails = true

    override suspend fun search(query: String, lang: String?): List<Book> {
        val l = lang?.let { marcLang(it) }?.let { " language:$it" }.orEmpty()
        val q = Http.enc("$query ebook_access:public$l")
        val url = "https://openlibrary.org/search.json?q=$q" +
            "&fields=key,title,author_name,first_publish_year,cover_i,ia,language&limit=40"
        val docs = JSONObject(Http.get(url)).optJSONArray("docs") ?: return emptyList()
        return (0 until docs.length()).mapNotNull { i ->
            val o = docs.getJSONObject(i)
            val ia = o.optJSONArray("ia")?.strings()?.take(4).orEmpty()
            if (ia.isEmpty()) return@mapNotNull null
            val cover = o.optInt("cover_i", 0)
            Book(
                sourceId = id,
                id = o.optString("key"),
                title = o.optString("title"),
                authors = o.optJSONArray("author_name")?.strings()?.take(3)?.joinToString(", ").orEmpty(),
                year = o.optInt("first_publish_year", 0).takeIf { it > 0 }?.toString(),
                language = o.optJSONArray("language")?.strings()?.take(3)?.joinToString(", "),
                coverUrl = if (cover > 0) "https://covers.openlibrary.org/b/id/$cover-M.jpg" else null,
                extra = mapOf("ia" to ia.joinToString(",")),
            )
        }
    }

    override suspend fun details(book: Book): Book {
        val ids = book.extra["ia"]?.split(",").orEmpty()
        for (ia in ids) {
            val js = JSONObject(Http.get("https://archive.org/metadata/$ia"))
            val files = js.optJSONArray("files") ?: continue
            val dls = (0 until files.length()).mapNotNull { i ->
                val f = files.getJSONObject(i)
                val name = f.optString("name")
                val fmt = f.optString("format")
                if (f.optString("private") == "true" || "encrypted" in fmt.lowercase() || "_lcp." in name) return@mapNotNull null
                val label = when {
                    name.endsWith(".epub") -> "EPUB"
                    name.endsWith(".pdf") -> "PDF"
                    name.endsWith("_djvu.txt") -> "TXT"
                    else -> return@mapNotNull null
                }
                Download(label, "https://archive.org/download/$ia/${Http.enc(name).replace("+", "%20")}")
            }
            if (dls.isEmpty()) continue
            val meta = js.optJSONObject("metadata")
            val desc = when (val d = meta?.opt("description")) {
                is JSONArray -> d.strings().joinToString("\n")
                is String -> d
                else -> null
            }
            return book.copy(
                formats = dls.sortedForReading().distinctBy { it.label },
                description = cleanHtml(desc) ?: book.description,
            )
        }
        return book
    }

    private fun JSONArray.strings() = (0 until length()).map { getString(it) }
}
