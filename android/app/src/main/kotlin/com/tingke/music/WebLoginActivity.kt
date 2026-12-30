package com.tingke.music

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView

/**
 * In-app official web login page. The user signs in inside a real WebView
 * (which is not hit by the QR risk control), and the activity returns the
 * resulting cookie string to Flutter once the required cookie appears.
 */
class WebLoginActivity : Activity() {
    private lateinit var webView: WebView
    private lateinit var cookieUrl: String
    private lateinit var requiredCookie: String
    private var autoClickLogin = false
    private val handler = Handler(Looper.getMainLooper())
    private var finished = false
    private var clickAttempts = 0

    private val poll =
        object : Runnable {
            override fun run() {
                if (finished) return
                val cookie = readCookies()
                if (!cookie.isNullOrBlank() && cookie.contains("$requiredCookie=")) {
                    finishWithCookie(cookie)
                    return
                }
                handler.postDelayed(this, 800)
            }
        }

    private fun readCookies(): String? {
        val urls = mutableListOf(cookieUrl)
        if (cookieUrl.contains("y.qq.com") || cookieUrl.contains("qq.com")) {
            urls.add("https://u.y.qq.com")
            urls.add("https://y.qq.com")
        }
        if (cookieUrl.contains("kugou.com")) {
            urls.add("https://www.kugou.com")
            urls.add("https://passport.kugou.com")
            urls.add("https://m.kugou.com")
        }
        val merged = LinkedHashMap<String, String>()
        for (url in urls) {
            val raw = CookieManager.getInstance().getCookie(url) ?: continue
            for (part in raw.split(";")) {
                val trimmed = part.trim()
                val index = trimmed.indexOf('=')
                if (index <= 0) continue
                val name = trimmed.substring(0, index).trim()
                val value = trimmed.substring(index + 1).trim()
                if (name.isNotEmpty() && value.isNotEmpty()) merged[name] = value
            }
        }
        if (merged.isEmpty()) return null
        return merged.entries.joinToString("; ") { "${it.key}=${it.value}" }
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val startUrl = intent.getStringExtra("url") ?: "https://music.163.com/"
        cookieUrl = intent.getStringExtra("cookieUrl") ?: "https://music.163.com"
        requiredCookie = intent.getStringExtra("requiredCookie") ?: "MUSIC_U"
        autoClickLogin = intent.getBooleanExtra("autoClickLogin", false)
        val title = intent.getStringExtra("title") ?: "登录"

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(android.graphics.Color.WHITE)
        }
        val bar =
            LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                setPadding(32, 24, 32, 24)
                gravity = Gravity.CENTER_VERTICAL
            }
        val label = TextView(this).apply {
            text = title
            textSize = 18f
        }
        val done = Button(this).apply {
            text = "完成"
            setOnClickListener {
                finishWithCookie(readCookies())
            }
        }
        bar.addView(label, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        bar.addView(done)
        webView = WebView(this).apply {
            setBackgroundColor(android.graphics.Color.WHITE)
        }
        root.addView(bar)
        root.addView(
            webView,
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f),
        )
        setContentView(root)

        val cookieManager = CookieManager.getInstance()
        cookieManager.setAcceptCookie(true)
        cookieManager.setAcceptThirdPartyCookies(webView, true)
        webView.settings.javaScriptEnabled = true
        webView.settings.domStorageEnabled = true
        webView.settings.userAgentString =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) " +
                "AppleWebKit/537.36 (KHTML, like Gecko) " +
                "Chrome/120.0 Safari/537.36"
        webView.settings.setSupportMultipleWindows(true)
        webView.webViewClient =
            object : WebViewClient() {
                override fun onPageFinished(view: WebView?, url: String?) {
                    super.onPageFinished(view, url)
                    val cookie = readCookies()
                    if (!cookie.isNullOrBlank() && cookie.contains("$requiredCookie=")) {
                        finishWithCookie(cookie)
                        return
                    }
                    if (autoClickLogin &&
                        url != null &&
                        url.contains("y.qq.com") &&
                        clickAttempts < 8
                    ) {
                        clickAttempts++
                        handler.postDelayed(
                            {
                                webView.evaluateJavascript(
                                    "(function(){" +
                                        "var s=['.top_login__link','.login__link'," +
                                        "'a[href*=\"login\"]','[class*=\"login\"] a'];" +
                                        "for(var i=0;i<s.length;i++){var e=document.querySelector(s[i]);" +
                                        "if(e){e.click();return 'clicked';}}return 'none';})()",
                                    null,
                                )
                            },
                            800,
                        )
                    }
                }
            }
        webView.webChromeClient =
            object : WebChromeClient() {
                override fun onCreateWindow(
                    view: WebView?,
                    isDialog: Boolean,
                    isUserGesture: Boolean,
                    resultMsg: android.os.Message?,
                ): Boolean {
                    val popup = WebView(this@WebLoginActivity)
                    popup.webViewClient =
                        object : WebViewClient() {
                            override fun shouldOverrideUrlLoading(
                                v: WebView?,
                                request: android.webkit.WebResourceRequest?,
                            ): Boolean {
                                val url = request?.url?.toString()
                                if (!url.isNullOrBlank()) {
                                    webView.loadUrl(url)
                                }
                                return true
                            }
                        }
                    val transport = resultMsg?.obj as? WebView.WebViewTransport
                    transport?.webView = popup
                    resultMsg?.sendToTarget()
                    return true
                }
            }
        webView.loadUrl(startUrl)
        handler.postDelayed(poll, 800)
    }

    private fun finishWithCookie(cookie: String?) {
        if (finished) return
        finished = true
        handler.removeCallbacks(poll)
        val data = Intent()
        if (!cookie.isNullOrBlank()) data.putExtra("cookie", cookie)
        setResult(
            if (!cookie.isNullOrBlank()) Activity.RESULT_OK else Activity.RESULT_CANCELED,
            data,
        )
        finish()
    }

    override fun onDestroy() {
        finished = true
        handler.removeCallbacks(poll)
        try {
            webView.destroy()
        } catch (_: Exception) {
            // Nothing to release.
        }
        super.onDestroy()
    }
}
