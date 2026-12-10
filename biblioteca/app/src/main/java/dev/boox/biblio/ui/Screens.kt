package dev.boox.biblio.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.boox.biblio.MainViewModel
import dev.boox.biblio.Screen
import dev.boox.biblio.data.Book
import dev.boox.biblio.data.Downloader
import dev.boox.biblio.data.LANGUAGES

@Composable
fun App(vm: MainViewModel) {
    BackHandler(enabled = vm.screen !is Screen.Search) { vm.back() }
    Box(Modifier.fillMaxSize().padding(horizontal = 20.dp, vertical = 16.dp)) {
        when (val s = vm.screen) {
            Screen.Search -> SearchScreen(vm)
            is Screen.Detail -> DetailScreen(vm, vm.detail ?: s.book)
            Screen.Settings -> SettingsScreen(vm)
        }
    }
}

@Composable
private fun Header(title: String, left: (@Composable () -> Unit)? = null, right: (@Composable () -> Unit)? = null) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        left?.let { it(); Spacer(Modifier.width(12.dp)) }
        Text(title, fontSize = 26.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
        right?.invoke()
    }
}

// ---------------------------------------------------------------- Búsqueda

@Composable
fun SearchScreen(vm: MainViewModel) {
    val focus = LocalFocusManager.current
    val kb = LocalSoftwareKeyboardController.current
    val doSearch: () -> Unit = { vm.search(); focus.clearFocus(); kb?.hide() }

    Column(Modifier.fillMaxSize()) {
        Header("Biblioteca", right = { EButton("Ajustes") { vm.openSettings() } })
        Spacer(Modifier.height(14.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            EField(
                vm.query, { vm.query = it }, "Título, autor o tema…",
                Modifier.weight(1f), imeAction = ImeAction.Search, onAction = doSearch,
            )
            Spacer(Modifier.width(10.dp))
            EButton("Buscar", filled = true, onClick = doSearch)
        }
        Spacer(Modifier.height(10.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("Idioma:", fontSize = 15.sp, fontFamily = FontFamily.SansSerif, color = Gray)
            LANGUAGES.forEach { (code, label) ->
                Chip(label, selected = vm.lang == code) { vm.changeLang(code) }
            }
        }
        Spacer(Modifier.height(10.dp))
        SourceStatus(vm)
        Spacer(Modifier.height(8.dp))
        Rule()

        val results = vm.results
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
            val rowH = (96 * vm.fontScale).dp
            val per = maxOf(1, (maxHeight / rowH).toInt())
            LaunchedEffect(per) { vm.perPage = per }
            when {
                vm.lastQuery.isEmpty() -> EmptyHint(vm)
                results.isEmpty() && vm.loading.isNotEmpty() -> Centered("Buscando…")
                results.isEmpty() -> Centered("Sin resultados para «${vm.lastQuery}»")
                else -> Column {
                    results.drop(vm.page * per).take(per).forEach { b ->
                        BookRow(vm, b, Modifier.height(rowH))
                    }
                }
            }
        }

        if (results.isNotEmpty()) {
            Rule()
            Spacer(Modifier.height(10.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                EButton("‹ Anterior", enabled = vm.page > 0) { vm.turnPage(-1) }
                Text(
                    "Página ${vm.page + 1} de ${vm.pageCount}",
                    modifier = Modifier.weight(1f), fontFamily = FontFamily.SansSerif,
                    textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                )
                EButton("Siguiente ›", enabled = vm.page < vm.pageCount - 1) { vm.turnPage(1) }
            }
        }
    }
}

@Composable
private fun SourceStatus(vm: MainViewModel) {
    if (vm.lastQuery.isEmpty()) return
    val parts = vm.allSources.filter { vm.isEnabled(it.id) }.map { s ->
        val st = when {
            s.id in vm.loading -> "…"
            vm.errors[s.id] != null -> "✕"
            else -> (vm.resultsBySource[s.id]?.size ?: 0).toString()
        }
        "${s.name} $st"
    }
    Text(parts.joinToString("   ·   "), fontSize = 14.sp, fontFamily = FontFamily.SansSerif, color = Gray)
    if (vm.errors.isNotEmpty()) {
        Text(
            vm.errors.entries.joinToString("\n") { "${vm.sourceName(it.key)}: ${it.value}" },
            fontSize = 13.sp, fontFamily = FontFamily.SansSerif, color = Gray,
        )
    }
}

@Composable
private fun BookRow(vm: MainViewModel, b: Book, modifier: Modifier) {
    Column(modifier.fillMaxWidth().tap { vm.openBook(b) }) {
        Row(Modifier.weight(1f).padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Cover(b.coverUrl, b.title, 52.dp, 76.dp)
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                Text(b.title, fontSize = 18.sp, fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis, lineHeight = 22.sp)
                if (b.authors.isNotBlank()) Text(b.authors, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                val meta = listOfNotNull(
                    vm.sourceName(b.sourceId), b.year,
                    b.formats.map { it.label }.distinct().joinToString(" ").ifBlank { null },
                )
                Text(meta.joinToString("  ·  "), fontSize = 13.sp, fontFamily = FontFamily.SansSerif, color = Gray, maxLines = 1)
            }
        }
        Rule()
    }
}

@Composable
private fun EmptyHint(vm: MainViewModel) {
    Column(Modifier.fillMaxSize().padding(top = 24.dp)) {
        Text("Busca en todas tus fuentes a la vez:", fontWeight = FontWeight.Bold)
        Spacer(Modifier.height(8.dp))
        vm.allSources.forEach { s ->
            val on = if (vm.isEnabled(s.id)) "•" else "○"
            Text("$on  ${s.name} — ${s.description}", fontSize = 15.sp, modifier = Modifier.padding(vertical = 3.dp))
        }
        Spacer(Modifier.height(16.dp))
        Text(
            "Usa los botones físicos de la Boox para pasar de página. Los libros se guardan en Download/${Downloader.FOLDER}. " +
                "En Ajustes puedes añadir catálogos OPDS (por ejemplo tu Calibre).",
            fontSize = 14.sp, color = Gray, fontFamily = FontFamily.SansSerif,
        )
    }
}

@Composable
private fun Centered(text: String) {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { Text(text, fontSize = 18.sp) }
}

// ---------------------------------------------------------------- Detalle

@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
fun DetailScreen(vm: MainViewModel, b: Book) {
    Column(Modifier.fillMaxSize()) {
        Header(vm.sourceName(b.sourceId), left = { EButton("‹ Volver") { vm.back() } })
        Spacer(Modifier.height(12.dp))
        Rule()
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(top = 16.dp)) {
            Row {
                Cover(b.coverUrl, b.title, 120.dp, 180.dp)
                Spacer(Modifier.width(18.dp))
                Column(Modifier.weight(1f)) {
                    Text(b.title, fontSize = 24.sp, fontWeight = FontWeight.Bold, lineHeight = 29.sp)
                    Spacer(Modifier.height(6.dp))
                    if (b.authors.isNotBlank()) Text(b.authors, fontSize = 18.sp)
                    Spacer(Modifier.height(6.dp))
                    val meta = listOfNotNull(b.year, b.language?.let { "Idioma: $it" })
                    if (meta.isNotEmpty()) Text(meta.joinToString("  ·  "), fontSize = 14.sp, color = Gray, fontFamily = FontFamily.SansSerif)
                }
            }
            Spacer(Modifier.height(20.dp))
            Text("Descargar", fontSize = 20.sp, fontWeight = FontWeight.Bold)
            Spacer(Modifier.height(8.dp))
            when {
                vm.detailLoading -> Text("Buscando formatos disponibles…", color = Gray)
                b.formats.isEmpty() -> Text(vm.detailError ?: "No hay archivos descargables.", color = Gray)
                else -> FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    b.formats.forEach { d ->
                        val st = vm.downloads[d.url]
                        when {
                            st == null -> EButton("↓ ${d.display}") { vm.download(b, d) }
                            st.error != null -> EButton("${d.display}: reintentar") { vm.download(b, d) }
                            st.done -> EButton("Abrir ${d.display}", filled = true) { vm.openDownload(st.id) }
                            else -> EButton("${d.display} ${st.progress}%", enabled = false) {}
                        }
                    }
                }
            }
            vm.downloads.values.firstOrNull { it.error != null }?.let {
                Text(it.error!!, color = Gray, fontSize = 14.sp, modifier = Modifier.padding(top = 6.dp))
            }
            vm.message?.let { Text(it, color = Gray, fontSize = 14.sp, modifier = Modifier.padding(top = 6.dp)) }
            if (!b.description.isNullOrBlank()) {
                Spacer(Modifier.height(20.dp))
                Text("Descripción", fontSize = 20.sp, fontWeight = FontWeight.Bold)
                Spacer(Modifier.height(6.dp))
                Text(b.description, fontSize = 17.sp, lineHeight = 25.sp)
            }
            Spacer(Modifier.height(24.dp))
        }
    }
}

