import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Says that another tab of this browser profile may have changed one of [keys]
/// of `localStorage`. What is there now has to be read by whoever listens.
///
/// The browser tells the **other** tabs, never the one that writes, through the
/// `storage` event. A tab that was frozen or kept in the back/forward cache gets
/// no event for what it missed, so coming back to it counts as a possible change
/// too. Nothing is polled.
Stream<void> localStorageChanges(Set<String> keys) {
  late final StreamController<void> controller;

  final onStorage = (web.StorageEvent event) {
    final key = event.key;
    // `null`: the whole storage was cleared.
    if (key == null || keys.contains(key)) controller.add(null);
  }.toJS;
  final onShown = (web.Event _) {
    if (web.document.visibilityState == 'visible') controller.add(null);
  }.toJS;

  controller = StreamController<void>.broadcast(
    onListen: () {
      web.window.addEventListener('storage', onStorage);
      web.window.addEventListener('pageshow', onShown);
      web.document.addEventListener('visibilitychange', onShown);
    },
    onCancel: () {
      web.window.removeEventListener('storage', onStorage);
      web.window.removeEventListener('pageshow', onShown);
      web.document.removeEventListener('visibilitychange', onShown);
    },
  );
  return controller.stream;
}
