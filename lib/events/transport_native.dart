import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart';
import 'package:http/io_client.dart';

Client connect(String? pin) {
  if (pin == null) return IOClient();
  // A Mac host uses its own certificate. Do not trust the system's other
  // roots on this connection, including when reconnecting at a new address.
  final client = HttpClient(context: SecurityContext(withTrustedRoots: false))
    ..badCertificateCallback = (certificate, host, port) =>
        sha256.convert(certificate.der).toString() == pin;
  return IOClient(client);
}
