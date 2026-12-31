import 'dart:convert';
import 'dart:typed_data';

import 'package:core_crypto/core_crypto.dart';
import 'package:vaultkey/src/core/interfaces/key_derivation.dart';
import 'package:vaultkey/src/features/vault/data/vault_repository.dart';
import 'package:vaultkey/src/features/vault/models/vault_entry.dart';

/// The `.vkbackup` file is malformed or not a Vaultly backup.
final class BackupFormatException implements Exception {
  const BackupFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The passphrase does not decrypt the backup.
final class BackupPassphraseException implements Exception {
  const BackupPassphraseException();

  @override
  String toString() => 'Wrong passphrase for this backup.';
}

/// Metadata readable without the passphrase.
final class BackupPreview {
  const BackupPreview({
    required this.formatVersion,
    required this.appVersion,
    required this.createdAt,
    required this.entryCount,
  });

  final int formatVersion;
  final String appVersion;
  final DateTime createdAt;
  final int entryCount;
}

/// Encodes/decodes the encrypted `.vkbackup` envelope:
/// a JSON object carrying Argon2id salt + AES-GCM nonce/ciphertext of the
/// canonical vault JSON, keyed by a separate backup passphrase.
final class BackupCodec {
  const BackupCodec({
    required IKeyDerivation keyDerivation,
    required CipherService cipher,
    required Future<String> Function() appVersion,
  })  : _kdf = keyDerivation,
        _cipher = cipher,
        _appVersion = appVersion;

  final IKeyDerivation _kdf;
  final CipherService _cipher;
  final Future<String> Function() _appVersion;

  static const String format = 'vaultkey.backup';

  /// The newest backup this Vaultly restores. It tracks the vault format,
  /// so a Vaultly too old to keep every field refuses the backup instead of
  /// restoring it with fields missing.
  static const int formatVersion = VaultRepository.formatVersion;
  static const int minPassphraseLength = 8;

  /// What a [BackupFormatException] says of a file that is not a backup, or
  /// is a damaged one.
  static const String notABackup = 'This is not a Vaultly backup file.';

  Future<String> encode({
    required List<VaultEntry> entries,
    required String passphrase,
    required DateTime createdAt,
  }) async {
    final salt = await _cipher.generateSalt();
    final key = await _kdf.deriveKey(password: passphrase, salt: salt);
    final payload = await _cipher.encrypt(
      plaintext: VaultRepository.encodeEntries(entries),
      keyBytes: key,
      salt: salt,
    );
    key.fillRange(0, key.length, 0);

    return jsonEncode({
      'format': format,
      'formatVersion': VaultRepository.formatFor(entries),
      'appVersion': await _appVersion(),
      'createdAt': createdAt.toUtc().toIso8601String(),
      'entryCount': entries.length,
      'kdf': 'argon2id',
      'salt': base64Encode(salt),
      'nonce': base64Encode(payload.nonce),
      'ciphertext': base64Encode(payload.ciphertext),
    });
  }

  /// Reads envelope metadata without needing the passphrase.
  BackupPreview peek(String content) => _envelope(content).preview;

  Future<List<VaultEntry>> decode({
    required String content,
    required String passphrase,
  }) async {
    final (:preview, :salt, :nonce, :ciphertext) = _envelope(content);
    if (preview.formatVersion > formatVersion) {
      throw const BackupFormatException(
        'This backup was made by a newer version of Vaultly.',
      );
    }

    final key = await _kdf.deriveKey(password: passphrase, salt: salt);
    try {
      final plaintext = await _cipher.decrypt(
        payload:
            EncryptedPayload(ciphertext: ciphertext, nonce: nonce, salt: salt),
        keyBytes: key,
      );
      return VaultRepository.decodeEntries(plaintext);
    } on BackupFormatException {
      rethrow;
    } catch (_) {
      // AES-GCM MAC verification failed: wrong passphrase (or tampering).
      throw const BackupPassphraseException();
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  /// Every field of the envelope, read and checked in one place: a
  /// [BackupFormatException] is the only failure a damaged file produces.
  _Envelope _envelope(String content) {
    try {
      if (jsonDecode(content)
          case {
            'format': format,
            'formatVersion': final int version,
            'appVersion': final String appVersion,
            'createdAt': final String createdAt,
            'entryCount': final int entryCount,
            'salt': final String salt,
            'nonce': final String nonce,
            'ciphertext': final String ciphertext,
          }) {
        return (
          preview: BackupPreview(
            formatVersion: version,
            appVersion: appVersion,
            createdAt: DateTime.parse(createdAt),
            entryCount: entryCount,
          ),
          salt: _bytes(salt),
          nonce: _bytes(nonce),
          ciphertext: _bytes(ciphertext),
        );
      }
    } on FormatException {
      // Not JSON, or a field that is not the date or base64 it should be.
    }
    throw const BackupFormatException(notABackup);
  }

  static Uint8List _bytes(String field) {
    final bytes = base64Decode(field);
    if (bytes.isEmpty) throw const FormatException('Empty field');
    return bytes;
  }
}

typedef _Envelope = ({
  BackupPreview preview,
  Uint8List salt,
  Uint8List nonce,
  Uint8List ciphertext,
});
