import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namma_wallet/src/common/services/app_update/app_update_handler.dart';
import 'package:namma_wallet/src/common/services/app_update/app_update_service_interface.dart';
import 'package:namma_wallet/src/common/services/app_update/patch_push_service_interface.dart';
import 'package:namma_wallet/src/common/services/app_update/web_app_update_service.dart';
import 'package:namma_wallet/src/common/services/app_update/web_patch_push_service.dart';

class _FakeUpdateService implements IAppUpdateService {
  int? readyPatch;
  int checks = 0;

  @override
  Future<int?> checkForReadyPatch() async {
    checks++;
    return readyPatch;
  }
}

class _FakePushService implements IPatchPushService {
  final StreamController<void> pushes = StreamController<void>();

  @override
  Stream<void> get onPatchPush => pushes.stream;

  @override
  Future<void> initialize() async {}
}

void main() {
  const message = 'Update ready. Close and reopen the app to apply it.';

  late _FakeUpdateService updates;
  late _FakePushService pushes;
  late AppUpdateHandler handler;

  Future<void> startApp(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    updates = _FakeUpdateService();
    pushes = _FakePushService();
    final messengerKey = GlobalKey<ScaffoldMessengerState>();
    handler = AppUpdateHandler(
      updateService: updates,
      pushService: pushes,
      scaffoldMessengerKey: messengerKey,
    );
    addTearDown(handler.dispose);
    await tester.pumpWidget(
      MaterialApp(
        scaffoldMessengerKey: messengerKey,
        home: const Scaffold(),
      ),
    );
    handler.start();
    await tester.pumpAndSettle();
  }

  void sendToBackground(WidgetTester tester) {
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
  }

  void bringBack(WidgetTester tester) {
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  testWidgets('checks on start and shows nothing without a patch', (
    tester,
  ) async {
    await startApp(tester);

    expect(updates.checks, 1);
    expect(find.text(message), findsNothing);
  });

  testWidgets('U7: a push shows the message once per patch', (tester) async {
    await startApp(tester);
    updates.readyPatch = 1;

    pushes.pushes.add(null);
    await tester.pumpAndSettle();
    expect(find.text(message), findsOneWidget);

    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    pushes.pushes.add(null);
    await tester.pumpAndSettle();
    expect(updates.checks, 3);
    expect(find.text(message), findsNothing);

    updates.readyPatch = 2;
    pushes.pushes.add(null);
    await tester.pumpAndSettle();
    expect(find.text(message), findsOneWidget);
  });

  testWidgets('a patch found in the background shows on return', (
    tester,
  ) async {
    await startApp(tester);
    updates.readyPatch = 1;
    sendToBackground(tester);
    pushes.pushes.add(null);
    await tester.pump();

    bringBack(tester);
    await tester.pumpAndSettle();

    expect(updates.checks, 3);
    expect(find.text(message), findsOneWidget);
  });

  test('U11: the web version never checks or listens', () async {
    expect(await WebAppUpdateService().checkForReadyPatch(), isNull);
    await WebPatchPushService().initialize();
    expect(await WebPatchPushService().onPatchPush.isEmpty, isTrue);
  });
}
