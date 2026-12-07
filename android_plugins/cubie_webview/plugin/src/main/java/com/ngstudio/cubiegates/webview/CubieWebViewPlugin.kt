package com.ngstudio.cubiegates.webview

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Dialog
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.net.Uri
import android.os.Build
import android.util.Log
import android.view.View
import android.view.ViewGroup
import android.view.Window
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import java.util.Locale
import kotlin.math.max

/**
 * CubieWebView: a Godot 4.x Android plugin (plugin API v2) that shows an HTML string in a
 * full-screen, immersive WebView overlay drawn above the game. Cubie Gates uses it for the
 * in-app Terms of Service and Privacy Policy screens.
 *
 * GDScript API (singleton "CubieWebView"):
 *  - open_html(html: String)   show (or replace) the overlay with the given HTML document
 *  - close()                   close the overlay
 *  - is_open() -> bool         whether the overlay is showing (or about to show)
 *  - signal webview_closed     emitted whenever the overlay closes (Back, CubieApp.close(), close())
 *
 * Page-side API: `window.CubieApp.close()` closes the overlay. The page also receives the
 * display safe area as CSS custom properties (`--cubie-safe-top/right/bottom/left`, in CSS px)
 * so its header can sit below a notch or camera cutout.
 */
class CubieWebViewPlugin(godot: Godot) : GodotPlugin(godot) {

    companion object {
        private const val TAG = "CubieWebView"
        private const val PLUGIN_NAME = "CubieWebView"
        private const val SIGNAL_CLOSED = "webview_closed"
        private const val BASE_URL = "https://appassets.androidplatform.net/"
        private const val BASE_HOST = "appassets.androidplatform.net"
        private const val JS_INTERFACE_NAME = "CubieApp"

        /** Same deep indigo as the game's clear colour and boot splash, so nothing flashes white. */
        private val BACKGROUND_COLOR = Color.rgb(0x1B, 0x12, 0x40)
    }

    /** The overlay currently showing. Only touched on the UI (host) thread. */
    private var overlay: Overlay? = null

    /** Read from the Godot render thread by is_open(). */
    @Volatile
    private var openFlag = false

    override fun getPluginName(): String = PLUGIN_NAME

    override fun getPluginSignals(): Set<SignalInfo> = setOf(SignalInfo(SIGNAL_CLOSED))

    // ---------------------------------------------------------------------------------------
    // Methods exposed to GDScript
    // ---------------------------------------------------------------------------------------

    /** Shows [html] full screen. If the overlay is already open, its page is replaced. */
    @UsedByGodot
    fun open_html(html: String) {
        openFlag = true
        runOnHostThread { showOrReplace(html) }
    }

    /** Closes the overlay if it is open. `webview_closed` is emitted once it has closed. */
    @UsedByGodot
    fun close() {
        runOnHostThread { overlay?.dismiss() }
    }

    @UsedByGodot
    fun is_open(): Boolean = openFlag

    // ---------------------------------------------------------------------------------------
    // Host activity lifecycle
    // ---------------------------------------------------------------------------------------

    override fun onMainPause() {
        overlay?.webView?.onPause()
    }

    override fun onMainResume() {
        overlay?.webView?.onResume()
    }

    override fun onMainDestroy() {
        // The activity is going away: remove the window to avoid leaking it, without
        // emitting a signal into an engine that is shutting down.
        overlay?.dismiss(emitSignal = false)
        overlay = null
        openFlag = false
    }

    // ---------------------------------------------------------------------------------------
    // Internals (UI thread)
    // ---------------------------------------------------------------------------------------

