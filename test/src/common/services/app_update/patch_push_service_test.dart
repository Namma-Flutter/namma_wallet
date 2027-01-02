import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namma_wallet/src/common/di/locator.dart';
import 'package:namma_wallet/src/common/services/app_update/app_update_service_interface.dart';
import 'package:namma_wallet/src/common/services/app_update/patch_push_service.dart';

import '../../../../helpers/fake_logger.dart';

class _FakeUpdateService implements IAppUpdateService {
  int checks = 0;

  @override
  Future<int?> checkForReadyPatch() async {
    checks++;
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('U9: only a patch push starts a check', () async {
    final updates = _FakeUpdateService();
    getIt.registerSingleton<IAppUpdateService>(updates);
    addTearDown(getIt.reset);

    await onBackgroundPatchPush(const RemoteMessage());
    await onBackgroundPatchPush(const RemoteMessage(data: {'type': 'other'}));
    expect(updates.checks, 0);

    await onBackgroundPatchPush(
      const RemoteMessage(data: {'type': 'shorebird_patch'}),
    );
    expect(updates.checks, 1);
  });

  test('U10: the app still starts when Firebase is missing', () async {
    final logger = FakeLogger();

    await PatchPushService(logger: logger).initialize();

    expect(logger.logs.single, startsWith('WARNING: Patch pushes are off'));
  });
}
