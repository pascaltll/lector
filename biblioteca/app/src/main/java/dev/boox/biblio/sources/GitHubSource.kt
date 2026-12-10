package dev.boox.biblio.sources

import dev.boox.biblio.data.Book
import dev.boox.biblio.data.Download
import dev.boox.biblio.data.Http
import dev.boox.biblio.data.formatLabel
import dev.boox.biblio.data.sortedForReading
import kotlinx.coroutines.coroutineScope
import org.json.JSONArray
import org.json.JSONObject

/**
 * Libros libres publicados en GitHub: repositorios con topic "book"/"ebook".
 * Los archivos se buscan en las releases y, si no hay, en el propio repositorio.
 */
class GitHubSource(private val token: () -> String) : BookSource {
    override val id = "github"
    override val name = "GitHub"
    override val description = "Libros libres en repositorios (topics book / ebook)"
    override val needsDetails = true

    private fun headers(): Map<String, String> = buildMap {
        put("Accept", "application/vnd.github+json")
        token().trim().takeIf { it.isNotEmpty() }?.let { put("Authorization", "Bearer $it") }
    }

    private suspend fun api(path: String) = Http.get("https://api.github.com/$path", headers())

    override suspend fun search(query: String, lang: String?): List<Book> = coroutineScope {
        // Sin token GitHub permite 10 búsquedas/min: una llamada, y otra solo si no hay resultados.
        suspend fun find(topic: String): List<JSONObject> {
            val q = Http.enc("$query topic:$topic")
            val arr = JSONObject(api("search/repositories?q=$q&sort=stars&per_page=25")).optJSONArray("items")
                ?: return emptyList()
            return (0 until arr.length()).map { arr.getJSONObject(it) }
        }
        val repos = find("book").ifEmpty { find("ebook") }
        repos.map { r ->
            val full = r.getString("full_name")
            val owner = r.getJSONObject("owner")
            Book(
                sourceId = id,
                id = full,
                title = full.substringAfter('/').replace('-', ' ').replace('_', ' '),
                authors = owner.optString("login"),
                year = r.optString("updated_at").take(4).ifBlank { null },
                coverUrl = owner.optString("avatar_url").ifBlank { null },
                description = listOfNotNull(
                    r.optString("description").takeIf { it.isNotBlank() && it != "null" },
                    "★ ${r.optInt("stargazers_count")}  ·  github.com/$full",
                ).joinToString("\n\n"),
                extra = mapOf("branch" to r.optString("default_branch", "main")),
            )
        }
    }

    override suspend fun details(book: Book): Book {
        val full = book.id
        // 1) Archivos adjuntos en las releases
        val releases = JSONArray(api("repos/$full/releases?per_page=5"))
        val fromReleases = (0 until releases.length()).flatMap { i ->
            val assets = releases.getJSONObject(i).optJSONArray("assets") ?: JSONArray()
            (0 until assets.length()).map { assets.getJSONObject(it) }
        }.mapNotNull { a ->
            val name = a.optString("name")
            if (!isBook(name)) null
            else download(name, a.optString("browser_download_url"))
        }
        if (fromReleases.isNotEmpty()) return book.copy(formats = fromReleases.take(12).sortedForReading())

        // 2) Archivos dentro del repositorio
        val branch = book.extra["branch"] ?: "HEAD"
        val tree = JSONObject(api("repos/$full/git/trees/$branch?recursive=1")).optJSONArray("tree") ?: JSONArray()
        val files = (0 until tree.length()).map { tree.getJSONObject(it) }
            .filter { it.optString("type") == "blob" && isBook(it.optString("path")) }
            .take(12)
            .map { f ->
                val path = f.getString("path")
                val url = "https://raw.githubusercontent.com/$full/$branch/" +
                    path.split('/').joinToString("/") { Http.enc(it).replace("+", "%20") }
                download(path, url)
            }
        return book.copy(formats = files.sortedForReading())
    }

    private fun isBook(name: String) =
        name.lowercase().substringAfterLast('.') in setOf("epub", "pdf", "mobi", "azw3", "fb2", "djvu")

    private fun download(path: String, url: String, mime: String? = null) =
        Download(formatLabel(null, path), url, mime, fileName = path.substringAfterLast('/'))
}
