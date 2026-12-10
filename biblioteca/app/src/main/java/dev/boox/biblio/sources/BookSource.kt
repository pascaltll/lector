package dev.boox.biblio.sources

import dev.boox.biblio.data.Book

/** Una fuente de libros. Para añadir una nueva, implementa esto y regístrala en MainViewModel. */
interface BookSource {
    val id: String
    val name: String
    val description: String

    /** [lang] = código ISO 639-1 ("es") o null para todos. Si la fuente no sabe filtrar, se filtra después. */
    suspend fun search(query: String, lang: String?): List<Book>

    /** true si hace falta una segunda llamada para obtener formatos/descripcion. */
    val needsDetails: Boolean get() = false
    suspend fun details(book: Book): Book = book
}