    private fun showOrReplace(html: String) {
        overlay?.let {
            it.load(html)
            return
        }

        val hostActivity = activity
        if (hostActivity == null || hostActivity.isFinishing || hostActivity.isDestroyed) {
            Log.w(TAG, "open_html: no running activity; nothing to show.")
            failOpen()
            return
        }

        var created: Overlay? = null
        try {
            created = Overlay(hostActivity)
            overlay = created
            created.show()
            created.load(html)
        } catch (e: Exception) {
            // For example the system WebView package is missing or being updated.
            Log.e(TAG, "open_html: could not create the WebView overlay.", e)
            overlay = null
            created?.abandon()
            failOpen()
        }
    }

    /** Opening failed; report it as "closed" so the game never waits for a screen that won't come. */
    private fun failOpen() {
        openFlag = false
        emitSignal(SIGNAL_CLOSED)
    }

    private fun onOverlayDismissed(dismissed: Overlay, emit: Boolean) {
        if (overlay === dismissed) {
            overlay = null
            openFlag = false
        }
        if (emit) {
            emitSignal(SIGNAL_CLOSED)
        }
    }

    /** Opens http(s), mailto: and tel: links in other apps. Never navigates inside the WebView. */
    private fun handleNavigation(uri: Uri): Boolean {
        when (uri.scheme?.lowercase(Locale.ROOT)) {
            "http", "https" -> {
                if (BASE_HOST.equals(uri.host, ignoreCase = true)) {
                    // Our own document: allow in-page anchors (#section) only.
                    val path = uri.path.orEmpty()
                    return !(uri.fragment != null && (path.isEmpty() || path == "/"))
                }
                openExternally(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
            }
            "mailto" -> openExternally(Intent(Intent.ACTION_SENDTO, uri))
            "tel" -> openExternally(Intent(Intent.ACTION_DIAL, uri))
            else -> Log.w(TAG, "Blocked navigation to unsupported URL scheme: ${uri.scheme}")
        }
        return true
    }

    private fun openExternally(intent: Intent) {
        val hostActivity = activity ?: return
        try {
            hostActivity.startActivity(intent)
        } catch (e: ActivityNotFoundException) {
            Log.w(TAG, "No app can handle ${intent.data}", e)
        } catch (e: SecurityException) {
            Log.w(TAG, "Not allowed to open ${intent.data}", e)
        }
    }

    /**
     * One full-screen dialog window holding a WebView. A separate window (rather than a view
     * added to Godot's layout) means Back is delivered here and never reaches the game.
     */
    private inner class Overlay(private val host: Activity) {

        private val root = FrameLayout(host)
        val webView: WebView = WebView(host)
        private val dialog = Dialog(host, android.R.style.Theme_Material_NoActionBar_Fullscreen)

        /** Safe area in CSS px: left, top, right, bottom. */
        private val safeArea = FloatArray(4)
        private var laidOut = false
        private var pendingHtml: String? = null
        private var pageLoaded = false
        private var emitOnDismiss = true
        private var dismissed = false
        private var webViewDestroyed = false

        init {
            root.setBackgroundColor(BACKGROUND_COLOR)
            configureWebView()
            root.addView(
                webView,
                FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            )

            root.setOnApplyWindowInsetsListener { _, insets ->
                updateSafeArea(insets)
                insets // Pass through so the WebView can also report env(safe-area-inset-*).
            }

            dialog.requestWindowFeature(Window.FEATURE_NO_TITLE)
            dialog.setCancelable(true) // Back key / back gesture closes the overlay.
            dialog.setCanceledOnTouchOutside(false)
            dialog.setContentView(
                root,
                ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            )
            dialog.setOnDismissListener {
                dismissed = true
                destroyWebView()
                onOverlayDismissed(this, emitOnDismiss)
            }
            dialog.window?.let { configureWindow(it) }
        }

        fun show() {
            val window = dialog.window
            // Show the window unfocusable first, so the system doesn't briefly reveal the
            // status / navigation bars while focus moves from the immersive game to the dialog.
            window?.addFlags(WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE)
            dialog.show()
            window?.clearFlags(WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE)
            window?.let { hideSystemBars(it) }

            // Runs after the first layout pass, when the window insets are known, so the page's
            // first paint already has the right safe-area padding.
            root.post {
                laidOut = true
                pendingHtml?.let { html ->
                    pendingHtml = null
                    loadNow(html)
                }
            }
        }

        fun load(html: String) {
            if (dismissed) return
            if (laidOut) loadNow(html) else pendingHtml = html
        }

        fun dismiss(emitSignal: Boolean = true) {
            if (dismissed) return
            emitOnDismiss = emitSignal
            try {
                dialog.dismiss()
            } catch (e: IllegalArgumentException) {
                // The window was already detached together with its activity.
                Log.w(TAG, "Overlay window already gone.", e)
                dismissed = true
                destroyWebView()
                onOverlayDismissed(this, emitSignal)
            }
        }

        /** Tears down an overlay whose setup failed part-way, without emitting a signal. */
        fun abandon() {
            emitOnDismiss = false
            if (!dismissed) {
                dismissed = true
                try {
                    dialog.dismiss()
                } catch (e: Exception) {
                    Log.w(TAG, "Overlay window could not be dismissed.", e)
                }
                destroyWebView()
            }
        }

        private fun loadNow(html: String) {
            pageLoaded = false
            webView.loadDataWithBaseURL(BASE_URL, injectSafeArea(html), "text/html", "utf-8", null)
        }

        @SuppressLint("SetJavaScriptEnabled", "JavascriptInterface")
        private fun configureWebView() {
            webView.setBackgroundColor(BACKGROUND_COLOR)
            webView.isHorizontalScrollBarEnabled = false

            webView.settings.apply {
                javaScriptEnabled = true
                javaScriptCanOpenWindowsAutomatically = false
                setSupportMultipleWindows(false)
                allowFileAccess = false
                allowContentAccess = false
                setSupportZoom(false)
                builtInZoomControls = false
                displayZoomControls = false
                useWideViewPort = true // Honour the page's <meta name="viewport"> (incl. viewport-fit=cover).
                loadWithOverviewMode = false
                domStorageEnabled = false
                setGeolocationEnabled(false)
                mediaPlaybackRequiresUserGesture = true
                // The pages are self-contained; never fetch anything from the network.
                blockNetworkLoads = true
            }

            if ((host.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
                // chrome://inspect for debug builds only.
                WebView.setWebContentsDebuggingEnabled(true)
            }

            webView.addJavascriptInterface(JsBridge(), JS_INTERFACE_NAME)

            webView.webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
                    handleNavigation(request.url)

                override fun onPageFinished(view: WebView, url: String?) {
                    pageLoaded = true
                    pushSafeAreaToPage()
                }
            }
        }

        @Suppress("DEPRECATION")
        private fun configureWindow(window: Window) {
            window.setBackgroundDrawable(ColorDrawable(BACKGROUND_COLOR))
            window.setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            // android.R.style.Animation defines no animations: the overlay appears and
            // disappears instantly instead of sliding or fading over the game.
            window.setWindowAnimations(android.R.style.Animation)
            window.clearFlags(
                WindowManager.LayoutParams.FLAG_DIM_BEHIND or
                    WindowManager.LayoutParams.FLAG_TRANSLUCENT_STATUS or
                    WindowManager.LayoutParams.FLAG_TRANSLUCENT_NAVIGATION
            )
            window.addFlags(
                WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS or
                    WindowManager.LayoutParams.FLAG_FULLSCREEN or
                    WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED
            )
            // Dark bars (with light icons) if the user swipes them into view.
            window.statusBarColor = BACKGROUND_COLOR
            window.navigationBarColor = BACKGROUND_COLOR
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                window.isStatusBarContrastEnforced = false
                window.isNavigationBarContrastEnforced = false
            }

            // Draw into the display cutout area; the page pads its header using the safe area.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val attrs = window.attributes
                attrs.layoutInDisplayCutoutMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                } else {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                }
                window.attributes = attrs
            }

