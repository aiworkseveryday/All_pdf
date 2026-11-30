package com.aiworkseveryday.paperpen

import android.graphics.BitmapFactory
import com.tom_roush.pdfbox.contentstream.operator.Operator
import com.tom_roush.pdfbox.cos.COSArray
import com.tom_roush.pdfbox.cos.COSBase
import com.tom_roush.pdfbox.cos.COSFloat
import com.tom_roush.pdfbox.cos.COSName
import com.tom_roush.pdfbox.cos.COSNumber
import com.tom_roush.pdfbox.cos.COSString
import com.tom_roush.pdfbox.pdfparser.PDFStreamParser
import com.tom_roush.pdfbox.pdfwriter.ContentStreamWriter
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import com.tom_roush.pdfbox.pdmodel.PDResources
import com.tom_roush.pdfbox.pdmodel.common.PDStream
import com.tom_roush.pdfbox.pdmodel.font.PDFont
import com.tom_roush.pdfbox.pdmodel.font.PDType0Font
import com.tom_roush.pdfbox.pdmodel.font.PDType1Font
import com.tom_roush.pdfbox.pdmodel.font.PDVectorFont
import com.tom_roush.pdfbox.pdmodel.graphics.blend.BlendMode
import com.tom_roush.pdfbox.pdmodel.graphics.image.LosslessFactory
import com.tom_roush.pdfbox.pdmodel.graphics.state.PDExtendedGraphicsState
import com.tom_roush.pdfbox.util.Matrix
import java.io.ByteArrayInputStream
import java.io.File
import java.util.IdentityHashMap
import java.util.Locale
import kotlin.math.abs

class TextRun(val glyphs: List<GlyphRef>) {
    val first get() = glyphs.first()
    /** The run's real font: the most used one that isn't a bundled look-alike filling gaps. */
    val font: PDFont get() = glyphs.groupBy { it.font.cosObject }.values
        .sortedWith(compareBy<List<GlyphRef>> { PdfEngine.isBundled(it.first().font) }.thenByDescending { it.size })
        .first().first().font
    val editable = glyphs.all { it.depth == 0 && it.horizontal && it.op >= 0 && it.str >= 0 && it.bytes.isNotEmpty() }
    var text = ""
    /** Average gap between words (thousandths of an em) when spaces are drawn by positioning. */
    var gapSpace = 0f
    val x get() = glyphs.minOf { it.x }
    val y get() = glyphs.minOf { it.y }
    val right get() = glyphs.maxOf { it.x + it.w }
    val bottom get() = glyphs.maxOf { it.y + it.h }
}

class MissingGlyphs(val chars: String) : Exception("Missing glyphs: $chars")

object PdfEngine {

    // ---------------------------------------------------------------- loading

    private fun <T> withDoc(path: String, block: (PDDocument) -> T): T {
        val doc = PDDocument.load(File(path))
        try {
            if (doc.isEncrypted) doc.setAllSecurityToBeRemoved(true)
            return block(doc)
        } finally {
            doc.close()
        }
    }

    private fun edit(inPath: String, outPath: String, block: (PDDocument) -> Unit) {
        withDoc(inPath) { doc ->
            block(doc)
            doc.save(File(outPath))
        }
    }

    private fun scan(page: PDPage): Pair<PageGeometry, List<GlyphRef>> {
        val geo = PageGeometry(page)
        val scanner = GlyphScanner(geo)
        scanner.processPage(page)
        return geo to scanner.glyphs
    }

    // ---------------------------------------------------------------- runs

    private fun sameFont(a: PDFont, b: PDFont) = a === b || a.cosObject === b.cosObject

    private val bundledPrefixes = listOf("Carlito", "Caladea", "Liberation")

    /** A font this app embedded to fill letters missing from the document's own font. */
    fun isBundled(f: PDFont) = familyName(f).let { n -> bundledPrefixes.any { n.startsWith(it) } }

    /** [b] is the bundled look-alike of [a] (or the other way round), e.g. Carlito-Bold beside Calibri-Bold. */
    private fun isTwinPair(a: PDFont, b: PDFont): Boolean {
        fun twinOf(orig: PDFont, t: PDFont): Boolean {
            if (!isBundled(t) || isBundled(orig)) return false
            fun norm(s: String) = s.removeSuffix(".ttf").replace("-", "").replace(" ", "")
                .replace("Regular", "").lowercase(Locale.US)
            return norm(familyName(t)) == norm(twinFor(orig).file)
        }
        return twinOf(a, b) || twinOf(b, a)
    }

