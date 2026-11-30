package com.aiworkseveryday.paperpen

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.provider.OpenableColumns
import java.io.File
import android.os.Looper
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    private var channel: MethodChannel? = null
    private var pendingFile: Map<String, String>? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        worker.execute {
            val f = readIncoming(intent) ?: return@execute
            main.post { channel?.invokeMethod("openFile", f) }
        }
    }

    /** Copies a PDF shared/opened from another app into our cache. */
    private fun readIncoming(intent: Intent?): Map<String, String>? {
        if (intent == null) return null
        val uri: Uri = when (intent.action) {
            Intent.ACTION_VIEW, Intent.ACTION_EDIT -> intent.data
            Intent.ACTION_SEND -> if (Build.VERSION.SDK_INT >= 33)
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            else @Suppress("DEPRECATION") (intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri)
            else -> null
        } ?: return null
        return try {
            var name = uri.lastPathSegment?.substringAfterLast('/') ?: "document.pdf"
            if (uri.scheme == "content") {
                contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                    if (c.moveToFirst() && !c.isNull(0)) name = c.getString(0)
                }
            }
            if (!name.lowercase().endsWith(".pdf")) name += ".pdf"
            val dir = File(cacheDir, "incoming").apply { mkdirs() }
            val out = File(dir, "${System.currentTimeMillis()}.pdf")
            val input = if (uri.scheme == "file") File(uri.path!!).inputStream() else contentResolver.openInputStream(uri)
            input!!.use { i -> out.outputStream().use { o -> i.copyTo(o) } }
            mapOf("name" to name, "path" to out.absolutePath)
        } catch (e: Exception) {
            null
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        PDFBoxResourceLoader.init(applicationContext)
        PdfEngine.fontLoader = { name -> assets.open("fonts/$name") }
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "paperpen/pdf")
        channel = ch
        val startIntent = intent
        worker.execute { pendingFile = readIncoming(startIntent) }
        ch.setMethodCallHandler { call, result ->
                worker.execute {
                    try {
                        val value = handle(call)
                        main.post { result.success(value) }
                    } catch (e: Throwable) {
                        main.post { result.error("pdf", e.message ?: e.javaClass.simpleName, null) }
                    }
                }
            }
    }

    private fun handle(call: MethodCall): Any? {
        fun s(k: String) = call.argument<String>(k)!!
        fun i(k: String) = call.argument<Int>(k)!!
        fun f(k: String) = call.argument<Double>(k)!!.toFloat()
        fun b(k: String) = call.argument<Boolean>(k) ?: false
        return when (call.method) {
            "initialFile" -> pendingFile.also { pendingFile = null }
            "analyzePage" -> PdfEngine.analyzePage(s("path"), i("page"))
            "editRun" -> PdfEngine.editRun(s("in"), s("out"), i("page"), i("runId"), s("text"), b("allowFallback"))
            "addText" -> PdfEngine.addText(
                s("in"), s("out"), i("page"), f("x"), f("baseline"), f("size"), i("color"), s("text"),
                i("fontRunId"), s("stdFont"), b("allowFallback"),
            )
            "addImage" -> { PdfEngine.addImage(s("in"), s("out"), i("page"), f("x"), f("y"), f("w"), f("h"), s("png")); true }
            "addInk" -> {
                PdfEngine.addInk(
                    s("in"), s("out"), i("page"), call.argument<List<List<Double>>>("strokes")!!,
                    i("color"), f("width"), f("alpha"), b("multiply"),
                ); true
            }
            "addRect" -> {
                PdfEngine.addRect(s("in"), s("out"), i("page"), f("x"), f("y"), f("w"), f("h"), i("color"), f("alpha"), b("multiply")); true
            }
            "rotatePage" -> { PdfEngine.rotatePage(s("in"), s("out"), i("page"), i("delta")); true }
            "deletePage" -> { PdfEngine.deletePage(s("in"), s("out"), i("page")); true }
            "redact" -> PdfEngine.redact(s("in"), s("out"), i("page"), call.argument<List<List<Double>>>("rects")!!, cacheDir)
            // ---- whole-document tools
            "info" -> ToolsEngine.info(s("path"))
            "merge" -> { ToolsEngine.merge(call.argument<List<String>>("paths")!!, s("out")); true }
            "organize" -> { ToolsEngine.organize(s("in"), s("out"), call.argument<List<Map<String, Int>>>("pages")!!); true }
            "split" -> ToolsEngine.split(s("in"), s("outDir"), s("name"), call.argument<List<List<Int>>>("groups")!!)
            "compress" -> ToolsEngine.compress(s("in"), s("out"), i("level"))
            "repair" -> { ToolsEngine.repair(s("in"), s("out")); true }
            "pdfToImages" -> ToolsEngine.pdfToImages(
                s("in"), s("outDir"), s("name"), i("dpi"), b("png"), call.argument<List<Int>>("pages"),
            )
            "extractImages" -> ToolsEngine.extractImages(s("in"), s("outDir"), s("name"))
            "imagesToPdf" -> {
                ToolsEngine.imagesToPdf(call.argument<List<String>>("images")!!, s("out"), s("size"), s("orientation"), f("margin")); true
            }
            "pageNumbers" -> {
                ToolsEngine.pageNumbers(
                    s("in"), s("out"), i("position"), i("start"), s("format"), f("size"), f("margin"), i("color"), b("skipFirst"),
                ); true
            }
            "watermark" -> {
                ToolsEngine.watermark(
                    s("in"), s("out"), call.argument<String>("text"), call.argument<String>("image"), f("size"), i("color"),
                    f("opacity"), f("rotation"), s("mode"), b("under"),
                ); true
            }
            "crop" -> { ToolsEngine.crop(s("in"), s("out"), f("l"), f("t"), f("r"), f("b"), i("page")); true }
            "protect" -> {
                ToolsEngine.protect(s("in"), s("out"), s("password"), b("allowPrint"), b("allowCopy"), b("allowEdit")); true
            }
            "unlock" -> { ToolsEngine.unlock(s("in"), s("out"), s("password")); true }
            "pageTexts" -> ToolsEngine.pageTexts(s("path"))
            "zip" -> { ToolsEngine.zip(call.argument<List<String>>("paths")!!, s("out")); true }
            else -> throw IllegalArgumentException("Unknown method ${call.method}")
        }
    }
}
