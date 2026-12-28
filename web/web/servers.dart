import 'package:iris_studio/server/page_activity.dart';
import 'package:iris_studio/server/server_hub.dart';
import 'package:iris_studio/server/server_profiles.dart';
import 'package:iris_studio/server/storage_area.dart';
import 'package:web/web.dart' as web;

import 'transports.dart';

/// The servers that this browser is paired with.
ServerHub browserServers() {
  final ServerHub hub = ServerHub(
    profiles: ServerProfileStore(
      local: StorageAreaKeyValueStore(
        _BrowserArea(() => web.window.localStorage),
        otherTabs: const web.EventStreamProvider<web.StorageEvent>('storage')
            .forTarget(web.window)
            .map((web.StorageEvent event) => event.key),
      ),
      session: StorageAreaKeyValueStore(
        _BrowserArea(() => web.window.sessionStorage),
      ),
    ),
    open: openTransport,
    pageOrigin: web.window.origin,
  );
  void note() => PageActivity.hidden = web.document.visibilityState == 'hidden';
  note();
  web.document.onVisibilityChange.listen((web.Event _) {
    note();
    if (!PageActivity.hidden) hub.wake();
  });
  const web.EventStreamProvider<web.Event>('online')
      .forTarget(web.window)
      .listen((web.Event _) => hub.wake());
  return hub;
}

/// localStorage or sessionStorage. A browser that blocks one throws when it is
/// asked for it, so that happens every time.
class _BrowserArea implements StorageArea {
  const _BrowserArea(this._storage);

  final web.Storage Function() _storage;

  @override
  String? getItem(String key) => _storage().getItem(key);

  @override
  void setItem(String key, String value) => _storage().setItem(key, value);

  @override
  void removeItem(String key) => _storage().removeItem(key);
}