    private fun isSpace(g: GlyphRef) = g.unicode == null || g.unicode.isBlank()

    fun buildRuns(glyphs: List<GlyphRef>): List<TextRun> {
        val groups = ArrayList<MutableList<GlyphRef>>()
        var cur: MutableList<GlyphRef>? = null
        for (g in glyphs) {
            val last = cur?.lastOrNull()
            val join = last != null &&
                (sameFont(last.font, g.font) || isTwinPair(last.font, g.font)) &&
                abs(last.size - g.size) < 0.05f * g.size &&
                last.color == g.color &&
                last.horizontal && g.horizontal &&
                (last.depth == 0) == (g.depth == 0) &&
                abs(last.baseline - g.baseline) < 0.25f * g.size &&
                g.x > last.x + last.w - 0.6f * g.size &&
                g.x - (last.x + last.w) < 1.0f * g.size
            if (join) cur!!.add(g) else {
                cur = mutableListOf(g)
                groups.add(cur)
            }
        }
        val runs = ArrayList<TextRun>()
        for (grp in groups) {
            // Trim leading/trailing spaces so the tap box hugs the visible words.
            var s = 0; var e = grp.size
            while (s < e && isSpace(grp[s])) s++
            while (e > s && isSpace(grp[e - 1])) e--
            if (s >= e) continue
            val run = TextRun(grp.subList(s, e).toList())
            val sb = StringBuilder()
            var gapSum = 0f; var gapCount = 0
            for ((i, g) in run.glyphs.withIndex()) {
                if (i > 0) {
                    val p = run.glyphs[i - 1]
                    val gap = g.x - (p.x + p.w)
                    if (gap > 0.15f * g.size && !isSpace(p) && !isSpace(g)) {
                        sb.append(' ')
                        gapSum += gap / g.size * 1000f; gapCount++
                    }
                }
                sb.append(g.unicode ?: " ")
            }
            run.text = sb.toString()
            run.gapSpace = if (gapCount > 0) gapSum / gapCount else 0f
            runs.add(run)
        }
        return runs
    }

    fun familyName(font: PDFont): String {
        val n = font.name ?: return "Unknown"
        return if (n.length > 7 && n[6] == '+' && n.substring(0, 6).all { it.isUpperCase() }) n.substring(7) else n
    }

    private fun runsForPage(doc: PDDocument, pageIndex: Int): Triple<PageGeometry, List<GlyphRef>, List<TextRun>> {
        val (geo, glyphs) = scan(doc.getPage(pageIndex))
        return Triple(geo, glyphs, buildRuns(glyphs))
    }

    fun analyzePage(path: String, pageIndex: Int): Map<String, Any> = withDoc(path) { doc ->
        val (geo, _, runs) = runsForPage(doc, pageIndex)
        val fonts = LinkedHashMap<String, Int>()
        val runList = runs.mapIndexed { i, r ->
            val fam = familyName(r.font)
            if (r.editable && fam !in fonts) fonts[fam] = i
            mapOf(
                "id" to i, "text" to r.text,
                "x" to r.x.toDouble(), "y" to r.y.toDouble(),
                "w" to (r.right - r.x).toDouble(), "h" to (r.bottom - r.y).toDouble(),
                "size" to r.first.size.toDouble(), "color" to r.first.color,
                "font" to fam, "editable" to r.editable,
            )
        }
        mapOf(
            "width" to geo.width.toDouble(), "height" to geo.height.toDouble(),
            "runs" to runList,
            "fonts" to fonts.map { (k, v) -> mapOf("name" to k, "runId" to v) },
        )
    }

    // ---------------------------------------------------------------- encoding with the document's own fonts

    /** Unicode → raw code bytes for every glyph the document already draws with a font. */
    private class FontPool {
        val maps = IdentityHashMap<COSBase, HashMap<String, ByteArray>>()
        val fonts = IdentityHashMap<COSBase, PDFont>()
        fun add(glyphs: List<GlyphRef>) {
            for (g in glyphs) {
                val u = g.unicode ?: continue
                if (u.isEmpty() || g.bytes.isEmpty()) continue
                val key = g.font.cosObject
                fonts.getOrPut(key) { g.font }
                maps.getOrPut(key) { HashMap() }.putIfAbsent(u, g.bytes)
            }
        }
        fun family(primary: PDFont): List<PDFont> {
            val fam = familyName(primary)
            return listOf(primary) + fonts.values.filter { !sameFont(it, primary) && familyName(it) == fam }
        }
    }

