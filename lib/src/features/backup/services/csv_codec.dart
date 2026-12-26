import 'package:vaultkey/src/features/totp/services/otpauth_parser.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';

/// CSV export in the Chrome/Bitwarden column style
/// (`name,url,username,password,note,totp`) plus the RFC-4180 reader the
/// importers share.
abstract final class CsvCodec {
  /// The column holding an entry's second and later addresses, one per line.
  /// Other managers ignore it and keep `url`.
  static const String moreUrlsColumn = 'more_urls';

  /// Exports entries as plain CSV (name,url,username,password,note,totp,
  /// plus [moreUrlsColumn] when an entry has several addresses).
  /// Two-factor secrets travel as otpauth URIs so other managers import
  /// them with their parameters intact. Passkeys are left out: a private
  /// key never leaves Vaultly unencrypted, and CSV has no column for one.
  /// Card and identity details have no column either; they go in the note
  /// as `Label: value` lines, which every manager keeps.
  static String export(List<VaultEntry> entries) {
    final several = entries.any((e) => e.urls.length > 1);
    final buffer = StringBuffer('name,url,username,password,note,totp'
        '${several ? ',$moreUrlsColumn' : ''}\r\n');
    for (final e in entries) {
      if (e.passkey != null) continue;
      final totp = e.totp == null
          ? ''
          : OtpauthParser.toUri(e.totp!, issuer: e.title, account: e.username);
      buffer.write(
        [
          e.title,
          e.urls.isEmpty ? '' : e.urls.first,
          e.username,
          e.password,
          _note(e),
          totp,
          if (several) e.urls.skip(1).join('\n'),
        ].map(_escape).join(','),
      );
      buffer.write('\r\n');
    }
    return buffer.toString();
  }

  static String _note(VaultEntry e) {
    final lines = [
      for (final fields in [
        if (e.card != null) e.card!.labelledFields,
        if (e.identity != null) e.identity!.labelledFields,
      ])
        for (final f in fields.entries)
          if (f.value.isNotEmpty) '${f.key}: ${f.value}',
    ].join('\n');
    return [lines, e.notes].where((p) => p.isNotEmpty).join('\n\n');
  }

  static String _escape(String value) {
    if (value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  /// Minimal RFC-4180 CSV parser: quoted fields, escaped quotes, embedded
  /// commas/newlines, and both LF and CRLF line endings. A quote that does
  /// not open a field is kept as a literal character.
  static List<List<String>> parseCsv(String content) {
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    var i = 0;

    void endField() {
      row.add(field.toString());
      field.clear();
    }

    void endRow() {
      endField();
      rows.add(row);
      row = <String>[];
    }

    while (i < content.length) {
      final char = content[i];
      if (inQuotes) {
        if (char == '"') {
          if (i + 1 < content.length && content[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(char);
        }
      } else if (char == '"' && field.isEmpty) {
        inQuotes = true;
      } else if (char == ',') {
        endField();
      } else if (char == '\r') {
        if (i + 1 < content.length && content[i + 1] == '\n') i++;
        endRow();
      } else if (char == '\n') {
        endRow();
      } else {
        field.write(char);
      }
      i++;
    }
    if (field.isNotEmpty || row.isNotEmpty) endRow();
    return rows;
  }
}
