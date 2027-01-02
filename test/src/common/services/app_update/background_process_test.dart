import 'package:flutter_test/flutter_test.dart';
import 'package:namma_wallet/src/common/services/app_update/background_process.dart';

void main() {
  // testWidgets gives a fake clock, so the 2 second wait takes no real time.
  testWidgets('U8: ends the process only when the app is not open', (
    tester,
  ) async {
    final exitCodes = <int>[];

    BackgroundProcess.markUiRunning();
    BackgroundProcess.scheduleExit(exitProcess: exitCodes.add);
    await tester.pump(const Duration(seconds: 3));
    expect(exitCodes, isEmpty);

    BackgroundProcess.markUiStopped();
    BackgroundProcess.scheduleExit(exitProcess: exitCodes.add);
    await tester.pump(const Duration(seconds: 3));
    expect(exitCodes, [0]);
  });

  testWidgets('U8: opening the app during the wait cancels the exit', (
    tester,
  ) async {
    final exitCodes = <int>[];
    addTearDown(BackgroundProcess.markUiStopped);

    BackgroundProcess.scheduleExit(exitProcess: exitCodes.add);
    await tester.pump(const Duration(seconds: 1));
    BackgroundProcess.markUiRunning();
    await tester.pump(const Duration(seconds: 3));

    expect(exitCodes, isEmpty);
  });
}