    private fun tryEncode(font: PDFont, ch: String): ByteArray? = try {
        val bytes = font.encode(ch)
        val code = font.readCode(ByteArrayInputStream(bytes))
        val embedded = font.fontDescriptor?.let {
            it.fontFile != null || it.fontFile2 != null || it.fontFile3 != null
        } ?: false
        when {
            font is PDVectorFont && !font.hasGlyph(code) -> null
            embedded && ch != " " && font.getWidth(code) <= 0f -> null
            else -> bytes
        }
    } catch (e: Exception) { null }

    private sealed class Item {
        class Glyphs(val bytes: ByteArray) : Item()
        class Adjust(val value: Float) : Item()
    }

    private class Segment(val font: PDFont) { val items = ArrayList<Item>() }

    private class Plan(val segments: List<Segment>, val filled: String)

    /**
     * Lays out [text] using the document's own font. Letters the font doesn't hold come from
     * same-family subsets elsewhere in the document, then from [filler] (a look-alike), if given.
     */
    private fun plan(text: String, primary: PDFont, pool: FontPool, spaceAdjust: Float, filler: PDFont?): Plan {
        val candidates = pool.family(primary)
        val segments = ArrayList<Segment>()
        val missing = LinkedHashSet<String>()
        val filled = LinkedHashSet<String>()
        fun add(f: PDFont, bytes: ByteArray) {
            val seg = segments.lastOrNull()?.takeIf { sameFont(it.font, f) } ?: Segment(f).also { segments.add(it) }
            seg.items.add(Item.Glyphs(bytes))
        }
        var i = 0
        while (i < text.length) {
            val cp = text.codePointAt(i)
            val ch = String(Character.toChars(cp))
            i += ch.length
            var placed = false
            for (f in candidates) {
                val bytes = pool.maps[f.cosObject]?.get(ch) ?: tryEncode(f, ch) ?: continue
                add(f, bytes)
                placed = true
                break
            }
            if (placed) continue
            if (ch.isBlank()) {
                val seg = segments.lastOrNull() ?: Segment(primary).also { segments.add(it) }
                seg.items.add(Item.Adjust(-spaceAdjust))
                continue
            }
            val fb = filler?.let { f -> tryEncode(f, ch)?.let { f to it } }
            if (fb != null) {
                add(fb.first, fb.second)
                filled.add(ch)
            } else missing.add(ch)
        }
        if (missing.isNotEmpty()) throw MissingGlyphs(missing.joinToString(""))
        return Plan(segments, filled.joinToString(""))
    }

    /** Loads a bundled font file (Carlito, Caladea, Liberation...) by file name. Set by the host. */
    var fontLoader: ((String) -> java.io.InputStream?)? = null

    private class Twin(val file: String, val exact: Boolean, val label: String)

    /**
     * The bundled look-alike for [font]. exact = a metric-compatible twin (e.g. Carlito for Calibri),
     * close enough to use without asking.
     */
    private fun twinFor(font: PDFont?): Twin {
        val n = (font?.let { familyName(it) } ?: "").lowercase(Locale.US)
        val d = font?.fontDescriptor
        val bold = listOf("bold", "black", "heavy", "semibold", "demi").any { it in n } ||
            (d != null && (d.isForceBold || d.fontWeight >= 600f))
        val italic = "italic" in n || "oblique" in n || (d?.isItalic ?: false)
        val style = when {
            bold && italic -> "BoldItalic"
            bold -> "Bold"
            italic -> "Italic"
            else -> "Regular"
        }
        val mono = listOf("courier", "mono", "consol").any { it in n }
        val serif = !mono && "sans" !in n &&
            listOf("times", "serif", "georgia", "cambria", "garamond", "roman", "book", "minion", "palatino").any { it in n }
        return when {
            "calibri" in n || "carlito" in n -> Twin("Carlito-$style.ttf", true, "Carlito")
            "cambria" in n || "caladea" in n -> Twin("Caladea-$style.ttf", true, "Caladea")
            "arial" in n || "helvetica" in n || "arimo" in n || "liberationsans" in n ->
                Twin("LiberationSans-$style.ttf", true, "Liberation Sans")
            "times" in n || "tinos" in n || "liberationserif" in n -> Twin("LiberationSerif-$style.ttf", true, "Liberation Serif")
            "courier" in n || "cousine" in n || "liberationmono" in n -> Twin("LiberationMono-$style.ttf", true, "Liberation Mono")
            mono -> Twin("LiberationMono-$style.ttf", false, "Liberation Mono")
            serif -> Twin("LiberationSerif-$style.ttf", false, "Liberation Serif")
            else -> Twin("LiberationSans-$style.ttf", false, "Liberation Sans")
        }
    }

