import 'package:vaultkey/src/features/totp/models/totp_config.dart';

/// A 2FA secret as the native fill code reads it (`TotpParams`).
Map<String, Object> totpArguments(TotpConfig totp) => {
      'secret': totp.secret,
      'algorithm': totp.algorithm.label,
      'digits': totp.digits,
      'period': totp.period,
    };
