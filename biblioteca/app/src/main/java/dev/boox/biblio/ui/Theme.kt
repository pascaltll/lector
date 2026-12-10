package dev.boox.biblio.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.LocalRippleConfiguration
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage

val Ink = Color.Black
val Paper = Color.White
val Gray = Color(0xFF555555)
val Shape = RoundedCornerShape(6.dp)

/** Tema para e-ink: blanco y negro puro, sin ondas (ripple), serif para lectura. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun EinkTheme(fontScale: Float, content: @Composable () -> Unit) {
    val d = LocalDensity.current
    MaterialTheme(
        colorScheme = lightColorScheme(
            primary = Ink, onPrimary = Paper, secondary = Ink, onSecondary = Paper,
            background = Paper, onBackground = Ink, surface = Paper, onSurface = Ink, outline = Ink,
        ),
    ) {
        CompositionLocalProvider(
            LocalRippleConfiguration provides null,
            LocalDensity provides Density(d.density, d.fontScale * fontScale),
            LocalTextStyle provides TextStyle(color = Ink, fontFamily = FontFamily.Serif, fontSize = 17.sp),
        ) {
            Surface(color = Paper, contentColor = Ink, modifier = Modifier.fillMaxSize()) { content() }
        }
    }
}

/** Click sin ninguna animación (cada animación provoca refrescos en e-ink). */
fun Modifier.tap(onClick: () -> Unit): Modifier =
    clickable(interactionSource = null, indication = null, onClick = onClick)

@Composable
fun EButton(
    text: String,
    modifier: Modifier = Modifier,
    filled: Boolean = false,
    enabled: Boolean = true,
    onClick: () -> Unit,
) {
    val fg = when { filled -> Paper; enabled -> Ink; else -> Gray }
    Box(
        modifier
            .heightIn(min = 48.dp)
            .background(if (filled) Ink else Paper, Shape)
            .border(2.dp, if (enabled) Ink else Gray, Shape)
            .then(if (enabled) Modifier.tap(onClick) else Modifier)
            .padding(horizontal = 16.dp, vertical = 10.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(text, color = fg, fontWeight = FontWeight.Bold, fontFamily = FontFamily.SansSerif, fontSize = 16.sp, maxLines = 1)
    }
}

/** Botón pequeño tipo "pastilla" para selecciones (idioma, etc.). */
@Composable
fun Chip(text: String, selected: Boolean, onClick: () -> Unit) {
    Box(
        Modifier
            .heightIn(min = 40.dp)
            .background(if (selected) Ink else Paper, RoundedCornerShape(20.dp))
            .border(if (selected) 2.dp else 1.dp, Ink, RoundedCornerShape(20.dp))
            .tap(onClick)
            .padding(horizontal = 14.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text, color = if (selected) Paper else Ink, fontFamily = FontFamily.SansSerif, fontSize = 15.sp,
            fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal, maxLines = 1,
        )
    }
}

@Composable
fun EField(
    value: String,
    onChange: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier,
    imeAction: ImeAction = ImeAction.Done,
    keyboardType: KeyboardType = KeyboardType.Text,
    secret: Boolean = false,
    onAction: () -> Unit = {},
) {
    val style = TextStyle(fontSize = 18.sp, color = Ink, fontFamily = FontFamily.SansSerif)
    BasicTextField(
        value = value,
        onValueChange = onChange,
        singleLine = true,
        textStyle = style,
        cursorBrush = SolidColor(Ink),
        visualTransformation = if (secret) PasswordVisualTransformation() else VisualTransformation.None,
        keyboardOptions = KeyboardOptions(imeAction = imeAction, keyboardType = keyboardType),
        keyboardActions = KeyboardActions(onAny = { onAction() }),
        modifier = modifier.border(2.dp, Ink, Shape).padding(horizontal = 12.dp, vertical = 12.dp),
        decorationBox = { inner ->
            Box {
                if (value.isEmpty()) Text(placeholder, style = style.copy(color = Gray))
                inner()
            }
        },
    )
}

@Composable
fun Rule(modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().height(1.dp).background(Ink))
}

@Composable
fun Cover(url: String?, title: String, w: Dp, h: Dp) {
    Box(Modifier.size(w, h).border(1.dp, Ink), contentAlignment = Alignment.Center) {
        Text(title.trim().take(1).uppercase(), fontSize = 28.sp, color = Gray)
        if (url != null) {
            AsyncImage(
                model = url, contentDescription = null, contentScale = ContentScale.Crop,
                modifier = Modifier.matchParentSize(),
            )
        }
    }
}
