import 'package:flutter/widgets.dart';

/// Everything that is open on top of the application's page: dialogs, date
/// pickers, menus of a dropdown.
///
/// All of them go to the navigator of the application, above whatever page is
/// there. When the session ends the page becomes the login, and they would stay
/// over it with what they were showing. So the application takes them all away,
/// whoever opened them and whether or not they thought of it.
class SessionRoutes extends NavigatorObserver {
  final List<Route<dynamic>> _open = [];

  /// Removes them at once, with no exit animation: that would go on showing them
  /// over the login page. Whoever waits for one gets `null`, as if it had been
  /// cancelled.
  void closeAll() {
    for (final route in _open.reversed.toList(growable: false)) {
      if (route.isActive) navigator?.removeRoute(route);
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // The first one is the page itself.
    if (previousRoute != null) _open.add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _open.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _open.remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _open.indexOf(oldRoute);
    if (index >= 0 && newRoute != null) _open[index] = newRoute;
  }
}
