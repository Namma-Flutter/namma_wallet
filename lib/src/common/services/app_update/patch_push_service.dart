import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:namma_wallet/src/common/di/locator.dart';
import 'package:namma_wallet/src/common/services/app_update/app_update_service_interface.dart';
import 'package:namma_wallet/src/common/services/app_update/background_process.dart';
import 'package:namma_wallet/src/common/services/app_update/patch_push_service_interface.dart';
import 'package:namma_wallet/src/common/services/app_update/shorebird_update_service.dart';
import 'package:namma_wallet/src/common/services/logger/logger_interface.dart';
import 'package:namma_wallet/src/common/services/logger/namma_logger.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

// The type and topics must match scripts/shorebird_patch_push.py.
bool isPatchPush(Map<String, dynamic> data) =>
    data['type'] == 'shorebird_patch';

/// Runs when a push arrives while the app is not on screen. The phone keeps
/// the app awake until this completes, so it waits for the download.
@pragma('vm:entry-point')
Future<void> onBackgroundPatchPush(RemoteMessage message) async {
  if (!isPatchPush(message.data)) return;

  // iOS runs this inside the app, so it can join a check that is running.
  // Android runs it in a separate isolate, where the locator is empty.
  final updateService = getIt.isRegistered<IAppUpdateService>()
      ? getIt<IAppUpdateService>()
      : ShorebirdUpdateService(
          updater: ShorebirdUpdater(),
          logger: NammaLogger(),
        );
  final patch = await updateService.checkForReadyPatch();
  if (patch != null && Platform.isAndroid) BackgroundProcess.scheduleExit();
}

/// Receives patch pushes through Firebase Cloud Messaging.
class PatchPushService implements IPatchPushService {
  PatchPushService({required this._logger});

  final ILogger _logger;

  @override
  Stream<void> get onPatchPush => FirebaseMessaging.onMessage.where(
    (message) => isPatchPush(message.data),
  );

  @override
  Future<void> initialize() async {
    try {
      // Fails when the build has no Firebase file. That is allowed.
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(onBackgroundPatchPush);

      if (Platform.isIOS && !await _hasApnsToken()) {
        _logger.warning('No Apple push token yet. Trying again on next start');
        return;
      }
      await FirebaseMessaging.instance.subscribeToTopic(
        Platform.isIOS ? 'shorebird_patch_ios' : 'shorebird_patch_android',
      );
      _logger.info('Subscribed to patch pushes');
    } on Object catch (e) {
      _logger.warning('Patch pushes are off: $e');
    }
  }

  /// Apple sends the token a moment after the app starts.
  Future<bool> _hasApnsToken() async {
    for (var attempt = 0; attempt < 10; attempt++) {
      if (await FirebaseMessaging.instance.getAPNSToken() != null) return true;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    return false;
  }
}
