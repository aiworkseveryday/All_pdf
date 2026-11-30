package com.aiworkseveryday.paperpen

import android.graphics.PointF
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.util.Matrix

/**
 * Maps between PDF user space and "display space": points, top-left origin,
 * the crop box with the page rotation applied — the same space the viewer shows.
 */
class PageGeometry(page: PDPage) {
    private val llx: Float
    private val lly: Float
    private val urx: Float
    private val ury: Float
    val rotation: Int
    val width: Float
    val height: Float

    init {
        val box = page.cropBox
        llx = box.lowerLeftX; lly = box.lowerLeftY
        urx = box.upperRightX; ury = box.upperRightY
        rotation = ((page.rotation % 360) + 360) % 360
        val w = urx - llx; val h = ury - lly
        if (rotation == 90 || rotation == 270) { width = h; height = w } else { width = w; height = h }
    }

    fun toDisplay(p: PointF): PointF = when (rotation) {
        90 -> PointF(p.y - lly, p.x - llx)
        180 -> PointF(urx - p.x, p.y - lly)
        270 -> PointF(ury - p.y, urx - p.x)
        else -> PointF(p.x - llx, ury - p.y)
    }

    /** Matrix taking display coordinates to user space (use with `cm`). */
    fun displayToUser(): Matrix = when (rotation) {
        90 -> Matrix(0f, 1f, 1f, 0f, llx, lly)
        180 -> Matrix(-1f, 0f, 0f, 1f, urx, lly)
        270 -> Matrix(0f, -1f, -1f, 0f, urx, ury)
        else -> Matrix(1f, 0f, 0f, -1f, llx, ury)
    }
}
