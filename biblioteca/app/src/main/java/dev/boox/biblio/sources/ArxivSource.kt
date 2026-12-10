package dev.boox.biblio.sources

import dev.boox.biblio.data.Book
import dev.boox.biblio.data.Download
import dev.boox.biblio.data.Http
import dev.boox.biblio.data.parseAtom

class ArxivSource : BookSource {
    override val id = "arxiv"
    override val name = "arXiv"
    override val description = "Artículos científicos en acceso abierto (PDF)"

    override suspend fun search(query: String, lang: String?): List<Book> {
        if (lang != null && lang != "en") return emptyList()
        val url = "https://export.arxiv.org/api/query?search_query=all:${Http.enc(query)}&max_results=30&sortBy=relevance"
        val feed = parseAtom(Http.get(url), url)
        return feed.entries.map { e ->
            val pdf = e.links.firstOrNull { it.title == "pdf" || it.type == "application/pdf" }?.href
                ?.replace("http://", "https://")
            Book(
                sourceId = id,
                id = e.id,
                title = e.title.replace(Regex("\\s+"), " "),
                authors = e.authors.take(4).joinToString(", ") + if (e.authors.size > 4) " et al." else "",
                year = e.published.take(4).ifBlank { null },
                language = "en",
                description = e.summary.replace(Regex("\\s+"), " ").trim(),
                formats = listOfNotNull(pdf?.let { Download("PDF", it, "application/pdf") }),
            )
        }
    }
}
