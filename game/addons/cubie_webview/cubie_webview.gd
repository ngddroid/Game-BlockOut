class_name CubieWebViewBridge
extends RefCounted

## Small static wrapper around the "CubieWebView" Android plugin singleton.
##
## Usage:
##     if CubieWebViewBridge.is_available():
##         CubieWebViewBridge.connect_closed(_on_legal_closed)
##         CubieWebViewBridge.open_html(FileAccess.get_file_as_string("res://assets/legal/terms.html"))
##     else:
##         pass # Desktop / editor fallback (e.g. a RichTextLabel screen).
##
## The plugin emits "webview_closed" whenever the overlay closes (Back, the page's back
## button, or close()). It is also emitted if the overlay could not be opened.

const SINGLETON_NAME := "CubieWebView"
const SIGNAL_CLOSED := "webview_closed"


## True on Android exports that include the plugin.
static func is_available() -> bool:
	return Engine.has_singleton(SINGLETON_NAME)


## The plugin singleton, or null when it is not available (desktop, editor, iOS, ...).
static func singleton() -> Object:
	if is_available():
		return Engine.get_singleton(SINGLETON_NAME)
	return null


## Shows a full HTML document in the full-screen overlay. Does nothing if unavailable.
static func open_html(html: String) -> void:
	var plugin = singleton() # Untyped: plugin methods are resolved at runtime.
	if plugin:
		plugin.open_html(html)


## Reads an HTML file (e.g. "res://assets/legal/privacy.html") and shows it.
## Returns false if the plugin is unavailable or the file could not be read.
static func open_file(path: String) -> bool:
	if not is_available():
		return false
	var html := FileAccess.get_file_as_string(path)
	if html.is_empty():
		push_warning("CubieWebView: could not read %s (error %d)" % [path, FileAccess.get_open_error()])
		return false
	open_html(html)
	return true


static func close() -> void:
	var plugin = singleton() # Untyped: plugin methods are resolved at runtime.
	if plugin:
		plugin.close()


static func is_open() -> bool:
	var plugin = singleton() # Untyped: plugin methods are resolved at runtime.
	return plugin != null and plugin.is_open()


## Connects a callable to the plugin's "webview_closed" signal (once per callable).
static func connect_closed(callable: Callable) -> void:
	var plugin = singleton() # Untyped: plugin methods are resolved at runtime.
	if plugin and not plugin.is_connected(SIGNAL_CLOSED, callable):
		plugin.connect(SIGNAL_CLOSED, callable)


static func disconnect_closed(callable: Callable) -> void:
	var plugin = singleton() # Untyped: plugin methods are resolved at runtime.
	if plugin and plugin.is_connected(SIGNAL_CLOSED, callable):
		plugin.disconnect(SIGNAL_CLOSED, callable)
