import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/foundation.dart';

/// Ends the Android process that a push started, after it saved a patch.
///
/// That process runs the old code, and Android often keeps it. If the user
/// then opened the app, Android would reuse it and the patch would not run.
abstract final class BackgroundProcess {
  static const _uiPortName = 'namma_wallet.ui';

  static ReceivePort? _uiPort;
  static Timer? _exitTimer;

  /// Push code runs in another isolate. A named port is how it can see that
  /// the app is open. Call this before anything else in `main`.
  static void markUiRunning() {
    final port = _uiPort ??= ReceivePort();
    IsolateNameServer.removePortNameMapping(_uiPortName);
    IsolateNameServer.registerPortWithName(port.sendPort, _uiPortName);
  }

  static void markUiStopped() =>
      IsolateNameServer.removePortNameMapping(_uiPortName);

  /// The delay lets Firebase mark the push as handled first.
  static void scheduleExit({
    @visibleForTesting void Function(int code) exitProcess = exit,
  }) {
    _exitTimer?.cancel();
    _exitTimer = Timer(const Duration(seconds: 2), () {
      final isUiRunning =
          IsolateNameServer.lookupPortByName(_uiPortName) != null;
      if (!isUiRunning) exitProcess(0);
    });
  }
}
