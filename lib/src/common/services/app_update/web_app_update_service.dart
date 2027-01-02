import 'package:namma_wallet/src/common/services/app_update/app_update_service_interface.dart';

/// Web implementation of [IAppUpdateService]. The browser always loads the
/// latest version, so there is nothing to patch.
class WebAppUpdateService implements IAppUpdateService {
  @override
  Future<int?> checkForReadyPatch() async => null;
}
