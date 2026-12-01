/// Trips into system UI that a Vaultly screen opens for the task in hand: a
/// file picker, the share sheet, the print dialog. The screen waits for the
/// result, so leaving the screen for one is not leaving Vaultly, and
/// [InactivityLocker] does not lock for it: a lock would close the waiting
/// screen and drop the file the user just chose. The inactivity timeout
/// still runs, and leaving Vaultly from the system UI is not seen as a new
/// departure, so the timeout is what bounds it.
abstract final class SystemHandoff {
  static int _open = 0;

  /// Whether a hand-off is in progress.
  static bool get isOpen => _open > 0;

  /// Runs [openSystemUi], during which leaving the screen does not lock.
  static Future<T> run<T>(Future<T> Function() openSystemUi) async {
    _open++;
    try {
      return await openSystemUi();
    } finally {
      _open--;
    }
  }
}
