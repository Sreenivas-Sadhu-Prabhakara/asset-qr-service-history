// Serve the rendering engine from this app's own files instead of Google's
// CDN. Flutter's default `canvasKitBaseUrl` points at www.gstatic.com, which
// would make an app that promises no network calls fetch several megabytes
// from a third party on first run - and fail entirely on a site with no
// signal, which is where this app is used. `flutter build web` already copies
// the engine into canvaskit/ next to this file; this points at that copy.
{{flutter_js}}
{{flutter_build_config}}

_flutter.loader.load({
  config: {
    canvasKitBaseUrl: 'canvaskit/',
  },
});
