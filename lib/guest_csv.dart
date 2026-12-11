import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'guest.dart';
import 'planner.dart' show newId;
import 'venue_photo_release.dart'
    if (dart.library.js_interop) 'venue_photo_release_web.dart'
    as object_urls;

const _csvTypes = XTypeGroup(
  label: 'CSV files',
  extensions: ['csv'],
  mimeTypes: ['text/csv', 'text/comma-separated-values', 'application/csv'],
  uniformTypeIdentifiers: ['public.comma-separated-values-text'],
);
const _fileName = 'everafter-guests.csv';
const _mobileExport = MethodChannel('studio.everafter/guest_csv');
final _formulaPrefix = RegExp(r'^[\s\x00-\x1f]*[=+@\-＝＋－＠]|^[\t\r\n]');

// A spreadsheet may evaluate a formula even in a quoted CSV cell. Prefix
// such values with a literal apostrophe and escape pre-existing apostrophes
// so importing our own export can reconstruct the exact original text.
String _spreadsheetText(String value) =>
    value.startsWith("'") || _formulaPrefix.hasMatch(value) ? "'$value" : value;
String _readText(String cell) =>
    cell.startsWith("'") &&
        (cell.startsWith("''") || _formulaPrefix.hasMatch(cell.substring(1)))
    ? cell.substring(1)
    : cell;

String _cell(String text) =>
    '"${_spreadsheetText(text).replaceAll('"', '""')}"';

/// UTF-8 CSV text with a byte order mark for spreadsheet programs.
String encodeGuestCsv(List<WeddingGuest> guests) {
  final csv = StringBuffer(
    '\uFEFFname,side,additional_guests,likely_to_come\r\n',
  );
  for (final guest in guests) {
    csv.write(
      '${_cell(guest.name)},${guest.side.name},${guest.additionalGuests},${guest.starred ? 'yes' : 'no'}\r\n',
    );
  }
  return csv.toString();
}

/// Yields complete records with their starting physical line number. Quoted
/// fields may span lines and may contain doubled quotes. Never skip a broken
/// record: otherwise a preview could silently omit an invitation.
Iterable<(int, List<String>)> _records(String source) sync* {
  var fields = <String>[];
  final field = StringBuffer();
  var line = 1, firstLine = 1;
  var quoted = false, closed = false, started = false;
  for (var i = source.startsWith('\uFEFF') ? 1 : 0; i < source.length; i++) {
    final c = source.codeUnitAt(i);
    if (c == 13 || c == 10) {
      final crlf =
          c == 13 && i + 1 < source.length && source.codeUnitAt(i + 1) == 10;
      if (crlf) i++;
      if (quoted) {
        field.write(crlf ? '\r\n' : String.fromCharCode(c));
      } else {
        fields.add(field.toString());
        if (fields.length != 1 || fields.first.trim().isNotEmpty || closed) {
          yield (firstLine, fields);
        }
        fields = [];
        field.clear();
        started = closed = false;
        firstLine = line + 1;
      }
      line++;
    } else if (c == 34) {
      if (quoted) {
        if (i + 1 < source.length && source.codeUnitAt(i + 1) == 34) {
          field.write('"');
          i++;
        } else {
          quoted = false;
          closed = true;
        }
      } else if (!started && !closed) {
        quoted = started = true;
      } else {
        throw FormatException('Line $line has an unexpected quotation mark.');
      }
    } else if (c == 44 && !quoted) {
      fields.add(field.toString());
      field.clear();
      started = closed = false;
    } else {
      if (closed) {
        throw FormatException(
          'Line $line contains text after a closing quotation mark.',
        );
      }
      field.writeCharCode(c);
      started = true;
    }
  }
  if (quoted) {
    throw FormatException(
      'The quoted field on line $firstLine is missing its closing quotation mark.',
    );
  }
  if (fields.isNotEmpty || closed || field.toString().trim().isNotEmpty) {
    fields.add(field.toString());
    yield (firstLine, fields);
  }
}