    /**
     * Embeds the look-alike in full (raw-written codes break under PDFBox subsetting), or reuses
     * the copy an earlier edit already embedded so the file doesn't grow with every edit.
     */
    private fun loadTwin(doc: PDDocument, twin: Twin, pool: FontPool? = null): PDFont? = try {
        val fresh = fontLoader?.invoke(twin.file)?.use { PDType0Font.load(doc, it, false) }
        val existing = fresh?.name?.let { n ->
            pool?.fonts?.values?.firstOrNull { it is PDType0Font && it.name == n }
        }
        existing ?: fresh
    } catch (e: Exception) { null }

    /** Standard-14 font when it can show [text], otherwise the bundled look-alike. */
    private fun fallbackFont(doc: PDDocument, font: PDFont?, text: String): PDFont {
        val twin = twinFor(font)
        val std = when {
            twin.file.startsWith("LiberationMono") -> PDType1Font.COURIER
            twin.file.startsWith("LiberationSerif") -> PDType1Font.TIMES_ROMAN
            else -> PDType1Font.HELVETICA
        }
        return try {
            std.encode(text); std
        } catch (e: Exception) {
            loadTwin(doc, twin)
                ?: throw IllegalStateException("No font available for this text")
        }
    }

    // ---------------------------------------------------------------- content stream writing

    private fun num(f: Float): String {
        if (f.isNaN() || f.isInfinite()) return "0"
        var s = String.format(Locale.US, "%.5f", f)
        if ('.' in s) s = s.trimEnd('0').trimEnd('.')
        return if (s == "-0") "0" else s
    }

    private fun hex(bytes: ByteArray) = bytes.joinToString("", "<", ">") { "%02X".format(it.toInt() and 0xff) }

    private fun fontName(page: PDPage, font: PDFont): String {
        val res = page.resources ?: PDResources().also { page.resources = it }
        return "/" + res.add(font).name
    }

    private fun writeText(
        doc: PDDocument, page: PDPage, segments: List<Segment>, tm: Matrix,
        color: Int, charSpacing: Float, wordSpacing: Float,
    ) {
        if (segments.isEmpty()) return
        val names = segments.map { fontName(page, it.font) }
        val r = ((color shr 16) and 0xff) / 255f
        val g = ((color shr 8) and 0xff) / 255f
        val b = (color and 0xff) / 255f
        val sb = StringBuilder()
        sb.append("BT\n${num(r)} ${num(g)} ${num(b)} rg\n0 Tr\n")
        sb.append("${num(charSpacing)} Tc ${num(wordSpacing)} Tw 100 Tz 0 Ts\n")
        sb.append("${num(tm.getValue(0, 0))} ${num(tm.getValue(0, 1))} ${num(tm.getValue(1, 0))} ")
        sb.append("${num(tm.getValue(1, 1))} ${num(tm.getValue(2, 0))} ${num(tm.getValue(2, 1))} Tm\n")
        for ((i, seg) in segments.withIndex()) {
            sb.append("${names[i]} 1 Tf [")
            for (item in seg.items) when (item) {
                is Item.Glyphs -> sb.append(hex(item.bytes))
                is Item.Adjust -> sb.append(' ').append(num(item.value)).append(' ')
            }
            sb.append("] TJ\n")
        }
        sb.append("ET\n")
        PDPageContentStream(doc, page, PDPageContentStream.AppendMode.APPEND, true, true).use {
            it.appendRawCommands(sb.toString())
        }
    }

    /** Rewrites the page content stream without the given glyphs; everything else keeps its exact position. */
    private fun removeGlyphs(doc: PDDocument, page: PDPage, remove: List<GlyphRef>) {
        val parser = PDFStreamParser(page)
        parser.parse()
        val tokens = parser.tokens
        val byOp = remove.groupBy { it.op }
        val out = ArrayList<Any>(tokens.size + 16)
        var opCount = -1
        var start = 0
        for ((pos, tok) in tokens.withIndex()) {
            if (tok !is Operator) continue
            opCount++
            val operands = tokens.subList(start, pos)
            val rem = byOp[opCount]
            if (rem == null) {
                out.addAll(operands); out.add(tok)
            } else {
                out.addAll(rewriteShow(tok, operands, rem))
            }
            start = pos + 1
        }
        out.addAll(tokens.subList(start, tokens.size))
        val stream = PDStream(doc)
        stream.createOutputStream(COSName.FLATE_DECODE).use { ContentStreamWriter(it).writeTokens(out) }
        page.setContents(stream)
    }

