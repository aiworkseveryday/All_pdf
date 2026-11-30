package com.aiworkseveryday.paperpen

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.media.ExifInterface
import android.os.ParcelFileDescriptor
import com.tom_roush.pdfbox.cos.COSName
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.multipdf.PDFMergerUtility
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import com.tom_roush.pdfbox.pdmodel.PDResources
import com.tom_roush.pdfbox.pdmodel.common.PDRectangle
import com.tom_roush.pdfbox.pdmodel.encryption.AccessPermission
import com.tom_roush.pdfbox.pdmodel.encryption.InvalidPasswordException
import com.tom_roush.pdfbox.pdmodel.encryption.StandardProtectionPolicy
import com.tom_roush.pdfbox.pdmodel.font.PDType1Font
import com.tom_roush.pdfbox.pdmodel.graphics.form.PDFormXObject
import com.tom_roush.pdfbox.pdmodel.graphics.image.JPEGFactory
import com.tom_roush.pdfbox.pdmodel.graphics.image.LosslessFactory
import com.tom_roush.pdfbox.pdmodel.graphics.image.PDImageXObject
import com.tom_roush.pdfbox.pdmodel.graphics.state.PDExtendedGraphicsState
import com.tom_roush.pdfbox.text.PDFTextStripper
import com.tom_roush.pdfbox.util.Matrix
import java.io.File
import java.io.FileOutputStream
import java.util.IdentityHashMap
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Whole-document tools: merge, split, compress, convert, protect… Every tool writes new files. */
object ToolsEngine {

    class Locked : Exception("This PDF is password-protected. Unlock it first.")

    private fun open(path: String, password: String = ""): PDDocument {
        val doc = try {
            PDDocument.load(File(path), password, MemoryUsageSetting.setupMixed(64L * 1024 * 1024))
        } catch (e: InvalidPasswordException) {
            throw if (password.isEmpty()) Locked() else IllegalStateException("Wrong password")
        }
        if (doc.isEncrypted) doc.setAllSecurityToBeRemoved(true)
        return doc
    }

    private inline fun <T> withDoc(path: String, block: (PDDocument) -> T): T {
        val doc = open(path)
        try { return block(doc) } finally { doc.close() }
    }

    // ---------------------------------------------------------------- info

    fun info(path: String): Map<String, Any> = try {
        withDoc(path) { doc -> mapOf("pages" to doc.numberOfPages, "locked" to false) }
    } catch (e: Locked) {
        mapOf("pages" to 0, "locked" to true)
    }

    // ---------------------------------------------------------------- organize

    fun merge(paths: List<String>, out: String) {
        // Load each one first so locked files give a clear message.
        val m = PDFMergerUtility()
        val temps = ArrayList<File>()
        for (p in paths) {
            val f = File(p)
            val probe = open(p)
            if (probe.isAllSecurityToBeRemoved) {
                val t = File(File(out).parentFile, "unlocked_${temps.size}.pdf")
                probe.save(t); temps.add(t); m.addSource(t)
            } else m.addSource(f)
            probe.close()
        }
        m.destinationFileName = out
        try {
            m.mergeDocuments(MemoryUsageSetting.setupMixed(64L * 1024 * 1024))
        } finally {
            temps.forEach { it.delete() }
        }
    }

    /**
     * Builds a document from [pages] of the source, in that order. Each entry is
     * {index, rotate}: rotate is added (clockwise degrees) to the page's own rotation.
     */
    fun organize(inPath: String, out: String, pages: List<Map<String, Int>>) {
        if (pages.isEmpty()) throw IllegalStateException("A PDF needs at least one page")
        withDoc(inPath) { doc ->
            val all = (0 until doc.numberOfPages).map { doc.getPage(it) }
            val seen = IdentityHashMap<PDPage, Boolean>()
            val tree = doc.pages
            for (p in all) tree.remove(p)
            for (spec in pages) {
                val src = all[spec["index"]!!]
                // A page can only sit in the tree once; duplicates get a copy.
                val page = if (seen.put(src, true) == null) src else PDPage(src.cosObject.duplicate())
                page.rotation = (((page.rotation + (spec["rotate"] ?: 0)) % 360) + 360) % 360
                tree.add(page)
            }
            doc.save(File(out))
        }
    }

