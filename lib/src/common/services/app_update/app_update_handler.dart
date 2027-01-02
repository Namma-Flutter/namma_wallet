import 'dart:async';

import 'package:flutter/material.dart';
import 'package:namma_wallet/src/common/services/app_update/app_update_service_interface.dart';
import 'package:namma_wallet/src/common/services/app_update/patch_push_service_interface.dart';
import 'package:namma_wallet/src/common/widgets/snackbar_widget.dart';

/// Checks for a patch when the app opens, when the user comes back to it, and
/// when a push arrives. Tells the user once when a patch is ready.
class AppUpdateHandler {
  AppUpdateHandler({
    required this.updateService,
    required this.pushService,
    required this.scaffoldMessengerKey,
  });

  final IAppUpdateService updateService;
  final IPatchPushService pushService;
  final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey;

  final Set<int> _shownPatches = {};
  AppLifecycleListener? _lifecycle;
  StreamSubscription<void>? _pushes;

  void start() {
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(check()));
    _pushes = pushService.onPatchPush.listen((_) => unawaited(check()));
    unawaited(check());
  }

  Future<void> check() async {
    final patch = await updateService.checkForReadyPatch();
    if (patch == null || _shownPatches.contains(patch)) return;

    // In the background nobody sees a message. The next resume checks again.
    final binding = WidgetsBinding.instance;
    if (binding.lifecycleState != AppLifecycleState.resumed) return;
    await binding.endOfFrame;

    final messenger = scaffoldMessengerKey.currentState;
    if (messenger == null || !messenger.mounted) return;
    if (!_shownPatches.add(patch)) return;
    messenger.showSnackBar(
      CustomSnackBar(
        message: 'Update ready. Close and reopen the app to apply it.',
        isError: false,
        context: messenger.context,
        duration: const Duration(seconds: 6),
      ),
    );
  }

  void dispose() {
    _lifecycle?.dispose();
    unawaited(_pushes?.cancel());
  }
}