    private fun rewriteShow(op: Operator, operands: List<Any>, rem: List<GlyphRef>): List<Any> {
        val font = rem.first().font
        val removed = rem.associateBy { it.str to it.idx }

        fun rebuild(bytes: ByteArray, s: Int, into: COSArray) {
            val input = ByteArrayInputStream(bytes)
            var idx = 0
            var keepStart = 0
            var pendingAdjust = 0f
            fun flushKeep(end: Int) {
                if (end > keepStart) {
                    if (pendingAdjust != 0f) { into.add(COSFloat(pendingAdjust)); pendingAdjust = 0f }
                    into.add(COSString(bytes.copyOfRange(keepStart, end)))
                }
            }
            while (input.available() > 0) {
                val before = input.available()
                val pos = bytes.size - before
                font.readCode(input)
                val end = bytes.size - input.available()
                if (end <= pos) break
                val g = removed[s to idx]
                if (g != null) {
                    flushKeep(pos)
                    pendingAdjust -= g.removeAdjust
                    keepStart = end
                }
                idx++
            }
            flushKeep(bytes.size)
            if (pendingAdjust != 0f) into.add(COSFloat(pendingAdjust))
        }

        val name = op.name
        val arr = COSArray()
        val result = ArrayList<Any>()
        when (name) {
            "TJ" -> {
                val src = operands.lastOrNull() as? COSArray ?: return operands + op
                var s = -1
                for (i in 0 until src.size()) {
                    val el = src.getObject(i)
                    if (el is COSString) { s++; rebuild(el.bytes, s, arr) } else if (el is COSNumber) arr.add(el)
                }
            }
            "Tj", "'", "\"" -> {
                val str = operands.lastOrNull() as? COSString ?: return operands + op
                rebuild(str.bytes, 0, arr)
                if (name == "'") result.add(Operator.getOperator("T*"))
                if (name == "\"") {
                    result.add(operands[0]); result.add(Operator.getOperator("Tw"))
                    result.add(operands[1]); result.add(Operator.getOperator("Tc"))
                    result.add(Operator.getOperator("T*"))
                }
            }
            else -> return operands + op
        }
        result.add(arr); result.add(Operator.getOperator("TJ"))
        return result
    }

    // ---------------------------------------------------------------- public edit operations

    /** Replace a run of text, drawing the new text in the run's own embedded font. */
    fun editRun(inPath: String, outPath: String, pageIndex: Int, runId: Int, newText: String, allowFallback: Boolean): Map<String, Any> {
        var result: Map<String, Any> = mapOf("ok" to true)
        try {
            edit(inPath, outPath) { doc ->
                val page = doc.getPage(pageIndex)
                val (_, glyphs, runs) = runsForPage(doc, pageIndex)
                val run = runs.getOrNull(runId) ?: throw IllegalStateException("That text is no longer there")
                if (!run.editable) throw IllegalStateException("This text is locked inside a graphic and can't be edited")
                val pool = FontPool().apply { add(glyphs) }
                val f = run.first
                val spaceAdjust = when {
                    run.gapSpace > 0 -> run.gapSpace
                    else -> 250f
                }
                val p = buildSegments(doc, newText, run.font, pool, spaceAdjust, allowFallback)
                removeGlyphs(doc, page, run.glyphs)
                val tfs = if (f.fontSize != 0f) f.fontSize else 1f
                writeText(doc, page, p.segments, f.trm, f.color, f.charSpacing / tfs, f.wordSpacing / tfs)
                if (p.filled.isNotEmpty()) result = mapOf("ok" to true, "filled" to p.filled, "twin" to twinFor(run.font).label)
            }
        } catch (e: MissingGlyphs) {
            val font = withDoc(inPath) { doc -> runsForPage(doc, pageIndex).third.getOrNull(runId)?.font?.let { familyName(it) } }
            result = mapOf("ok" to false, "missing" to e.chars, "font" to (font ?: ""))
        }
        return result
    }

