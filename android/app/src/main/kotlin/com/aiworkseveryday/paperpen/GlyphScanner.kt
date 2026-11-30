package com.aiworkseveryday.paperpen

import com.tom_roush.pdfbox.contentstream.PDFStreamEngine
import com.tom_roush.pdfbox.contentstream.operator.DrawObject
import com.tom_roush.pdfbox.contentstream.operator.Operator
import com.tom_roush.pdfbox.contentstream.operator.color.*
import com.tom_roush.pdfbox.contentstream.operator.state.*
import com.tom_roush.pdfbox.contentstream.operator.text.*
import com.tom_roush.pdfbox.cos.COSBase
import com.tom_roush.pdfbox.cos.COSName
import com.tom_roush.pdfbox.pdmodel.PDResources
import com.tom_roush.pdfbox.pdmodel.graphics.image.PDImageXObject
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.font.PDFont
import com.tom_roush.pdfbox.pdmodel.graphics.form.PDFormXObject
import com.tom_roush.pdfbox.pdmodel.graphics.form.PDTransparencyGroup
import com.tom_roush.pdfbox.util.Matrix
import com.tom_roush.pdfbox.util.Vector
import java.io.ByteArrayInputStream

/**
 * One glyph drawn on the page, plus where it came from in the content stream:
 * the [op]-th operator of the page, its [str]-th string operand, its [idx]-th code.
 * Glyphs drawn inside form XObjects have depth > 0 and can't be rewritten.
 */
class GlyphRef(
    val op: Int,
    val str: Int,
    val idx: Int,
    val depth: Int,
    val font: PDFont,
    val code: Int,
    val bytes: ByteArray,
    val unicode: String?,
    val trm: Matrix,
    /** TJ adjustment (thousandths) that reproduces this glyph's advance when it is removed. */
    val removeAdjust: Float,
    val fontSize: Float,
    val charSpacing: Float,
    val wordSpacing: Float,
    val color: Int,
    val advance: Float,
) {
    // Display-space geometry (points, top-left origin, page rotation applied).
    var x = 0f; var y = 0f; var w = 0f; var h = 0f
    var baseline = 0f
    var size = 0f
    var horizontal = false
}

/** A picture drawn on the page: [ctm] maps its unit square to user space. */
class ImageRef(val depth: Int, val name: COSName, val ctm: Matrix, val resources: PDResources, val image: PDImageXObject)

class GlyphScanner(private val geo: PageGeometry) : PDFStreamEngine() {
    val glyphs = ArrayList<GlyphRef>()
    val images = ArrayList<ImageRef>()
    private var opIndex = -1
    private var depth = 0
    private var strIndex = -1
    private var glyphIdx = 0
    private val pending = ArrayDeque<ByteArray>()

    init {
        addOperator(BeginText()); addOperator(EndText())
        addOperator(SetGraphicsStateParameters())
        addOperator(Save()); addOperator(Restore()); addOperator(Concatenate())
        addOperator(NextLine()); addOperator(SetCharSpacing()); addOperator(MoveText())
        addOperator(MoveTextSetLeading()); addOperator(SetFontAndSize()); addOperator(ShowText())
        addOperator(ShowTextAdjusted()); addOperator(SetTextLeading()); addOperator(SetMatrix())
        addOperator(SetTextRenderingMode()); addOperator(SetTextRise()); addOperator(SetWordSpacing())
        addOperator(SetTextHorizontalScaling()); addOperator(ShowTextLine())
        addOperator(ShowTextLineAndSpace()); addOperator(DrawObject())
        addOperator(SetNonStrokingColorSpace()); addOperator(SetNonStrokingColor())
        addOperator(SetNonStrokingColorN()); addOperator(SetNonStrokingDeviceRGBColor())
        addOperator(SetNonStrokingDeviceGrayColor()); addOperator(SetNonStrokingDeviceCMYKColor())
        addOperator(SetStrokingColorSpace()); addOperator(SetStrokingColor())
        addOperator(SetStrokingColorN()); addOperator(SetStrokingDeviceRGBColor())
        addOperator(SetStrokingDeviceGrayColor()); addOperator(SetStrokingDeviceCMYKColor())
    }

    /** >0 while an operator runs. PDFBox runs T*, ', " and TD by calling other operators,
     *  and those inner calls must not count as operators of the content stream. */
    private var nested = 0

    override fun processOperator(operator: Operator, operands: List<COSBase>) {
        if (nested > 0) {
            super.processOperator(operator, operands)
            return
        }
        if (depth == 0) {
            opIndex++
            strIndex = -1
        }
        nested++
        try { runOperator(operator, operands) } finally { nested-- }
    }

