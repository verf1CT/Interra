import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// код родительского контроля биллинг присылает одной sms и потом только
/// спрашивает его. запоминаем код после первого принятого ввода, отдельно
/// для каждого лицевого счёта, чтобы абонент не искал старую sms
class ParentalCode {
  static const _storage = FlutterSecureStorage();

  static String _key(String account) => 'parental_code_$account';

  static Future<String?> read(String account) async {
    try {
      return await _storage.read(key: _key(account));
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(String account, String code) async {
    try {
      await _storage.write(key: _key(account), value: code);
    } catch (_) {}
  }

  static Future<void> forget(String account) async {
    try {
      await _storage.delete(key: _key(account));
    } catch (_) {}
  }
}