    private fun buildSegments(
        doc: PDDocument, text: String, primary: PDFont, pool: FontPool, spaceAdjust: Float, allowFallback: Boolean,
    ): Plan {
        if (text.isEmpty()) return Plan(emptyList(), "")
        try {
            return plan(text, primary, pool, spaceAdjust, null)
        } catch (e: MissingGlyphs) { /* try harder below */ }
        // Same-family fonts elsewhere in the document may hold the letters this page lacks.
        val all = FontPool()
        for (p in doc.pages) all.add(scan(p).second)
        try {
            return plan(text, primary, all, spaceAdjust, null)
        } catch (e: MissingGlyphs) {
            // Fill only the missing letters from the bundled look-alike. A true twin (Carlito for
            // Calibri...) is used straight away; anything else needs the user's OK.
            val twin = twinFor(primary)
            if (!twin.exact && !allowFallback) throw e
            val filler = loadTwin(doc, twin, all) ?: if (allowFallback) fallbackFont(doc, primary, text) else throw e
            return plan(text, primary, all, spaceAdjust, filler)
        }
    }

    /** Add new text. [fontRunId] >= 0 uses the font of that run on this page; otherwise a standard font. */
    fun addText(
        inPath: String, outPath: String, pageIndex: Int, x: Float, baseline: Float, size: Float,
        color: Int, text: String, fontRunId: Int, stdFont: String, allowFallback: Boolean,
    ): Map<String, Any> {
        var filled: Map<String, Any> = emptyMap()
        try {
            edit(inPath, outPath) { doc ->
                val page = doc.getPage(pageIndex)
                val geo = PageGeometry(page)
                val tm = Matrix(size, 0f, 0f, -size, x, baseline).multiply(geo.displayToUser())
                val segments = if (fontRunId >= 0) {
                    val (_, glyphs, runs) = runsForPage(doc, pageIndex)
                    val run = runs.getOrNull(fontRunId) ?: throw IllegalStateException("Font not found")
                    val pool = FontPool().apply { add(glyphs) }
                    val p = buildSegments(doc, text, run.font, pool, if (run.gapSpace > 0) run.gapSpace else 250f, allowFallback)
                    if (p.filled.isNotEmpty()) filled = mapOf("filled" to p.filled, "twin" to twinFor(run.font).label)
                    p.segments
                } else {
                    val f = standardFont(stdFont)
                    val font = try { f.encode(text); f } catch (e: Exception) { fallbackFont(doc, f, text) }
                    listOf(Segment(font).apply { items.add(Item.Glyphs(font.encode(text))) })
                }
                writeText(doc, page, segments, tm, color, 0f, 0f)
            }
        } catch (e: MissingGlyphs) {
            return mapOf("ok" to false, "missing" to e.chars)
        }
        return mapOf("ok" to true) + filled
    }

    private fun standardFont(name: String): PDFont = when (name) {
        "Helvetica-Bold" -> PDType1Font.HELVETICA_BOLD
        "Times" -> PDType1Font.TIMES_ROMAN
        "Times-Bold" -> PDType1Font.TIMES_BOLD
        "Courier" -> PDType1Font.COURIER
        else -> PDType1Font.HELVETICA
    }

    /** Draw a PNG (signature, stamp, photo) into a display-space rectangle. */
    fun addImage(inPath: String, outPath: String, pageIndex: Int, x: Float, y: Float, w: Float, h: Float, png: String) {
        edit(inPath, outPath) { doc ->
            val page = doc.getPage(pageIndex)
            val bmp = BitmapFactory.decodeFile(png) ?: throw IllegalStateException("Can't read image")
            val img = LosslessFactory.createFromImage(doc, bmp)
            PDPageContentStream(doc, page, PDPageContentStream.AppendMode.APPEND, true, true).use { cs ->
                cs.saveGraphicsState()
                cs.transform(PageGeometry(page).displayToUser())
                cs.transform(Matrix(w, 0f, 0f, -h, x, y + h))
                cs.drawImage(img, 0f, 0f, 1f, 1f)
                cs.restoreGraphicsState()
            }
        }
    }

    private fun alphaState(alpha: Float, multiply: Boolean) = PDExtendedGraphicsState().apply {
        strokingAlphaConstant = alpha
        nonStrokingAlphaConstant = alpha
        if (multiply) blendMode = BlendMode.MULTIPLY
    }

    private fun rgb(color: Int) = Triple(
        ((color shr 16) and 0xff) / 255f, ((color shr 8) and 0xff) / 255f, (color and 0xff) / 255f,
    )

