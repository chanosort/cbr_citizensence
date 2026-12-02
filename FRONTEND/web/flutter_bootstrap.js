{{flutter_js}}
{{flutter_build_config}}

// CanvasKit uses the JavaScript build and does not require SharedArrayBuffer
// or cross-origin isolation headers from the web server.
_flutter.loader.load({
  config: {
    renderer: "canvaskit",
  },
});
