/// Device capabilities used for logging. Unsupported ones stay hidden.
class HealthDevice {
  const HealthDevice._();
  static bool get canListen => false;
  static Future<String> listen() async => '!unsupported';
  static void stopListening() {}
  static bool get canScan => false;
  static Future<String> scan() async => '';
  static bool get canNotify => false;
  static Future<bool> askNotify() async => false;
  static void notify(String key, String title, String body) {}
}