    /** Freehand strokes: each stroke is a flat list x0,y0,x1,y1,… in display space. */
    fun addInk(
        inPath: String, outPath: String, pageIndex: Int, strokes: List<List<Double>>,
        color: Int, width: Float, alpha: Float, multiply: Boolean,
    ) {
        edit(inPath, outPath) { doc ->
            val page = doc.getPage(pageIndex)
            PDPageContentStream(doc, page, PDPageContentStream.AppendMode.APPEND, true, true).use { cs ->
                cs.saveGraphicsState()
                if (alpha < 1f || multiply) cs.setGraphicsStateParameters(alphaState(alpha, multiply))
                cs.transform(PageGeometry(page).displayToUser())
                val (r, g, b) = rgb(color)
                cs.setStrokingColor(r, g, b)
                cs.setLineWidth(width)
                cs.setLineCapStyle(1); cs.setLineJoinStyle(1)
                for (s in strokes) {
                    if (s.size < 2) continue
                    cs.moveTo(s[0].toFloat(), s[1].toFloat())
                    if (s.size == 2) cs.lineTo(s[0].toFloat() + 0.01f, s[1].toFloat())
                    var i = 2
                    while (i + 1 < s.size) { cs.lineTo(s[i].toFloat(), s[i + 1].toFloat()); i += 2 }
                    cs.stroke()
                }
                cs.restoreGraphicsState()
            }
        }
    }

    /** Filled rectangle: whiteout (opaque) or highlight (translucent, multiply). */
    fun addRect(
        inPath: String, outPath: String, pageIndex: Int, x: Float, y: Float, w: Float, h: Float,
        color: Int, alpha: Float, multiply: Boolean,
    ) {
        edit(inPath, outPath) { doc ->
            val page = doc.getPage(pageIndex)
            PDPageContentStream(doc, page, PDPageContentStream.AppendMode.APPEND, true, true).use { cs ->
                cs.saveGraphicsState()
                if (alpha < 1f || multiply) cs.setGraphicsStateParameters(alphaState(alpha, multiply))
                cs.transform(PageGeometry(page).displayToUser())
                val (r, g, b) = rgb(color)
                cs.setNonStrokingColor(r, g, b)
                cs.addRect(x, y, w, h)
                cs.fill()
                cs.restoreGraphicsState()
            }
        }
    }

    fun rotatePage(inPath: String, outPath: String, pageIndex: Int, delta: Int) = edit(inPath, outPath) { doc ->
        val page = doc.getPage(pageIndex)
        page.rotation = (((page.rotation + delta) % 360) + 360) % 360
    }

    fun deletePage(inPath: String, outPath: String, pageIndex: Int) = edit(inPath, outPath) { doc ->
        if (doc.numberOfPages <= 1) throw IllegalStateException("A PDF needs at least one page")
        doc.removePage(pageIndex)
    }

    // ---------------------------------------------------------------- redact

    private fun hits(x: Float, y: Float, w: Float, h: Float, r: List<Float>) =
        x < r[0] + r[2] && x + w > r[0] && y < r[1] + r[3] && y + h > r[1]

    /**
     * Really removes what's under each display-space rectangle [x,y,w,h]: text is deleted from
     * the content stream, picture pixels are painted black, then a black box is drawn on top.
     * If something there can't be removed (it's inside a form), the page is flattened to an image.
     * Returns {flattened}.
     */
    fun redact(inPath: String, outPath: String, pageIndex: Int, rects: List<List<Double>>, tmpDir: File): Map<String, Any> {
        val boxes = rects.map { r -> r.map { it.toFloat() } }
        val tmp = File(tmpDir, "redact_${System.nanoTime()}.pdf")
        var unsafe = false
        withDoc(inPath) { doc ->
            val page = doc.getPage(pageIndex)
            val geo = PageGeometry(page)
            val scanner = GlyphScanner(geo)
            scanner.processPage(page)
            val hit = scanner.glyphs.filter { g -> boxes.any { hits(g.x, g.y, g.w, g.h, it) } }
            val (ok, locked) = hit.partition { it.depth == 0 && it.op >= 0 && it.str >= 0 && it.bytes.isNotEmpty() }
            if (locked.isNotEmpty()) unsafe = true
            if (ok.isNotEmpty()) removeGlyphs(doc, page, ok)

            val done = IdentityHashMap<Any, Boolean>()
            for (img in scanner.images) {
                val m = img.ctm
                val corners = listOf(0f to 0f, 1f to 0f, 0f to 1f, 1f to 1f).map { (u, v) -> geo.toDisplay(m.transformPoint(u, v)) }
                val ix = corners.minOf { it.x }; val iy = corners.minOf { it.y }
                val iw = corners.maxOf { it.x } - ix; val ih = corners.maxOf { it.y } - iy
                val over = boxes.filter { hits(ix, iy, iw, ih, it) }
                if (over.isEmpty()) continue
                if (img.depth > 0) { unsafe = true; continue }
                if (done.put(img.image.cosObject, true) != null) continue
                if (!blackoutImage(doc, img, geo, over)) unsafe = true
            }

            PDPageContentStream(doc, page, PDPageContentStream.AppendMode.APPEND, true, true).use { cs ->
                cs.saveGraphicsState()
                cs.transform(geo.displayToUser())
                cs.setNonStrokingColor(0f, 0f, 0f)
                for (b in boxes) cs.addRect(b[0], b[1], b[2], b[3])
                cs.fill()
                cs.restoreGraphicsState()
            }
            doc.save(tmp)
        }
        try {
            if (unsafe) flattenPage(tmp, File(outPath), pageIndex, tmpDir) else tmp.copyTo(File(outPath), overwrite = true)
        } finally {
            tmp.delete()
        }
        return mapOf("flattened" to unsafe)
    }

