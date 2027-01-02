import 'package:namma_wallet/src/common/services/app_update/app_update_service_interface.dart';
import 'package:namma_wallet/src/common/services/logger/logger_interface.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

class ShorebirdUpdateService implements IAppUpdateService {
  ShorebirdUpdateService({
    required ShorebirdUpdater updater,
    required ILogger logger,
  }) : _updater = updater,
       _logger = logger;

  final ShorebirdUpdater _updater;
  final ILogger _logger;

  Future<int?>? _runningCheck;

  /// A push, an app start and a resume can ask at the same time. They share
  /// one check, so a patch is never downloaded twice.
  @override
  Future<int?> checkForReadyPatch() =>
      _runningCheck ??= _check().whenComplete(() => _runningCheck = null);

  Future<int?> _check() async {
    // False in debug builds and in builds made without Shorebird.
    if (!_updater.isAvailable) return null;

    try {
      final status = await _updater.checkForUpdate();
      if (status == UpdateStatus.outdated) {
        await _updater.update();
      } else if (status != UpdateStatus.restartRequired) {
        return null;
      }

      final current = await _updater.readCurrentPatch();
      final next = await _updater.readNextPatch();
      // After a rollback the next patch is older or missing. Nothing to show.
      if (next == null || next.number <= (current?.number ?? 0)) return null;
      _logger.info('Patch ${next.number} is ready for the next start');
      return next.number;
    } on Object catch (e, stackTrace) {
      _logger.error('Patch check failed', e, stackTrace);
      return null;
    }
  }
}
