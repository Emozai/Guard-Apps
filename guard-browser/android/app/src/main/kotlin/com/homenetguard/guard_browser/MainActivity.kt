package com.homenetguard.guard_browser

import android.annotation.TargetApi
import android.graphics.Bitmap
import android.net.http.SslError
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Message
import android.view.KeyEvent
import android.webkit.ClientCertRequest
import android.webkit.HttpAuthHandler
import android.webkit.RenderProcessGoneDetail
import android.webkit.SafeBrowsingResponse
import android.webkit.SslErrorHandler
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi
import java.io.ByteArrayInputStream
import java.util.concurrent.ConcurrentHashMap

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(ContentBlockerPlugin())
    }
}

/**
 * Blocks requests to tracker domains inside the browser's web views.
 *
 * The webview_flutter plugin owns each WebView's WebViewClient. We wrap that
 * client in [BlockingWebViewClient], which refuses third-party requests to
 * domains on the block list and hands every other callback to the original
 * client unchanged.
 */
class ContentBlockerPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    class PageState {
        @Volatile var enabled: Boolean = true
        @Volatile var pageEntry: String? = null
    }

    private var binding: FlutterPlugin.FlutterPluginBinding? = null
    private var channel: MethodChannel? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val states = ConcurrentHashMap<Long, PageState>()

    @Volatile private var blocklist: Set<String> = emptySet()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        this.binding = binding
        channel = MethodChannel(binding.binaryMessenger, "guard_browser/blocker").also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        this.binding = null
    }

    /** The block-list entry [host] falls under, e.g. "a.b.doubleclick.net" -> "doubleclick.net". */
    fun matchEntry(host: String?): String? {
        if (host.isNullOrEmpty()) return null
        var h = host.lowercase()
        while (true) {
            if (blocklist.contains(h)) return h
            val dot = h.indexOf('.')
            if (dot < 0) return null
            h = h.substring(dot + 1)
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setBlocklist" -> {
                val domains = call.argument<List<String>>("domains") ?: emptyList()
                blocklist = domains.map { it.lowercase() }.toHashSet()
                // WebView.getWebViewClient() needs Android 8.0 (API 26).
                result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            }
            "attach" -> {
                val id = call.argument<Number>("id")?.toLong()
                val b = binding
                if (id == null || b == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                    result.success(false)
                    return
                }
                val webView = WebViewFlutterAndroidExternalApi.getWebView(b, id)
                if (webView == null) {
                    result.success(false)
                    return
                }
                val state = states.getOrPut(id) { PageState() }
                val current = webView.webViewClient
                if (current !is BlockingWebViewClient) {
                    webView.webViewClient = BlockingWebViewClient(current, state, this) { host ->
                        mainHandler.post {
                            channel?.invokeMethod("blocked", mapOf("id" to id, "host" to host))
                        }
                    }
                }
                result.success(true)
            }
            "configure" -> {
                val id = call.argument<Number>("id")?.toLong()
                if (id != null) {
                    val state = states.getOrPut(id) { PageState() }
                    state.enabled = call.argument<Boolean>("enabled") ?: true
                    state.pageEntry = matchEntry(call.argument<String>("pageHost"))
                }
                result.success(true)
            }
            "detach" -> {
                call.argument<Number>("id")?.toLong()?.let { states.remove(it) }
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }
}

/** Delegates everything to [inner], except requests to trackers, which get an empty 403. */
@TargetApi(Build.VERSION_CODES.O) // only installed on Android 8.0+, see "attach"
@Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
class BlockingWebViewClient(
    private val inner: WebViewClient,
    private val state: ContentBlockerPlugin.PageState,
    private val plugin: ContentBlockerPlugin,
    private val onBlocked: (String) -> Unit,
) : WebViewClient() {

    override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
        if (state.enabled && !request.isForMainFrame) {
            val host = request.url.host
            val entry = plugin.matchEntry(host)
            // Don't block a tracker company's own site from loading its files.
            if (entry != null && entry != state.pageEntry) {
                onBlocked(host!!)
                return WebResourceResponse(
                    "text/plain", "utf-8", 403, "Blocked", emptyMap(),
                    ByteArrayInputStream(ByteArray(0)),
                )
            }
        }
        return inner.shouldInterceptRequest(view, request)
    }

    override fun shouldInterceptRequest(view: WebView, url: String): WebResourceResponse? =
        inner.shouldInterceptRequest(view, url)

    override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
        inner.shouldOverrideUrlLoading(view, request)

    override fun shouldOverrideUrlLoading(view: WebView, url: String): Boolean =
        inner.shouldOverrideUrlLoading(view, url)

    override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) =
        inner.onPageStarted(view, url, favicon)

    override fun onPageFinished(view: WebView, url: String) = inner.onPageFinished(view, url)

    override fun onLoadResource(view: WebView, url: String) = inner.onLoadResource(view, url)

    override fun onPageCommitVisible(view: WebView, url: String) =
        inner.onPageCommitVisible(view, url)

    override fun onTooManyRedirects(view: WebView, cancelMsg: Message, continueMsg: Message) =
        inner.onTooManyRedirects(view, cancelMsg, continueMsg)

    override fun onReceivedError(view: WebView, errorCode: Int, description: String, failingUrl: String) =
        inner.onReceivedError(view, errorCode, description, failingUrl)

    override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) =
        inner.onReceivedError(view, request, error)

    override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, errorResponse: WebResourceResponse) =
        inner.onReceivedHttpError(view, request, errorResponse)

    override fun onFormResubmission(view: WebView, dontResend: Message, resend: Message) =
        inner.onFormResubmission(view, dontResend, resend)

    override fun doUpdateVisitedHistory(view: WebView, url: String, isReload: Boolean) =
        inner.doUpdateVisitedHistory(view, url, isReload)

    override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) =
        inner.onReceivedSslError(view, handler, error)

    override fun onReceivedClientCertRequest(view: WebView, request: ClientCertRequest) =
        inner.onReceivedClientCertRequest(view, request)

    override fun onReceivedHttpAuthRequest(view: WebView, handler: HttpAuthHandler, host: String, realm: String) =
        inner.onReceivedHttpAuthRequest(view, handler, host, realm)

    override fun shouldOverrideKeyEvent(view: WebView, event: KeyEvent): Boolean =
        inner.shouldOverrideKeyEvent(view, event)

    override fun onUnhandledKeyEvent(view: WebView, event: KeyEvent) =
        inner.onUnhandledKeyEvent(view, event)

    override fun onScaleChanged(view: WebView, oldScale: Float, newScale: Float) =
        inner.onScaleChanged(view, oldScale, newScale)

    override fun onReceivedLoginRequest(view: WebView, realm: String, account: String?, args: String) =
        inner.onReceivedLoginRequest(view, realm, account, args)

    override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean =
        inner.onRenderProcessGone(view, detail)

    override fun onSafeBrowsingHit(
        view: WebView,
        request: WebResourceRequest,
        threatType: Int,
        callback: SafeBrowsingResponse,
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            inner.onSafeBrowsingHit(view, request, threatType, callback)
        }
    }
}
