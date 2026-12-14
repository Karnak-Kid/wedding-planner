import 'package:http/http.dart';

Client connect(String? pin) {
  if (pin != null) throw UnsupportedError('Use the native app for Mac hosts.');
  return Client();
}