    private fun com.tom_roush.pdfbox.cos.COSDictionary.duplicate(): com.tom_roush.pdfbox.cos.COSDictionary {
        val d = com.tom_roush.pdfbox.cos.COSDictionary()
        for ((k, v) in entrySet()) d.setItem(k, v)
        return d
    }

    /** One output file per group of page indexes. Returns the files written. */
    fun split(inPath: String, outDir: String, baseName: String, groups: List<List<Int>>): List<String> {
        File(outDir).mkdirs()
        val outs = ArrayList<String>()
        withDoc(inPath) { src ->
            for ((n, g) in groups.withIndex()) {
                val nd = PDDocument()
                try {
                    for (i in g) {
                        val p = src.getPage(i)
                        val imported = nd.importPage(p)
                        imported.resources = p.resources
                        imported.rotation = p.rotation
                    }
                    val label = if (g.size == 1) "page ${g[0] + 1}" else "pages ${g.first() + 1}-${g.last() + 1}"
                    val f = File(outDir, uniqueName(outDir, "$baseName ($label)", n))
                    nd.save(f)
                    outs.add(f.absolutePath)
                } finally {
                    nd.close()
                }
            }
        }
        return outs
    }

    private fun uniqueName(dir: String, base: String, n: Int): String {
        var name = "$base.pdf"
        if (File(dir, name).exists()) name = "$base ${n + 1}.pdf"
        return name
    }

    // ---------------------------------------------------------------- optimize

    /** level 0 = less, 1 = recommended, 2 = extreme. Returns sizes. */
    fun compress(inPath: String, out: String, level: Int): Map<String, Any> {
        val (maxSide, quality) = when (level) {
            0 -> 2400 to 0.85f
            2 -> 1100 to 0.5f
            else -> 1600 to 0.7f
        }
        val before = File(inPath).length()
        withDoc(inPath) { doc ->
            val done = IdentityHashMap<Any, PDImageXObject>()
            val visited = IdentityHashMap<Any, Boolean>()
            fun walk(res: PDResources?) {
                if (res == null || visited.put(res.cosObject, true) != null) return
                for (name in res.xObjectNames.toList()) {
                    val xo = try { res.getXObject(name) } catch (e: Exception) { null } ?: continue
                    when (xo) {
                        is PDFormXObject -> walk(xo.resources)
                        is PDImageXObject -> {
                            val key = xo.cosObject
                            val replaced = done[key] ?: shrink(doc, xo, maxSide, quality)?.also { done[key] = it }
                            if (replaced != null) res.put(name, replaced)
                        }
                    }
                }
            }
            for (page in doc.pages) walk(page.resources)
            doc.save(File(out))
        }
        var after = File(out).length()
        if (after >= before) {
            File(inPath).copyTo(File(out), overwrite = true)
            after = before
        }
        return mapOf("before" to before, "after" to after)
    }

    private fun shrink(doc: PDDocument, img: PDImageXObject, maxSide: Int, quality: Float): PDImageXObject? {
        return try {
            if (img.isStencil || img.bitsPerComponent < 8) return null
            val d = img.cosObject
            if (d.containsKey(COSName.SMASK) || d.containsKey(COSName.MASK)) return null
            if (img.width * img.height < 160 * 160) return null
            val oldLen = d.getLong(COSName.LENGTH)
            var bmp = img.image ?: return null
            val scale = min(1f, maxSide.toFloat() / max(bmp.width, bmp.height))
            if (scale < 1f) {
                bmp = Bitmap.createScaledBitmap(bmp, (bmp.width * scale).roundToInt(), (bmp.height * scale).roundToInt(), true)
            }
            if (bmp.hasAlpha()) {
                val flat = Bitmap.createBitmap(bmp.width, bmp.height, Bitmap.Config.ARGB_8888)
                Canvas(flat).apply { drawColor(Color.WHITE); drawBitmap(bmp, 0f, 0f, null) }
                bmp = flat
            }
            val nimg = JPEGFactory.createFromImage(doc, bmp, quality)
            val newLen = nimg.cosObject.getLong(COSName.LENGTH)
            if (oldLen in 1..newLen) null else nimg
        } catch (e: Throwable) {
            null
        }
    }

