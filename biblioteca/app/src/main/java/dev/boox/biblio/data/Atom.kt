package dev.boox.biblio.data

import android.util.Xml
import org.xmlpull.v1.XmlPullParser
import java.io.StringReader

data class AtomLink(val rel: String, val href: String, val type: String, val title: String)
data class AtomEntry(
    val id: String,
    val title: String,
    val authors: List<String>,
    val summary: String,
    val published: String,
    val language: String,
    val links: List<AtomLink>,
)
data class AtomFeed(val links: List<AtomLink>, val entries: List<AtomEntry>)

/** Parser tolerante de Atom (sirve para OPDS y arXiv). */
fun parseAtom(xml: String, baseUrl: String): AtomFeed {
    val p = Xml.newPullParser()
    p.setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, false)
    p.setInput(StringReader(xml))

    val feedLinks = mutableListOf<AtomLink>()
    val entries = mutableListOf<AtomEntry>()
    var inEntry = false
    var inAuthor = false
    var id = ""; var title = ""; var summary = ""; var published = ""; var lang = ""
    val authors = mutableListOf<String>()
    val links = mutableListOf<AtomLink>()

    var ev = p.eventType
    while (ev != XmlPullParser.END_DOCUMENT) {
        if (ev == XmlPullParser.START_TAG) {
            val name = p.name.substringAfter(':')
            when {
                name == "entry" -> {
                    inEntry = true
                    id = ""; title = ""; summary = ""; published = ""; lang = ""
                    authors.clear(); links.clear()
                }
                name == "author" -> inAuthor = true
                name == "link" -> {
                    val href = p.getAttributeValue(null, "href")
                    if (href != null) {
                        val l = AtomLink(
                            rel = p.getAttributeValue(null, "rel") ?: "alternate",
                            href = Http.resolve(baseUrl, href),
                            type = p.getAttributeValue(null, "type") ?: "",
                            title = p.getAttributeValue(null, "title") ?: "",
                        )
                        if (inEntry) links.add(l) else feedLinks.add(l)
                    }
                }
                inEntry && inAuthor && name == "name" -> authors.add(readText(p).trim())
                inEntry && !inAuthor && name == "title" -> title = readText(p).trim()
                inEntry && name == "id" -> id = readText(p).trim()
                inEntry && (name == "summary" || name == "content") ->
                    readText(p).let { if (summary.isBlank()) summary = it }
                inEntry && (name == "published" || name == "issued" || name == "date") ->
                    readText(p).let { if (published.isBlank()) published = it.trim() }
                inEntry && name == "language" -> readText(p).let { if (lang.isBlank()) lang = it.trim() }
            }
        } else if (ev == XmlPullParser.END_TAG) {
            when (p.name.substringAfter(':')) {
                "author" -> inAuthor = false
                "entry" -> {
                    inEntry = false
                    entries.add(AtomEntry(id, title, authors.toList(), summary, published, lang, links.toList()))
                }
            }
        }
        ev = p.next()
    }
    return AtomFeed(feedLinks, entries)
}

/** Lee todo el texto de un elemento (aunque tenga hijos, p. ej. content type="xhtml"). */
private fun readText(p: XmlPullParser): String {
    val depth = p.depth
    val sb = StringBuilder()
    while (true) {
        val e = p.next()
        if (e == XmlPullParser.TEXT) sb.append(p.text)
        if ((e == XmlPullParser.END_TAG && p.depth == depth) || e == XmlPullParser.END_DOCUMENT) break
    }
    return sb.toString()
}

/** Devuelve la plantilla de búsqueda Atom de un documento OpenSearch. */
fun parseOpenSearchTemplate(xml: String, baseUrl: String): String? {
    val p = Xml.newPullParser()
    p.setInput(StringReader(xml))
    var fallback: String? = null
    var ev = p.eventType
    while (ev != XmlPullParser.END_DOCUMENT) {
        if (ev == XmlPullParser.START_TAG && p.name.substringAfter(':') == "Url") {
            val t = p.getAttributeValue(null, "template")
            val type = p.getAttributeValue(null, "type") ?: ""
            if (t != null) {
                if ("atom" in type) return Http.resolve(baseUrl, t)
                if (fallback == null) fallback = Http.resolve(baseUrl, t)
            }
        }
        ev = p.next()
    }
    return fallback
}
