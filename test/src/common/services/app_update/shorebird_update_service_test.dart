import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:namma_wallet/src/common/services/app_update/shorebird_update_service.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

import '../../../../helpers/fake_logger.dart';

class _FakeUpdater implements ShorebirdUpdater {
  _FakeUpdater({
    this.isAvailable = true,
    this.status = UpdateStatus.outdated,
    this.current,
    this.next = 1,
  });

  @override
  final bool isAvailable;
  final UpdateStatus status;
  final int? current;
  final int? next;

  final List<Completer<void>> downloads = [];

  @override
  Future<UpdateStatus> checkForUpdate({UpdateTrack? track}) async => status;

  @override
  Future<void> update({UpdateTrack? track}) {
    downloads.add(Completer<void>());
    return downloads.last.future;
  }

  @override
  Future<Patch?> readCurrentPatch() async => _patch(current);

  @override
  Future<Patch?> readNextPatch() async => _patch(next);

  Patch? _patch(int? number) => number == null ? null : Patch(number: number);
}

void main() {
  late FakeLogger logger;

  setUp(() => logger = FakeLogger());

  ShorebirdUpdateService serviceFor(_FakeUpdater updater) =>
      ShorebirdUpdateService(updater: updater, logger: logger);

  test('U1: does nothing when Shorebird is not available', () async {
    final updater = _FakeUpdater(isAvailable: false);

    expect(await serviceFor(updater).checkForReadyPatch(), isNull);
    expect(updater.downloads, isEmpty);
  });

  test('U2: does nothing when the app is up to date', () async {
    final updater = _FakeUpdater(status: UpdateStatus.upToDate);

    expect(await serviceFor(updater).checkForReadyPatch(), isNull);
    expect(updater.downloads, isEmpty);
  });

  test('U3: downloads a new patch and returns its number', () async {
    final updater = _FakeUpdater(current: 1, next: 2);

    final result = serviceFor(updater).checkForReadyPatch();
    await pumpEventQueue();
    updater.downloads.single.complete();

    expect(await result, 2);
  });

  test('U4: does not download a patch that waits for a restart', () async {
    final updater = _FakeUpdater(status: UpdateStatus.restartRequired);

    expect(await serviceFor(updater).checkForReadyPatch(), 1);
    expect(updater.downloads, isEmpty);
  });

  test('U5: two checks at the same time share one download', () async {
    final updater = _FakeUpdater();
    final service = serviceFor(updater);

    final push = service.checkForReadyPatch();
    final start = service.checkForReadyPatch();
    await pumpEventQueue();
    updater.downloads.single.complete();

    expect(await push, 1);
    expect(await start, 1);
  });

  test('U6: a failed download returns null and can be tried again', () async {
    final updater = _FakeUpdater();
    final service = serviceFor(updater);

    final failed = service.checkForReadyPatch();
    await pumpEventQueue();
    updater.downloads.single.completeError(Exception('no network'));
    expect(await failed, isNull);
    expect(logger.errorLogs, hasLength(1));

    final retried = service.checkForReadyPatch();
    await pumpEventQueue();
    updater.downloads.last.complete();
    expect(await retried, 1);
  });

  test('a rolled back patch is not reported as ready', () async {
    final updater = _FakeUpdater(
      status: UpdateStatus.restartRequired,
      current: 2,
    );

    expect(await serviceFor(updater).checkForReadyPatch(), isNull);
  });
}