    /** Paints black over the parts of a picture that fall inside the boxes. */
    private fun blackoutImage(doc: PDDocument, ref: ImageRef, geo: PageGeometry, boxes: List<List<Float>>): Boolean = try {
        val src = ref.image.image
        val bmp = src.copy(android.graphics.Bitmap.Config.ARGB_8888, true)
        val canvas = android.graphics.Canvas(bmp)
        val paint = android.graphics.Paint().apply { color = android.graphics.Color.BLACK }
        // display -> user -> image unit square -> pixels
        val d2u = geo.displayToUser()
        val c = ref.ctm
        val a = c.scaleX; val b = c.shearY; val cc = c.shearX; val d = c.scaleY
        val e = c.translateX; val f = c.translateY
        val det = a * d - b * cc
        fun toPixel(dx: Float, dy: Float): android.graphics.PointF {
            val u = d2u.transformPoint(dx, dy)
            val x = u.x - e; val y = u.y - f
            val us = (d * x - cc * y) / det
            val vs = (-b * x + a * y) / det
            return android.graphics.PointF(us * bmp.width, (1 - vs) * bmp.height)
        }
        for (r in boxes) {
            val pts = listOf(toPixel(r[0], r[1]), toPixel(r[0] + r[2], r[1]), toPixel(r[0], r[1] + r[3]), toPixel(r[0] + r[2], r[1] + r[3]))
            canvas.drawRect(pts.minOf { it.x } - 1, pts.minOf { it.y } - 1, pts.maxOf { it.x } + 1, pts.maxOf { it.y } + 1, paint)
        }
        val replacement = if (ref.image.suffix == "jpg")
            com.tom_roush.pdfbox.pdmodel.graphics.image.JPEGFactory.createFromImage(doc, bmp, 0.9f)
        else LosslessFactory.createFromImage(doc, bmp)
        ref.resources.put(ref.name, replacement)
        true
    } catch (t: Throwable) {
        false
    }

    /** Replaces one page with a 200 dpi picture of itself, so nothing hidden survives. */
    private fun flattenPage(inFile: File, out: File, pageIndex: Int, tmpDir: File) {
        val fd = android.os.ParcelFileDescriptor.open(inFile, android.os.ParcelFileDescriptor.MODE_READ_ONLY)
        val renderer = android.graphics.pdf.PdfRenderer(fd)
        val bmp = try { ToolsEngine.renderPage(renderer, pageIndex, 200) } finally { renderer.close(); fd.close() }
        withDoc(inFile.path) { doc ->
            val page = doc.getPage(pageIndex)
            val geo = PageGeometry(page)
            val img = com.tom_roush.pdfbox.pdmodel.graphics.image.JPEGFactory.createFromImage(doc, bmp, 0.9f)
            page.resources = PDResources()
            PDPageContentStream(doc, page, PDPageContentStream.AppendMode.OVERWRITE, true, true).use { cs ->
                cs.transform(geo.displayToUser())
                cs.transform(Matrix(geo.width, 0f, 0f, -geo.height, 0f, geo.height))
                cs.drawImage(img, 0f, 0f, 1f, 1f)
            }
            page.annotations = emptyList()
            doc.save(out)
        }
    }
}
