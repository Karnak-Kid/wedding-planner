import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../planner.dart';
import 'transport_native.dart'
    if (dart.library.js_interop) 'transport_web.dart';

class EventFailure implements Exception {
  const EventFailure(this.message, {this.status, this.denied = false});
  final String message;
  final int? status;
  final bool denied;
  @override
  String toString() => message;
}

const _invalid = EventFailure('Check the code and paste the entire value.');
const _offline = EventFailure(
  'Cannot reach the host. Check your internet connection and try again.',
);
final _secret = RegExp(r'^[A-Za-z0-9_-]{43}$');
final _identifier = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

String _required(Json data, String key, RegExp pattern) {
  final s = data[key];
  if (s is! String || !pattern.hasMatch(s)) throw _invalid;
  return s;
}

class EventHost {
  EventHost._(this.url, this.pin);
  final String url;
  final String? pin;

  factory EventHost.read(Json data) {
    final raw = data['url'];
    final uri = raw is String ? Uri.tryParse(raw) : null;
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        (uri.hasPort && (uri.port < 1 || uri.port > 65535))) {
      throw _invalid;
    }
    final pin = data['pin'];
    if (pin != null &&
        (pin is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(pin))) {
      throw _invalid;
    }
    return EventHost._(uri.origin, pin as String?);
  }
  Json get json => {'url': url, if (pin != null) 'pin': pin};
  String invitation(String secret) =>
      'EV1.${base64Url.encode(utf8.encode(jsonEncode({...json, 'invite': secret}))).replaceAll('=', '')}';
}

class AccessCode {
  AccessCode(this.host, this.secret);
  final EventHost host;
  final String secret;

  factory AccessCode.parse(String code, {required bool setup}) {
    final raw = code.trim();
    if (!setup && raw.startsWith('EA1.')) {
      throw const EventFailure(
        'This is a private host setup code. Ask the event owner for an invitation instead.',
      );
    }
    if (raw.length > 4096 || !raw.startsWith(setup ? 'EA1.' : 'EV1.')) {
      throw _invalid;
    }
    try {
      final data = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(raw.substring(4)))),
      ) as Json;
      return AccessCode.read(data, setup ? 'createKey' : 'invite');
    } catch (_) {
      throw _invalid;
    }
  }
  factory AccessCode.read(Json data, String key) =>
      AccessCode(EventHost.read(data), _required(data, key, _secret));
}

String sharedContent(String snapshot) {
  final plan = jsonDecode(snapshot) as Json;
  PlannerStore.takeView(plan);
  return jsonEncode(plan);
}

class RemotePlan {
  RemotePlan(this.revision, this.plan);
  final int revision;
  // The common ancestor never includes an editor's personal view.
  final String plan;

  String onDevice([String? local]) => PlannerStore.withView(
    jsonDecode(plan) as Json,
    local == null ? {} : PlannerStore.takeView(jsonDecode(local) as Json),
  );

  factory RemotePlan.read(Json data) {
    final revision = data['revision'] as int;
    if (revision < 1) throw const FormatException();
    // Older hosts and saved revisions may include another editor's view.
    final content = Map<String, dynamic>.of(data['plan'] as Json);
    PlannerStore.takeView(content);
    final checked = PlannerStore()
      ..restore(jsonEncode(content), persist: false);
    return RemotePlan(revision, sharedContent(checked.exportJson()));
  }
}

class EventAccess {
  EventAccess(this.host, this.eventId, this.token, this.memberId, this.owner);
  final EventHost host;
  final String eventId, token, memberId;
  final bool owner;

  factory EventAccess.read(EventHost host, Json data) {
    if (data['role'] != 'owner' && data['role'] != 'editor') throw _invalid;
    return EventAccess(
      host,
      _required(data, 'eventId', _identifier),
      _required(data, 'token', _secret),
      _required(data, 'memberId', _identifier),
      data['role'] == 'owner',
    );
  }
  Json get json => {
    ...host.json,
    'eventId': eventId,
    'token': token,
    'memberId': memberId,
    'role': owner ? 'owner' : 'editor',
  };
  String get path => '/v1/events/$eventId';
  EventAccess at(EventHost address) =>
      EventAccess(address, eventId, token, memberId, owner);
}

class EventApi {
  EventApi(this.host);
  final EventHost host;
  http.Client? _client;
  void close() => _client?.close();

  Future<Json?> call(
    String method,
    String path, {
    String? token,
    Json? body,
    bool allowConflict = false,
    bool poll = false,
  }) async {
    if (kIsWeb && host.pin != null) {
      throw const EventFailure(
        'Open the native Everafter app to connect to a private Mac host. Browsers require a trusted HTTPS server.',
      );
    }
    final client = _client = connect(host.pin);
    try {
      final request = http.Request(method, Uri.parse('${host.url}$path'))
        ..followRedirects = false;
      if (token != null) request.headers['Authorization'] = 'Bearer $token';
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.bodyBytes = utf8.encode(jsonEncode(body));
      }
      final response = await client
          .send(request)
          .timeout(Duration(seconds: poll ? 32 : 15));
      if (response.statusCode == 204) return null;
      final status = response.statusCode;
      if (status != 200 && status != 201 && !(allowConflict && status == 409)) {
        // A gateway error must never lock a previously authorized device out
        // of its cached plan. Only a membership rejection revokes access.
        var denied = false;
        if (status == 403 &&
            response.headers['content-type']?.startsWith('application/json') ==
                true) {
          final bytes = BytesBuilder();
          await for (final chunk in response.stream.timeout(
            const Duration(seconds: 8),
          )) {
            if (bytes.length + chunk.length > 2048) {
              throw const FormatException();
            }
            bytes.add(chunk);
          }
          final error = jsonDecode(utf8.decode(bytes.takeBytes()));
          denied = error is Json && error['error'] == 'Access denied';
        }
        throw EventFailure(
          switch (status) {
            401 || 403 || 404 => 'Access is unavailable. Check the host setup code or ask the owner for a new invite.',
            410 => 'This invitation has expired or was already used. Ask for a new one.',
            413 => 'This event is too large to sync. Remove some venue photos and retry.',
            429 => 'Too many requests. Please try again shortly.',
            400 || 422 => 'The host could not accept these details. Check the event and device name.',
            _ => 'The host could not complete the request. Try again later.',
          },
          status: status,
          denied: denied,
        );
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 15),
      )) {
        if (bytes.length + chunk.length > 17 * 1024 * 1024) {
          throw const FormatException();
        }
        bytes.add(chunk);
      }
      return jsonDecode(utf8.decode(bytes.takeBytes())) as Json;
    } on EventFailure {
      rethrow;
    } on FormatException {
      throw const EventFailure('The host returned an invalid event.');
    } catch (_) {
      throw _offline;
    } finally {
      client.close();
    }
  }
}
