import 'package:namma_wallet/src/common/services/app_update/patch_push_service_interface.dart';

/// Web implementation of [IPatchPushService]. The web app has no patches.
class WebPatchPushService implements IPatchPushService {
  @override
  Stream<void> get onPatchPush => const Stream.empty();

  @override
  Future<void> initialize() async {}
}