/// Parses all rows before presenting an import preview. Only name and side
/// are mandatory. Extra columns, including IDs in older exports, are ignored.
List<WeddingGuest> decodeGuestCsv(String source) {
  final records = _records(source).iterator;
  if (!records.moveNext()) {
    throw const FormatException(
      'The CSV is empty. Add a header row with name and side.',
    );
  }
  final (headerLine, header) = records.current;
  final columns = <String, int>{};
  for (var i = 0; i < header.length; i++) {
    final key = header[i].trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_');
    if (columns.containsKey(key)) {
      throw FormatException('Line $headerLine has duplicate column names.');
    }
    columns[key] = i;
  }
  for (final key in ['name', 'side']) {
    if (!columns.containsKey(key)) {
      throw FormatException('Line $headerLine needs a "$key" column.');
    }
  }
  final guests = <WeddingGuest>[];
  while (records.moveNext()) {
    final (line, row) = records.current;
    if (row.length != header.length) {
      throw FormatException(
        'Line $line has ${row.length} columns. Expected ${header.length}.',
      );
    }
    String cell(String key) => columns[key] == null ? '' : row[columns[key]!];
    final name = _readText(cell('name'));
    if (name.trim().isEmpty) {
      throw FormatException('Line $line needs a guest name.');
    }
    final side = switch (cell('side').trim().toLowerCase()) {
      'bride' => GuestSide.bride,
      'groom' => GuestSide.groom,
      _ => throw FormatException('Set side to bride or groom on line $line.'),
    };
    final plus = cell('additional_guests').trim();
    final additional = plus.isEmpty
        ? 0
        : RegExp(r'^\+?[0-9]+$').hasMatch(plus)
        ? int.tryParse(plus)
        : null;
    if (additional == null || additional > WeddingGuest.maxAdditionalGuests) {
      throw FormatException(
        'Additional guests on line $line must be a whole number from 0 to ${WeddingGuest.maxAdditionalGuests}.',
      );
    }
    final likely = switch (cell('likely_to_come').trim().toLowerCase()) {
      '' => null,
      'yes' || 'true' || '1' => true,
      'no' || 'false' || '0' => false,
      _ => throw FormatException(
        'Enter yes or no for likely_to_come on line $line, or leave it blank.',
      ),
    };
    guests.add(
      GuestCsvRow(
        id: newId(),
        name: name,
        side: side,
        additionalGuests: additional,
        likelyToCome: likely,
      ),
    );
  }
  return guests;
}

Future<List<WeddingGuest>?> pickGuestCsv() async {
  final file = await openFile(acceptedTypeGroups: const [_csvTypes]);
  if (file == null) return null;
  try {
    final bytes = await file.readAsBytes();
    final String csv;
    try {
      csv = utf8.decode(bytes);
    } on FormatException {
      throw const FormatException(
        'Save the guest list as a UTF-8 CSV and try again.',
      );
    }
    return decodeGuestCsv(csv);
  } finally {
    if (kIsWeb) object_urls.releasePickedPhoto(file.path);
  }
}

Future<bool> exportGuestCsv(List<WeddingGuest> guests) async {
  final bytes = utf8.encode(encodeGuestCsv(guests));
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    return await _mobileExport.invokeMethod<bool>('save', bytes) ?? false;
  }
  if (kIsWeb) {
    final file = XFile.fromData(
      bytes,
      name: _fileName,
      mimeType: 'text/csv;charset=utf-8',
    );
    // XFile initiates an ordinary browser download. Safari needs the object
    // URL to remain available briefly after the anchor has been clicked.
    try {
      await file.saveTo(_fileName);
    } finally {
      Timer(
        const Duration(seconds: 30),
        () => object_urls.releasePickedPhoto(file.path),
      );
    }
    return true;
  }
  final location = await getSaveLocation(
    suggestedName: _fileName,
    acceptedTypeGroups: const [_csvTypes],
  );
  if (location == null) return false;
  await XFile.fromData(
    bytes,
    name: _fileName,
    mimeType: 'text/csv',
  ).saveTo(location.path);
  return true;
}
