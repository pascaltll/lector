package dev.boox.biblio

import android.os.Bundle
import android.view.KeyEvent
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import dev.boox.biblio.ui.App
import dev.boox.biblio.ui.EinkTheme

class MainActivity : ComponentActivity() {
    private val vm: MainViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { EinkTheme(vm.fontScale) { App(vm) } }
    }

    /** Botones físicos de pasar página de la Boox (y volumen) cambian de página de resultados. */
    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        val dir = when (keyCode) {
            KeyEvent.KEYCODE_PAGE_DOWN, KeyEvent.KEYCODE_VOLUME_DOWN -> 1
            KeyEvent.KEYCODE_PAGE_UP, KeyEvent.KEYCODE_VOLUME_UP -> -1
            else -> 0
        }
        if (dir != 0 && vm.screen is Screen.Search && vm.results.isNotEmpty()) {
            vm.turnPage(dir)
            return true
        }
        return super.onKeyDown(keyCode, event)
    }
}
