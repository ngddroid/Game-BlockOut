@tool
extends EditorPlugin

## Editor plugin that bundles the CubieWebView Android plugin (Godot Android plugin v2)
## into Android exports. Requires an Android export preset with "Use Gradle Build" enabled.

var _export_plugin: AndroidExportPlugin


func _enter_tree() -> void:
	_export_plugin = AndroidExportPlugin.new()
	add_export_plugin(_export_plugin)


func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null


class AndroidExportPlugin extends EditorExportPlugin:
	const PLUGIN_NAME := "CubieWebView"
	# Paths are relative to res://addons/.
	const DEBUG_AAR := "cubie_webview/bin/cubie_webview-debug.aar"
	const RELEASE_AAR := "cubie_webview/bin/cubie_webview-release.aar"


	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid


	func _get_android_libraries(platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		if debug:
			return PackedStringArray([DEBUG_AAR])
		return PackedStringArray([RELEASE_AAR])


	func _get_android_dependencies(platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		# The plugin only uses the Android framework and the Godot library, so no Maven
		# dependencies are needed.
		return PackedStringArray()


	func _get_name() -> String:
		return PLUGIN_NAME
