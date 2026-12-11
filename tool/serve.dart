import 'dart:io';

/// Serve the compiled Flutter app on loopback for local preview.
Future<void> main(List<String> args) async {
  final port = args.isEmpty ? 8765 : int.parse(args.single);
  final root = Directory('build/web').absolute;
  if (!File('${root.path}/index.html').existsSync()) {
    stderr.writeln(
      'Build the web app first with flutter build web --no-web-resources-cdn.',
    );
    exitCode = 1;
    return;
  }
  const types = {
    'html': 'text/html; charset=utf-8',
    'js': 'text/javascript; charset=utf-8',
    'json': 'application/json',
    'wasm': 'application/wasm',
    'css': 'text/css',
    'otf': 'font/otf',
    'ttf': 'font/ttf',
    'woff2': 'font/woff2',
    'png': 'image/png',
    'svg': 'image/svg+xml',
    'txt': 'text/plain; charset=utf-8',
  };
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  stdout.writeln('Everafter is available at http://127.0.0.1:${server.port}/');
  await server.forEach((request) async {
    final response = request.response;
    try {
      final segments = request.uri.pathSegments;
      if (!['GET', 'HEAD'].contains(request.method)) {
        response.statusCode = 405;
        return;
      }
      if (segments.any(
        (s) =>
            s == '..' ||
            s == '.' ||
            s.contains('/') ||
            s.contains('\\') ||
            s.contains(':') ||
            s.contains('\u0000'),
      )) {
        response.statusCode = 400;
        return;
      }
      final relative = segments.where((s) => s.isNotEmpty).join('/');
      final file = File(
        '${root.path}/${relative.isEmpty ? 'index.html' : relative}',
      );
      if (!await file.exists()) {
        response.statusCode = 404;
        return;
      }
      response.headers.contentType = ContentType.parse(
        types[file.path.split('.').last] ?? 'application/octet-stream',
      );
      response.headers.set('Cache-Control', 'no-cache');
      response.headers.set('X-Content-Type-Options', 'nosniff');
      if (request.method != 'HEAD') await response.addStream(file.openRead());
    } catch (_) {
      /* A browser may cancel an asset request on navigation. */
    } finally {
      await response.close();
    }
  });
}