    private fun runOperator(operator: Operator, operands: List<COSBase>) {
        if (operator.name == "Do") {
            val n = operands.firstOrNull() as? COSName
            val res = resources
            if (n != null && res != null) {
                val xo = try { res.getXObject(n) } catch (e: Exception) { null }
                if (xo is PDImageXObject) images.add(ImageRef(depth, n, graphicsState.currentTransformationMatrix.clone(), res, xo))
            }
        }
        super.processOperator(operator, operands)
    }

    override fun showForm(form: PDFormXObject) {
        depth++
        val saved = nested
        nested = 0
        try { super.showForm(form) } finally { depth--; nested = saved }
    }

    override fun showTransparencyGroup(form: PDTransparencyGroup) {
        depth++
        val saved = nested
        nested = 0
        try { super.showTransparencyGroup(form) } finally { depth--; nested = saved }
    }

    override fun showText(string: ByteArray) {
        if (depth == 0) {
            strIndex++
            glyphIdx = 0
        }
        pending.clear()
        val font = graphicsState.textState.font
        if (font != null) {
            val input = ByteArrayInputStream(string)
            while (input.available() > 0) {
                val before = input.available()
                val start = string.size - before
                font.readCode(input)
                val len = before - input.available()
                if (len <= 0) break
                pending.addLast(string.copyOfRange(start, start + len))
            }
        }
        super.showText(string)
    }

    override fun showGlyph(
        textRenderingMatrix: Matrix,
        font: PDFont,
        code: Int,
        unicode: String?,
        displacement: Vector,
    ) {
        val bytes = pending.removeFirstOrNull() ?: ByteArray(0)
        val ts = graphicsState.textState
        val tfs = ts.fontSize
        val tc = ts.characterSpacing
        val tw = if (bytes.size == 1 && code == 32) ts.wordSpacing else 0f
        val adjust = displacement.x * 1000f + if (tfs != 0f) (tc + tw) * 1000f / tfs else 0f
        val color = try {
            graphicsState.nonStrokingColor.toRGB()
        } catch (e: Exception) { 0 }
        val g = GlyphRef(
            op = opIndex, str = strIndex, idx = glyphIdx, depth = depth,
            font = font, code = code, bytes = bytes, unicode = unicode,
            trm = textRenderingMatrix.clone(), removeAdjust = adjust,
            fontSize = tfs, charSpacing = tc, wordSpacing = ts.wordSpacing,
            color = color, advance = displacement.x,
        )
        layout(g)
        glyphs.add(g)
        if (depth == 0) glyphIdx++
    }

    private fun layout(g: GlyphRef) {
        val m = g.trm
        val o = geo.toDisplay(m.transformPoint(0f, 0f))
        val r = geo.toDisplay(m.transformPoint(1f, 0f))
        val u = geo.toDisplay(m.transformPoint(0f, 1f))
        val rx = r.x - o.x; val ry = r.y - o.y
        val ux = u.x - o.x; val uy = u.y - o.y
        val desc = g.font.fontDescriptor
        var asc = (desc?.ascent ?: 800f) / 1000f
        var dsc = (desc?.descent ?: -200f) / 1000f
        if (asc < 0.5f || asc > 1.2f) asc = 0.8f
        if (dsc > 0f || dsc < -0.5f) dsc = -0.2f
        g.horizontal = rx > 0 && kotlin.math.abs(ry) < 0.05f * rx &&
            uy < 0 && kotlin.math.abs(ux) < 0.05f * -uy
        if (g.horizontal) {
            g.size = -uy
            g.x = o.x
            g.w = rx * g.advance
            g.baseline = o.y
            g.y = o.y - asc * g.size
            g.h = (asc - dsc) * g.size
        } else {
            val pts = listOf(
                o, geo.toDisplay(m.transformPoint(g.advance, 0f)),
                geo.toDisplay(m.transformPoint(0f, asc)),
                geo.toDisplay(m.transformPoint(g.advance, asc)),
            )
            val minX = pts.minOf { it.x }; val maxX = pts.maxOf { it.x }
            val minY = pts.minOf { it.y }; val maxY = pts.maxOf { it.y }
            g.x = minX; g.y = minY; g.w = maxX - minX; g.h = maxY - minY
            g.baseline = maxY
            g.size = kotlin.math.sqrt(ux * ux + uy * uy)
        }
    }
}
