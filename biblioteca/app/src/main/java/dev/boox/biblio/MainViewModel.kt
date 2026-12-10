package dev.boox.biblio

import android.app.Application
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import dev.boox.biblio.data.Book
import dev.boox.biblio.data.DlState
import dev.boox.biblio.data.Download
import dev.boox.biblio.data.Downloader
import dev.boox.biblio.data.OpdsCatalog
import dev.boox.biblio.data.Prefs
import dev.boox.biblio.data.matchesLang
import dev.boox.biblio.sources.ArxivSource
import dev.boox.biblio.sources.BookSource
import dev.boox.biblio.sources.GitHubSource
import dev.boox.biblio.sources.GutenbergSource
import dev.boox.biblio.sources.OpdsSource
import dev.boox.biblio.sources.OpenLibrarySource
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

sealed interface Screen {
    data object Search : Screen
    data class Detail(val book: Book) : Screen
    data object Settings : Screen
}

class MainViewModel(app: Application) : AndroidViewModel(app) {
    private val prefs = Prefs(app)
    private val downloader = Downloader(app)
    private val builtins: List<BookSource> =
        listOf(GutenbergSource(), OpenLibrarySource(), GitHubSource { prefs.githubToken }, ArxivSource())
    private val opdsCache = mutableMapOf<String, OpdsSource>()

    var screen by mutableStateOf<Screen>(Screen.Search); private set
    var query by mutableStateOf("")
    var lastQuery by mutableStateOf(""); private set
    val resultsBySource = mutableStateMapOf<String, List<Book>>()
    val errors = mutableStateMapOf<String, String>()
    val loading = mutableStateListOf<String>()
    var page by mutableIntStateOf(0); private set
    var perPage by mutableIntStateOf(5)

    var detail by mutableStateOf<Book?>(null); private set
    var detailLoading by mutableStateOf(false); private set
    var detailError by mutableStateOf<String?>(null); private set
    val downloads = mutableStateMapOf<String, DlState>()
    var message by mutableStateOf<String?>(null)

    var fontScale by mutableFloatStateOf(prefs.fontScale); private set
    var catalogs by mutableStateOf(prefs.catalogs); private set
    var disabled by mutableStateOf(prefs.disabled); private set
    var lang by mutableStateOf(prefs.lang); private set
    var githubToken by mutableStateOf(prefs.githubToken); private set

    val allSources: List<BookSource>
        get() = builtins + catalogs.map { c -> opdsCache.getOrPut(c.url) { OpdsSource(c) } }

    fun sourceName(id: String) = allSources.firstOrNull { it.id == id }?.name ?: id
    fun isEnabled(id: String) = id !in disabled

    /** Resultados intercalados entre fuentes para que se vea variedad desde la primera página. */
    val results: List<Book> by derivedStateOf {
        val lists = allSources.mapNotNull { resultsBySource[it.id] }
        buildList {
            var i = 0
            while (true) {
                var any = false
                for (l in lists) if (i < l.size) { add(l[i]); any = true }
                if (!any) break
                i++
            }
        }
    }

    val pageCount: Int get() = maxOf(1, (results.size + perPage - 1) / perPage)

    fun turnPage(dir: Int) {
        page = (page + dir).coerceIn(0, pageCount - 1)
    }

    private var searchJob: Job? = null
    private var generation = 0

    fun search() {
        val q = query.trim()
        if (q.isEmpty()) return
        searchJob?.cancel()
        val gen = ++generation
        resultsBySource.clear(); errors.clear(); loading.clear()
        page = 0; lastQuery = q
        val active = allSources.filter { isEnabled(it.id) }
        val l = lang.ifEmpty { null }
        searchJob = viewModelScope.launch {
            active.forEach { s ->
                launch {
                    loading.add(s.id)
                    try {
                        val r = s.search(q, l).filter { it.matchesLang(l) }
                        if (gen == generation) resultsBySource[s.id] = r
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        if (gen == generation) errors[s.id] = e.message ?: e.javaClass.simpleName
                    } finally {
                        if (gen == generation) loading.remove(s.id)
                    }
                }
            }
        }
    }

    fun openBook(b: Book) {
        screen = Screen.Detail(b)
        detail = b; detailError = null; detailLoading = false
        val src = allSources.firstOrNull { it.id == b.sourceId } ?: return
        if (!src.needsDetails) return
        detailLoading = true
        viewModelScope.launch {
            try {
                val d = src.details(b)
                if ((screen as? Screen.Detail)?.book == b) detail = d
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                detailError = e.message ?: e.javaClass.simpleName
            } finally {
                detailLoading = false
            }
        }
    }

    fun openSettings() { screen = Screen.Settings }

    fun back() { screen = Screen.Search }

    fun download(book: Book, d: Download) {
        val id = try {
            downloader.enqueue(book, d)
        } catch (e: Exception) {
            downloads[d.url] = DlState(-1, error = e.message ?: "Error"); return
        }
        downloads[d.url] = DlState(id)
        viewModelScope.launch {
            while (true) {
                delay(1500)
                val st = downloader.query(id) ?: DlState(id, error = "Cancelada")
                downloads[d.url] = st
                if (st.done || st.error != null) break
            }
        }
    }

    fun openDownload(id: Long) { message = downloader.open(id) }

    // --- Ajustes ---
    fun changeFontScale(delta: Float) {
        fontScale = (fontScale + delta).coerceIn(0.8f, 1.6f)
        prefs.fontScale = fontScale
    }

    fun changeLang(code: String) {
        lang = code
        prefs.lang = code
        if (lastQuery.isNotEmpty()) { query = lastQuery; search() }
    }

    fun saveGithubToken(t: String) {
        githubToken = t.trim()
        prefs.githubToken = githubToken
    }

    fun toggleSource(id: String) {
        disabled = if (id in disabled) disabled - id else disabled + id
        prefs.disabled = disabled
    }

    fun addCatalog(name: String, url: String): String? {
        var u = url.trim()
        if (u.isEmpty()) return "Falta la URL"
        if (!u.startsWith("http://") && !u.startsWith("https://")) u = "https://$u"
        if (catalogs.any { it.url == u }) return "Ese catálogo ya existe"
        val n = name.trim().ifBlank { android.net.Uri.parse(u).host ?: u }
        catalogs = catalogs + OpdsCatalog(n, u)
        prefs.catalogs = catalogs
        return null
    }

    fun removeCatalog(c: OpdsCatalog) {
        catalogs = catalogs - c
        opdsCache.remove(c.url)
        prefs.catalogs = catalogs
    }
}
