package `in`.nohumans.chikuu.chikuu_phone

import android.graphics.Bitmap
import android.net.http.SslError
import android.os.Build
import android.os.Message
import android.view.KeyEvent
import android.view.ViewGroup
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
import androidx.annotation.RequiresApi
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi

/**
 * Keeps a dead WebView renderer from closing the app. webview_flutter_android 4.14.1 does not
 * handle onRenderProcessGone, and Android then kills the app. Dart calls `guard(id)` on the
 * `chikuu/webview` channel with a WebView's identifier (AndroidWebViewController.webViewIdentifier);
 * its client is wrapped so that, when its renderer dies, the WebView is detached and destroyed and
 * Dart gets `gone(id, didCrash)` to make a new one. Android 8+ only (onRenderProcessGone is API 26).
 */
class WebViewGuardPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var binding: FlutterPlugin.FlutterPluginBinding? = null
    private var channel: MethodChannel? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        this.binding = binding
        channel = MethodChannel(binding.binaryMessenger, "chikuu/webview").also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        this.binding = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "guard" -> result.success(guard(call.argument<Number>("id")?.toLong()))
            else -> result.notImplemented()
        }
    }

    /** True when the WebView [id] is guarded (now or before). */
    private fun guard(id: Long?): Boolean {
        if (id == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val b = binding ?: return false
        val view = WebViewFlutterAndroidExternalApi.getWebView(b, id) ?: return false
        val current = view.webViewClient
        if (current is GuardClient) return true
        view.webViewClient = GuardClient(current) { didCrash ->
            channel?.invokeMethod("gone", mapOf("id" to id, "didCrash" to didCrash))
        }
        return true
    }
}

/** Passes every callback to [inner] (the plugin's client) and handles a dead renderer itself. */
@RequiresApi(Build.VERSION_CODES.O)
@Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
private class GuardClient(private val inner: WebViewClient, private val onGone: (Boolean) -> Unit) : WebViewClient() {
    override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
        (view.parent as? ViewGroup)?.removeView(view)
        view.destroy()
        onGone(detail.didCrash())
        return true // handled: the app stays up
    }

    override fun shouldOverrideUrlLoading(view: WebView, url: String): Boolean = inner.shouldOverrideUrlLoading(view, url)
    override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
        inner.shouldOverrideUrlLoading(view, request)
    override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) = inner.onPageStarted(view, url, favicon)
    override fun onPageFinished(view: WebView, url: String) = inner.onPageFinished(view, url)
    override fun onLoadResource(view: WebView, url: String) = inner.onLoadResource(view, url)
    override fun onPageCommitVisible(view: WebView, url: String) = inner.onPageCommitVisible(view, url)
    override fun shouldInterceptRequest(view: WebView, url: String): WebResourceResponse? =
        inner.shouldInterceptRequest(view, url)
    override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? =
        inner.shouldInterceptRequest(view, request)
    override fun onTooManyRedirects(view: WebView, cancelMsg: Message, continueMsg: Message) =
        inner.onTooManyRedirects(view, cancelMsg, continueMsg)
    override fun onReceivedError(view: WebView, errorCode: Int, description: String?, failingUrl: String?) =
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
    override fun shouldOverrideKeyEvent(view: WebView, event: KeyEvent): Boolean = inner.shouldOverrideKeyEvent(view, event)
    override fun onUnhandledKeyEvent(view: WebView, event: KeyEvent) = inner.onUnhandledKeyEvent(view, event)
    override fun onScaleChanged(view: WebView, oldScale: Float, newScale: Float) = inner.onScaleChanged(view, oldScale, newScale)
    override fun onReceivedLoginRequest(view: WebView, realm: String, account: String?, args: String) =
        inner.onReceivedLoginRequest(view, realm, account, args)
    @RequiresApi(Build.VERSION_CODES.O_MR1)
    override fun onSafeBrowsingHit(view: WebView, request: WebResourceRequest, threatType: Int, callback: SafeBrowsingResponse) =
        inner.onSafeBrowsingHit(view, request, threatType, callback)
}
