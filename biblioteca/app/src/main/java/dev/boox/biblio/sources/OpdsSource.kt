package dev.boox.biblio.sources

import dev.boox.biblio.data.Book
import dev.boox.biblio.data.Download
import dev.boox.biblio.data.Http
import dev.boox.biblio.data.OpdsCatalog
import dev.boox.biblio.data.cleanHtml
import dev.boox.biblio.data.formatLabel
import dev.boox.biblio.data.parseAtom
import dev.boox.biblio.data.parseOpenSearchTemplate
import dev.boox.biblio.data.sortedForReading
import java.io.IOException

/** Cualquier catálogo OPDS con búsqueda: Calibre, Kavita, Komga, bibliotecas, etc. */
class OpdsSource(private val catalog: OpdsCatalog) : BookSource {
    override val id = "opds:${catalog.url}"
    override val name = catalog.name
    override val description = catalog.url

    private var template: String? = null

    private suspend fun searchTemplate(): String {
        template?.let { return it }
        val root = parseAtom(Http.get(catalog.url), catalog.url)
        val link = root.links.firstOrNull { it.rel == "search" }
            ?: throw IOException("El catálogo no tiene búsqueda")
        val t = if ("opensearchdescription" in link.type) {
            parseOpenSearchTemplate(Http.get(link.href), link.href)
                ?: throw IOException("Descripción de búsqueda no válida")
        } else link.href
        template = t
        return t
    }

    override suspend fun search(query: String, lang: String?): List<Book> {
        val url = searchTemplate()
            .replace("{searchTerms}", Http.enc(query))
            .replace(Regex("\\{[^}]*\\?\\}"), "")
        val feed = parseAtom(Http.get(url), url)
        return feed.entries.mapNotNull { e ->
            val dls = e.links
                .filter { it.rel.startsWith("http://opds-spec.org/acquisition") }
                .map { Download(formatLabel(it.type, it.href), it.href, it.type) }
            if (dls.isEmpty()) return@mapNotNull null
            val cover = e.links.firstOrNull { it.rel == "http://opds-spec.org/image" }?.href
                ?: e.links.firstOrNull { it.rel.startsWith("http://opds-spec.org/image") }?.href
            Book(
                sourceId = id,
                id = e.id.ifBlank { e.title },
                title = e.title,
                authors = e.authors.joinToString(", "),
                year = e.published.take(4).ifBlank { null },
                language = e.language.ifBlank { null },
                coverUrl = cover,
                description = cleanHtml(e.summary),
                formats = dls.sortedForReading(),
            )
        }
    }
}
