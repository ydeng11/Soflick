package com.ihelio.soflick.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.unit.dp

// The shapes Material has no match for: SF Symbols are not available on Android, so these are drawn by hand.
object SoflickIcons {
    private fun icon(name: String, evenOdd: Boolean = false, build: androidx.compose.ui.graphics.vector.PathBuilder.() -> Unit): ImageVector =
        ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f)
            .path(fill = SolidColor(Color.Black), pathFillType = if (evenOdd) PathFillType.EvenOdd else PathFillType.NonZero, pathBuilder = build)
            .build()

    /** cursorarrow: the pointer arrow of a mouse. */
    val Cursor by lazy {
        icon("Cursor") {
            moveTo(6f, 3f); lineTo(6f, 20f); lineTo(10.2f, 15.8f); lineTo(13f, 22f); lineTo(15.6f, 20.8f)
            lineTo(12.9f, 14.7f); lineTo(18.5f, 14.7f); close()
        }
    }

    /** playpause.fill: a triangle beside a pause. */
    val PlayPause by lazy {
        icon("PlayPause") {
            moveTo(1.5f, 5f); lineTo(11f, 12f); lineTo(1.5f, 19f); close()
            moveTo(13f, 5f); horizontalLineTo(17f); verticalLineTo(19f); horizontalLineTo(13f); close()
            moveTo(19f, 5f); horizontalLineTo(23f); verticalLineTo(19f); horizontalLineTo(19f); close()
        }
    }

    /** cable.connector: a plug with its cable. */
    val Cable by lazy {
        icon("Cable") {
            moveTo(10f, 2f); horizontalLineTo(14f); verticalLineTo(5f); horizontalLineTo(10f); close()
            moveTo(8f, 6f); horizontalLineTo(16f); verticalLineTo(13f); quadTo(16f, 15f, 14f, 15f); horizontalLineTo(10f); quadTo(8f, 15f, 8f, 13f); close()
            moveTo(11f, 15.5f); horizontalLineTo(13f); verticalLineTo(22f); horizontalLineTo(11f); close()
        }
    }

    /** film.stack: a frame of film in front of a second one. */
    val FilmStack by lazy {
        icon("FilmStack", evenOdd = true) {
            moveTo(5f, 3f); horizontalLineTo(19f); verticalLineTo(4.8f); horizontalLineTo(5f); close()
            moveTo(3f, 6.5f); horizontalLineTo(21f); verticalLineTo(21f); horizontalLineTo(3f); close()
            moveTo(6f, 9.5f); verticalLineTo(18f); horizontalLineTo(18f); verticalLineTo(9.5f); close()
        }
    }

    /** play.display: a monitor with a play triangle. */
    val PlayDisplay by lazy {
        icon("PlayDisplay", evenOdd = true) {
            moveTo(3f, 4f); horizontalLineTo(21f); verticalLineTo(17f); horizontalLineTo(3f); close()
            moveTo(5f, 6f); verticalLineTo(15f); horizontalLineTo(19f); verticalLineTo(6f); close()
            moveTo(8f, 19.2f); horizontalLineTo(16f); verticalLineTo(21f); horizontalLineTo(8f); close()
            moveTo(10f, 8f); lineTo(15f, 10.5f); lineTo(10f, 13f); close()
        }
    }

    /** app.fill: the stand-in for an app with no known icon. */
    val App by lazy {
        icon("App") {
            moveTo(8f, 3.5f); horizontalLineTo(16f); quadTo(20.5f, 3.5f, 20.5f, 8f); verticalLineTo(16f)
            quadTo(20.5f, 20.5f, 16f, 20.5f); horizontalLineTo(8f); quadTo(3.5f, 20.5f, 3.5f, 16f); verticalLineTo(8f); quadTo(3.5f, 3.5f, 8f, 3.5f); close()
        }
    }
}