            hideSystemBars(window)
        }

        /** Immersive sticky, like the game: bars hidden, a swipe shows them briefly. */
        @Suppress("DEPRECATION")
        private fun hideSystemBars(window: Window) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                window.setDecorFitsSystemWindows(false)
                window.insetsController?.let { controller ->
                    controller.hide(WindowInsets.Type.systemBars())
                    controller.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                    controller.setSystemBarsAppearance(
                        0,
                        WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS or
                            WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
                    )
                }
            } else {
                window.decorView.systemUiVisibility = (
                    View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or
                        View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or
                        View.SYSTEM_UI_FLAG_FULLSCREEN or
                        View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or
                        View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                    )
            }
        }

        @Suppress("DEPRECATION")
        private fun updateSafeArea(insets: WindowInsets) {
            var left: Int
            var top: Int
            var right: Int
            var bottom: Int
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                // Hidden bars report 0, so this is mostly the display cutout.
                val i = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
                left = i.left; top = i.top; right = i.right; bottom = i.bottom
            } else {
                left = insets.systemWindowInsetLeft
                top = insets.systemWindowInsetTop
                right = insets.systemWindowInsetRight
                bottom = insets.systemWindowInsetBottom
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    insets.displayCutout?.let { cutout ->
                        left = max(left, cutout.safeInsetLeft)
                        top = max(top, cutout.safeInsetTop)
                        right = max(right, cutout.safeInsetRight)
                        bottom = max(bottom, cutout.safeInsetBottom)
                    }
                }
            }

            val density = host.resources.displayMetrics.density.takeIf { it > 0f } ?: 1f
            val updated = floatArrayOf(left / density, top / density, right / density, bottom / density)
            if (!updated.contentEquals(safeArea)) {
                updated.copyInto(safeArea)
                if (pageLoaded) pushSafeAreaToPage()
            }
        }

        private fun cssPx(value: Float) = String.format(Locale.US, "%.2fpx", value)

        /** Adds the current safe area to the document before it is parsed (no first-frame jump). */
        private fun injectSafeArea(html: String): String {
            val style = "<style id=\"cubie-safe-area\">:root{" +
                "--cubie-safe-left:${cssPx(safeArea[0])};" +
                "--cubie-safe-top:${cssPx(safeArea[1])};" +
                "--cubie-safe-right:${cssPx(safeArea[2])};" +
                "--cubie-safe-bottom:${cssPx(safeArea[3])}}</style>"
            val headEnd = html.indexOf("</head>", ignoreCase = true)
            return if (headEnd >= 0) {
                html.substring(0, headEnd) + style + html.substring(headEnd)
            } else {
                style + html
            }
        }

        /** Updates the safe area on an already loaded page (inline style overrides the injected rule). */
        private fun pushSafeAreaToPage() {
            if (dismissed) return
            val js = "(function(){var s=document.documentElement.style;" +
                "s.setProperty('--cubie-safe-left','${cssPx(safeArea[0])}');" +
                "s.setProperty('--cubie-safe-top','${cssPx(safeArea[1])}');" +
                "s.setProperty('--cubie-safe-right','${cssPx(safeArea[2])}');" +
                "s.setProperty('--cubie-safe-bottom','${cssPx(safeArea[3])}');})();"
            webView.evaluateJavascript(js, null)
        }

        private fun destroyWebView() {
            if (webViewDestroyed) return
            webViewDestroyed = true
            try {
                webView.stopLoading()
                webView.removeJavascriptInterface(JS_INTERFACE_NAME)
                (webView.parent as? ViewGroup)?.removeView(webView)
                webView.destroy()
            } catch (e: Exception) {
                Log.w(TAG, "WebView cleanup failed.", e)
            }
        }

        /** Exposed to the page as `window.CubieApp`. Called on a WebView background thread. */
        private inner class JsBridge {
            @JavascriptInterface
            fun close() {
                root.post { dismiss() }
            }
        }
    }
}
