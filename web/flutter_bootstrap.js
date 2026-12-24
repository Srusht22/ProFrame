// Flutter's own bootstrap, with two changes.
//
// By default the web build fetches its renderer from Google's CDN at startup,
// so the app would not open in a workshop with no internet — even though the
// renderer is built into this bundle. `canvasKitBaseUrl` points Flutter at
// that copy instead.
//
// And the application is made ready at once, but only starts once the mark on
// the page has been put together (`markIsWhole`, in index.html): otherwise a
// quick phone would show half of it.
{{flutter_js}}
{{flutter_build_config}}

// Read twice, by what fetches the renderer and by what starts it.
const settings = {
  canvasKitBaseUrl: "canvaskit/",
};

_flutter.loader.load({
  config: settings,
  onEntrypointLoaded: async function (engine) {
    const app = await engine.initializeEngine(settings);
    await window.markIsWhole;
    await app.runApp();
  },
  serviceWorkerSettings: {
    serviceWorkerVersion: {{flutter_service_worker_version}},
  },
});