    /** Loads with the forgiving parser and writes a clean copy. */
    fun repair(inPath: String, out: String) {
        withDoc(inPath) { doc ->
            if (doc.numberOfPages == 0) throw IllegalStateException("No pages could be recovered")
            doc.save(File(out))
        }
    }

    // ---------------------------------------------------------------- convert

    private fun unlockedCopy(path: String, tmpDir: File): File {
        val t = File(tmpDir, "render_${System.nanoTime()}.pdf")
        withDoc(path) { it.save(t) }
        return t
    }

    private fun <T> withRenderer(path: String, tmpDir: File, block: (PdfRenderer) -> T): T {
        fun run(f: File): T {
            val fd = ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY)
            val r = PdfRenderer(fd)
            try { return block(r) } finally { r.close(); fd.close() }
        }
        return try {
            run(File(path))
        } catch (e: SecurityException) {
            val t = unlockedCopy(path, tmpDir)
            try { run(t) } finally { t.delete() }
        } catch (e: java.io.IOException) {
            // Damaged files the system renderer rejects: let PDFBox rewrite them first.
            val t = unlockedCopy(path, tmpDir)
            try { run(t) } finally { t.delete() }
        }
    }

    fun renderPage(r: PdfRenderer, index: Int, dpi: Int): Bitmap {
        r.openPage(index).use { p ->
            val maxPx = 7000
            var s = dpi / 72f
            s = min(s, maxPx.toFloat() / max(p.width, p.height))
            val bmp = Bitmap.createBitmap(max(1, (p.width * s).roundToInt()), max(1, (p.height * s).roundToInt()), Bitmap.Config.ARGB_8888)
            bmp.eraseColor(Color.WHITE)
            p.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_PRINT)
            return bmp
        }
    }

    /** Every page (or the given ones) as an image file. */
    fun pdfToImages(inPath: String, outDir: String, baseName: String, dpi: Int, png: Boolean, pages: List<Int>?): List<String> {
        val dir = File(outDir).apply { mkdirs() }
        val outs = ArrayList<String>()
        withRenderer(inPath, dir) { r ->
            val list = pages ?: (0 until r.pageCount).toList()
            for (i in list) {
                val bmp = renderPage(r, i, dpi)
                val f = File(dir, "$baseName - page ${i + 1}.${if (png) "png" else "jpg"}")
                FileOutputStream(f).use {
                    bmp.compress(if (png) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG, if (png) 100 else 92, it)
                }
                bmp.recycle()
                outs.add(f.absolutePath)
            }
        }
        return outs
    }

    /** The pictures embedded in the PDF, at their original resolution. */
    fun extractImages(inPath: String, outDir: String, baseName: String): List<String> {
        val dir = File(outDir).apply { mkdirs() }
        val outs = ArrayList<String>()
        withDoc(inPath) { doc ->
            val seen = IdentityHashMap<Any, Boolean>()
            var n = 0
            fun walk(res: PDResources?, page: Int) {
                if (res == null) return
                for (name in res.xObjectNames.toList()) {
                    val xo = try { res.getXObject(name) } catch (e: Exception) { null } ?: continue
                    if (seen.put(xo.cosObject, true) != null) continue
                    when (xo) {
                        is PDFormXObject -> walk(xo.resources, page)
                        is PDImageXObject -> {
                            if (xo.width < 24 || xo.height < 24) continue
                            val bmp = try { xo.image } catch (e: Throwable) { null } ?: continue
                            n++
                            val jpg = xo.suffix == "jpg" && !bmp.hasAlpha()
                            val f = File(dir, "$baseName - image $n (page $page).${if (jpg) "jpg" else "png"}")
                            FileOutputStream(f).use {
                                bmp.compress(if (jpg) Bitmap.CompressFormat.JPEG else Bitmap.CompressFormat.PNG, if (jpg) 95 else 100, it)
                            }
                            outs.add(f.absolutePath)
                        }
                    }
                }
            }
            for ((i, page) in doc.pages.withIndex()) walk(page.resources, i + 1)
        }
        if (outs.isEmpty()) throw IllegalStateException("This PDF has no pictures inside it")
        return outs
    }

    /**
     * Pictures to PDF. size: fit | a4 | letter. orientation: auto | portrait | landscape. margin in points.
     */
    fun imagesToPdf(images: List<String>, out: String, size: String, orientation: String, margin: Float) {
        val doc = PDDocument()
        try {
            for (path in images) {
                val rot = exifRotation(path)
                val isJpeg = path.lowercase().let { it.endsWith(".jpg") || it.endsWith(".jpeg") } || sniffJpeg(path)
                val img: PDImageXObject = if (isJpeg) {
                    File(path).inputStream().use { JPEGFactory.createFromStream(doc, it) }
                } else {
                    val bmp = BitmapFactory.decodeFile(path) ?: throw IllegalStateException("Can't read ${File(path).name}")
                    if (bmp.hasAlpha()) LosslessFactory.createFromImage(doc, bmp) else JPEGFactory.createFromImage(doc, bmp, 0.92f)
                }
                // Size of the picture once EXIF rotation is applied.
                val sideways = rot == 90 || rot == 270
                val iw = (if (sideways) img.height else img.width).toFloat()
                val ih = (if (sideways) img.width else img.height).toFloat()
                var pw: Float; var ph: Float
                when (size) {
                    "a4" -> { pw = PDRectangle.A4.width; ph = PDRectangle.A4.height }
                    "letter" -> { pw = PDRectangle.LETTER.width; ph = PDRectangle.LETTER.height }
                    else -> {
                        // Fit: page matches the picture (at 150 dpi, capped to a sensible size).
                        val s = min(1f, 1400f / max(iw * 72f / 150f, ih * 72f / 150f)) * 72f / 150f
                        pw = iw * s + margin * 2; ph = ih * s + margin * 2
                    }
                }
                val landscape = when (orientation) {
                    "landscape" -> true
                    "portrait" -> false
                    else -> iw > ih
                }
                if (size != "fit" && landscape != (pw > ph)) { val t = pw; pw = ph; ph = t }
                val page = PDPage(PDRectangle(pw, ph))
                doc.addPage(page)
                val aw = pw - margin * 2; val ah = ph - margin * 2
                val s = min(aw / iw, ah / ih)
                val dw = iw * s; val dh = ih * s
                val x = (pw - dw) / 2; val y = (ph - dh) / 2
                PDPageContentStream(doc, page).use { cs ->
                    cs.saveGraphicsState()
                    // Place the unit square, then turn it for the EXIF rotation.
                    when (rot) {
                        90 -> cs.transform(Matrix(0f, -dh, dw, 0f, x, y + dh))
                        180 -> cs.transform(Matrix(-dw, 0f, 0f, -dh, x + dw, y + dh))
                        270 -> cs.transform(Matrix(0f, dh, -dw, 0f, x + dw, y))
                        else -> cs.transform(Matrix(dw, 0f, 0f, dh, x, y))
                    }
                    cs.drawImage(img, 0f, 0f, 1f, 1f)
                    cs.restoreGraphicsState()
                }
            }
            doc.save(File(out))
        } finally {
            doc.close()
        }
    }

    private fun sniffJpeg(path: String): Boolean = try {
        File(path).inputStream().use { val b = ByteArray(3); it.read(b) == 3 && b[0] == 0xFF.toByte() && b[1] == 0xD8.toByte() && b[2] == 0xFF.toByte() }
    } catch (e: Exception) { false }

    private fun exifRotation(path: String): Int = try {
        when (ExifInterface(path).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90
            ExifInterface.ORIENTATION_ROTATE_180 -> 180
            ExifInterface.ORIENTATION_ROTATE_270 -> 270
            else -> 0
        }
    } catch (e: Exception) { 0 }

    // ---------------------------------------------------------------- edit

    private fun hexRgb(color: Int) = floatArrayOf(((color shr 16) and 0xff) / 255f, ((color shr 8) and 0xff) / 255f, (color and 0xff) / 255f)

    /**
     * position: 0..5 = top-left, top-centre, top-right, bottom-left, bottom-centre, bottom-right.
     * format: "n", "page n", "n of N", "page n of N".
     */
    fun pageNumbers(
        inPath: String, out: String, position: Int, start: Int, format: String,
        size: Float, margin: Float, color: Int, skipFirst: Boolean,
    ) {
        withDoc(inPath) { doc ->
            val font = PDType1Font.HELVETICA
            val total = doc.numberOfPages
            val shown = total - if (skipFirst) 1 else 0
            for ((i, page) in doc.pages.withIndex()) {
                if (skipFirst && i == 0) continue
                val n = start + i - if (skipFirst) 1 else 0
                val last = start + shown - 1
                val text = when (format) {
                    "page n" -> "Page $n"
                    "n of N" -> "$n of $last"
                    "page n of N" -> "Page $n of $last"
                    else -> "$n"
                }
                val geo = PageGeometry(page)
                val w = font.getStringWidth(text) / 1000f * size
                val x = when (position % 3) { 0 -> margin; 1 -> (geo.width - w) / 2; else -> geo.width - margin - w }
                val baseline = if (position < 3) margin + size * 0.8f else geo.height - margin
                PDPageContentStream(doc, page, PDPageContentStream.AppendMode.APPEND, true, true).use { cs ->
                    cs.saveGraphicsState()
                    cs.transform(geo.displayToUser())
                    val c = hexRgb(color)
                    cs.setNonStrokingColor(c[0], c[1], c[2])
                    cs.beginText()
                    cs.setFont(font, size)
                    // Display space is y-down; flip the text back upright.
                    cs.setTextMatrix(Matrix(1f, 0f, 0f, -1f, x, baseline))
                    cs.showText(text)
                    cs.endText()
                    cs.restoreGraphicsState()
                }
            }
            doc.save(File(out))
        }
    }

    /** Text or picture stamped on every page. mode: center | tile. */
    fun watermark(
        inPath: String, out: String, text: String?, image: String?, size: Float, color: Int,
        opacity: Float, rotation: Float, mode: String, under: Boolean,
    ) {
        withDoc(inPath) { doc ->
            val font = PDType1Font.HELVETICA_BOLD
            val img = image?.let {
                val bmp = BitmapFactory.decodeFile(it) ?: throw IllegalStateException("Can't read the picture")
                LosslessFactory.createFromImage(doc, bmp)
            }
            val gs = PDExtendedGraphicsState().apply { strokingAlphaConstant = opacity; nonStrokingAlphaConstant = opacity }
            for (page in doc.pages) {
                val geo = PageGeometry(page)
                // Item size in points.
                val iw: Float; val ih: Float
                if (img != null) {
                    iw = geo.width * size / 100f; ih = iw * img.height / img.width
                } else {
                    iw = font.getStringWidth(text ?: "") / 1000f * size; ih = size * 0.72f
                }
                val centers = ArrayList<Pair<Float, Float>>()
                if (mode == "tile") {
                    val stepX = iw + max(60f, iw * 0.6f); val stepY = ih + max(90f, iw * 0.5f)
                    var row = 0; var y = stepY / 2
                    while (y < geo.height + stepY) {
                        var x = if (row % 2 == 0) stepX / 2 else 0f
                        while (x < geo.width + stepX) { centers.add(x to y); x += stepX }
                        y += stepY; row++
                    }
                } else centers.add(geo.width / 2 to geo.height / 2)
                val mode2 = if (under) PDPageContentStream.AppendMode.PREPEND else PDPageContentStream.AppendMode.APPEND
                PDPageContentStream(doc, page, mode2, true, true).use { cs ->
                    cs.saveGraphicsState()
                    cs.setGraphicsStateParameters(gs)
                    cs.transform(geo.displayToUser())
                    val c = hexRgb(color)
                    cs.setNonStrokingColor(c[0], c[1], c[2])
                    for ((cx, cy) in centers) {
                        cs.saveGraphicsState()
                        // Rotate counter-clockwise on screen (display space is y-down).
                        val rad = Math.toRadians(-rotation.toDouble())
                        val cos = Math.cos(rad).toFloat(); val sin = Math.sin(rad).toFloat()
                        cs.transform(Matrix(cos, sin, -sin, cos, cx, cy))
                        if (img != null) {
                            cs.transform(Matrix(iw, 0f, 0f, -ih, -iw / 2, ih / 2))
                            cs.drawImage(img, 0f, 0f, 1f, 1f)
                        } else {
                            cs.beginText()
                            cs.setFont(font, size)
                            cs.setTextMatrix(Matrix(1f, 0f, 0f, -1f, -iw / 2, ih / 2))
                            cs.showText(text ?: "")
                            cs.endText()
                        }
                        cs.restoreGraphicsState()
                    }
                    cs.restoreGraphicsState()
                }
            }
            doc.save(File(out))
        }
    }

    /** Crop to a rectangle given as fractions (0..1) of each page's visible area. page < 0 = all pages. */
    fun crop(inPath: String, out: String, l: Float, t: Float, r: Float, b: Float, pageIndex: Int) {
        withDoc(inPath) { doc ->
            for ((i, page) in doc.pages.withIndex()) {
                if (pageIndex >= 0 && i != pageIndex) continue
                val geo = PageGeometry(page)
                val m = geo.displayToUser()
                val p1 = m.transformPoint(l * geo.width, t * geo.height)
                val p2 = m.transformPoint(r * geo.width, b * geo.height)
                val box = PDRectangle(min(p1.x, p2.x), min(p1.y, p2.y), kotlin.math.abs(p2.x - p1.x), kotlin.math.abs(p2.y - p1.y))
                page.cropBox = box
                page.trimBox = box
            }
            doc.save(File(out))
        }
    }

    // ---------------------------------------------------------------- security

    fun protect(inPath: String, out: String, password: String, allowPrint: Boolean, allowCopy: Boolean, allowEdit: Boolean) {
        withDoc(inPath) { doc ->
            val ap = AccessPermission().apply {
                setCanPrint(allowPrint); setCanPrintFaithful(allowPrint)
                setCanExtractContent(allowCopy); setCanExtractForAccessibility(true)
                setCanModify(allowEdit); setCanModifyAnnotations(allowEdit); setCanFillInForm(allowEdit); setCanAssembleDocument(allowEdit)
            }
            // A random owner password: nobody can lift the restrictions without the open password.
            val owner = java.util.UUID.randomUUID().toString() + password
            val policy = StandardProtectionPolicy(owner, password, ap).apply { encryptionKeyLength = 256 }
            doc.protect(policy)
            doc.save(File(out))
        }
    }

    fun unlock(inPath: String, out: String, password: String) {
        val doc = open(inPath, password)
        try {
            doc.isAllSecurityToBeRemoved = true
            doc.save(File(out))
        } finally {
            doc.close()
        }
    }

    // ---------------------------------------------------------------- compare / misc

    fun pageTexts(path: String): List<String> = withDoc(path) { doc ->
        val s = PDFTextStripper().apply { sortByPosition = true }
        (1..doc.numberOfPages).map { n ->
            s.startPage = n; s.endPage = n
            s.getText(doc)
        }
    }

    fun zip(paths: List<String>, out: String) {
        ZipOutputStream(FileOutputStream(out)).use { z ->
            val used = HashSet<String>()
            for (p in paths) {
                val f = File(p)
                var name = f.name
                var k = 2
                while (!used.add(name)) name = "${f.nameWithoutExtension} ($k).${f.extension}".also { k++ }
                z.putNextEntry(ZipEntry(name))
                f.inputStream().use { it.copyTo(z) }
                z.closeEntry()
            }
        }
    }
}
