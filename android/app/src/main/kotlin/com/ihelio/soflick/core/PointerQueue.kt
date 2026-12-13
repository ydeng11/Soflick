package com.ihelio.soflick.core

import java.math.BigDecimal

sealed interface PointerCommand {
    data class Move(val dx: Double, val dy: Double) : PointerCommand
    data class Scroll(val steps: Int) : PointerCommand
    data object Click : PointerCommand
    data class Button(val button: RemoteButton) : PointerCommand

    companion object {
        const val EDGE_VERTICAL = 0.22
        const val EDGE_HORIZONTAL = 0.18

        /** A tap at a point on the cursor pad, in 0...1 coordinates: edge bands are arrow keys, the center clicks. */
        fun tap(x: Double, y: Double): PointerCommand = when {
            y < EDGE_VERTICAL -> Button(RemoteButton.Up)
            y > 1 - EDGE_VERTICAL -> Button(RemoteButton.Down)
            x < EDGE_HORIZONTAL -> Button(RemoteButton.Left)
            x > 1 - EDGE_HORIZONTAL -> Button(RemoteButton.Right)
            else -> Click
        }
    }
}

class PointerQueue {
    private val pending = ArrayDeque<PointerCommand>()

    fun append(command: PointerCommand) {
        when (command) {
            is PointerCommand.Move -> {
                if (command.dx == 0.0 && command.dy == 0.0) return
                // Combine unsent motion, but preserve the location of every click.
                val last = pending.lastOrNull()
                if (last is PointerCommand.Move) {
                    pending.removeLast()
                    val dx = last.dx + command.dx
                    val dy = last.dy + command.dy
                    if (dx != 0.0 || dy != 0.0) pending.addLast(PointerCommand.Move(dx, dy))
                    return
                }
            }
            is PointerCommand.Scroll -> {
                if (command.steps == 0) return
                val last = pending.lastOrNull()
                if (last is PointerCommand.Scroll && Integer.signum(last.steps) == Integer.signum(command.steps)) {
                    pending[pending.lastIndex] = PointerCommand.Scroll(last.steps + command.steps)
                    return
                }
            }
            else -> {}
        }
        pending.addLast(command)
    }

    fun nextFrame(): String? = when (val command = pending.removeFirstOrNull()) {
        null -> null
        is PointerCommand.Move -> "type:move\ndx:${number(command.dx)}\ndy:${number(command.dy)}\ndown:0\n\n"
        is PointerCommand.Scroll -> "type:scroll\ndx:0\ndy:${command.steps}\n\n"
        PointerCommand.Click -> "type:click\n\n"
        is PointerCommand.Button -> command.button.frame
    }

    // Double.toString switches to exponent notation for tiny or huge values, which the TV cannot read.
    private fun number(value: Double): String {
        val text = BigDecimal.valueOf(value).toPlainString()
        return if ('.' in text) text else "$text.0"
    }
}
