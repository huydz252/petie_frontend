/// Web has no local notification plugin implementation in this app.
///
/// Keep the same entry points as the native implementation so the shared
/// repository can compile without loading Android/iOS notification plugins.
class Notifications {
  static Future<void> initialize() async {}

  static Future<void> enablePush(dynamic api) async {}

  static Future<void> remind(dynamic medical) async {}

  static Future<void> cancelReminder(String id) async {}
}
