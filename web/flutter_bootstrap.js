{{flutter_js}}
{{flutter_build_config}}

async function startPetie() {
  if ('serviceWorker' in navigator) {
    const registration = await navigator.serviceWorker.getRegistration();
    const workers = registration
      ? [registration.active, registration.waiting, registration.installing]
      : [];
    const hasFlutterWorker = workers.some(
      (worker) =>
        worker &&
        new URL(worker.scriptURL).pathname.endsWith('/flutter_service_worker.js'),
    );

    if (registration && hasFlutterWorker) {
      await registration.unregister();

      // The current page remains controlled by its old worker until navigation.
      // Reload once so the app entrypoint is fetched from the new build.
      if (navigator.serviceWorker.controller) {
        window.location.reload();
        return;
      }
    }
  }

  _flutter.loader.load();
}

startPetie().catch((error) => {
  console.warn('Could not update the Flutter service worker:', error);
  _flutter.loader.load();
});