// ---------------------------------------------------------------- Ajustes

@Composable
fun SettingsScreen(vm: MainViewModel) {
    var name by remember { mutableStateOf("") }
    var url by remember { mutableStateOf("") }
    var err by remember { mutableStateOf<String?>(null) }

    Column(Modifier.fillMaxSize()) {
        Header("Ajustes", left = { EButton("‹ Volver") { vm.back() } })
        Spacer(Modifier.height(12.dp))
        Rule()
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(top = 16.dp)) {
            Text("Tamaño de letra", fontSize = 20.sp, fontWeight = FontWeight.Bold)
            Spacer(Modifier.height(8.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                EButton("A−") { vm.changeFontScale(-0.1f) }
                Text("${(vm.fontScale * 100).toInt()} %", modifier = Modifier.padding(horizontal = 18.dp), fontFamily = FontFamily.SansSerif)
                EButton("A+") { vm.changeFontScale(0.1f) }
            }

            Spacer(Modifier.height(24.dp))
            Text("Fuentes", fontSize = 20.sp, fontWeight = FontWeight.Bold)
            Spacer(Modifier.height(4.dp))
            vm.allSources.forEach { s ->
                Row(
                    Modifier.fillMaxWidth().tap { vm.toggleSource(s.id) }.padding(vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(if (vm.isEnabled(s.id)) "☑" else "☐", fontSize = 26.sp)
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Text(s.name, fontWeight = FontWeight.Bold)
                        Text(s.description, fontSize = 14.sp, color = Gray, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    vm.catalogs.firstOrNull { "opds:${it.url}" == s.id }?.let { c ->
                        EButton("Quitar") { vm.removeCatalog(c) }
                    }
                }
                Rule()
            }

            Spacer(Modifier.height(24.dp))
            GithubTokenSection(vm)

            Spacer(Modifier.height(24.dp))
            Text("Añadir catálogo OPDS", fontSize = 20.sp, fontWeight = FontWeight.Bold)
            Text(
                "Calibre (http://IP:8080/opds), Kavita, Komga, Calibre-Web, bibliotecas públicas…",
                fontSize = 14.sp, color = Gray, fontFamily = FontFamily.SansSerif,
            )
            Spacer(Modifier.height(10.dp))
            EField(name, { name = it }, "Nombre (opcional)", Modifier.fillMaxWidth(), imeAction = ImeAction.Next)
            Spacer(Modifier.height(10.dp))
            EField(url, { url = it }, "URL del catálogo", Modifier.fillMaxWidth(), keyboardType = KeyboardType.Uri)
            Spacer(Modifier.height(10.dp))
            EButton("Añadir", filled = true) {
                err = vm.addCatalog(name, url)
                if (err == null) { name = ""; url = "" }
            }
            err?.let { Text(it, color = Gray, modifier = Modifier.padding(top = 6.dp)) }
            Spacer(Modifier.height(24.dp))
        }
    }
}

@Composable
private fun GithubTokenSection(vm: MainViewModel) {
    var token by remember { mutableStateOf(vm.githubToken) }
    var saved by remember { mutableStateOf(false) }
    Text("Token de GitHub (opcional)", fontSize = 20.sp, fontWeight = FontWeight.Bold)
    Text(
        "Sin token GitHub permite solo 60 consultas por hora. Crea uno en github.com → Settings → " +
            "Developer settings → Personal access tokens (sin ningún permiso marcado).",
        fontSize = 14.sp, color = Gray, fontFamily = FontFamily.SansSerif,
    )
    Spacer(Modifier.height(10.dp))
    Row(verticalAlignment = Alignment.CenterVertically) {
        EField(token, { token = it; saved = false }, "ghp_…", Modifier.weight(1f), secret = true)
        Spacer(Modifier.width(10.dp))
        EButton(if (saved) "Guardado" else "Guardar", filled = !saved) { vm.saveGithubToken(token); saved = true }
    }
}
