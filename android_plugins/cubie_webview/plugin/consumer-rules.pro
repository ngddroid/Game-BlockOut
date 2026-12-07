# Godot looks the plugin class up by name (manifest meta-data) and calls the
# @UsedByGodot methods by reflection; the WebView calls @JavascriptInterface methods.
-keep class com.ngstudio.cubiegates.webview.CubieWebViewPlugin { *; }
-keepclassmembers class com.ngstudio.cubiegates.webview.** {
    @android.webkit.JavascriptInterface <methods>;
}
