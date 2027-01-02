import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:namma_wallet/src/common/di/locator.dart';
import 'package:namma_wallet/src/common/routing/app_router.dart';
import 'package:namma_wallet/src/common/services/app_update/app_update_handler.dart';
import 'package:namma_wallet/src/common/services/app_update/app_update_service_interface.dart';
import 'package:namma_wallet/src/common/services/app_update/background_process.dart';
import 'package:namma_wallet/src/common/services/app_update/patch_push_service_interface.dart';
import 'package:namma_wallet/src/common/services/booking_reminder/booking_reminder_service.dart';
import 'package:namma_wallet/src/common/services/logger/logger_interface.dart';
import 'package:namma_wallet/src/common/services/push_notification/notification_service_interface.dart';
import 'package:namma_wallet/src/common/theme/app_theme.dart';
import 'package:namma_wallet/src/common/theme/theme_provider.dart';
import 'package:namma_wallet/src/features/import/application/deep_link_service_interface.dart';
import 'package:namma_wallet/src/features/receive/application/shared_content_processor_interface.dart';
import 'package:namma_wallet/src/features/receive/domain/sharing_intent_service_interface.dart';
import 'package:namma_wallet/src/features/receive/domain/sms_queue_service_interface.dart';
import 'package:namma_wallet/src/features/receive/presentation/share_handler.dart';
import 'package:provider/provider.dart';

class NammaWalletApp extends StatefulWidget {
  const NammaWalletApp({super.key});

  @override
  State<NammaWalletApp> createState() => _NammaWalletAppState();
}

class _NammaWalletAppState extends State<NammaWalletApp> {
  int currentPageIndex = 0;
  late final ISharingIntentService _sharingService =
      getIt<ISharingIntentService>();
  late final ISharedContentProcessor _contentProcessor =
      getIt<ISharedContentProcessor>();
  late final IDeepLinkService _deepLinkService = getIt<IDeepLinkService>();
  late final ILogger _logger = getIt<ILogger>();
  late final ISMSQueueService _smsQueueService = getIt<ISMSQueueService>();
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  late final ShareHandler _shareHandler = ShareHandler(
    router: router,
    scaffoldMessengerKey: _scaffoldMessengerKey,
  );
  late final AppUpdateHandler _appUpdateHandler = AppUpdateHandler(
    updateService: getIt<IAppUpdateService>(),
    pushService: getIt<IPatchPushService>(),
    scaffoldMessengerKey: _scaffoldMessengerKey,
  );
  AppLifecycleListener? _detachListener;

  static const MethodChannel _deepLinkChannel = MethodChannel(
    'com.nammaflutter.nammawallet/deeplink',
  );

  @override
  void initState() {
    super.initState();
    _logger.info('App initialized');

    _appUpdateHandler.start();
    if (!kIsWeb) {
      _detachListener = AppLifecycleListener(
        onDetach: BackgroundProcess.markUiStopped,
      );
    }

    // Set up deep link handler
    _deepLinkChannel.setMethodCallHandler(_handleDeepLink);

    // Initialize sharing intent service for file and text content
    unawaited(
      _sharingService
          .initialize(
            onContentReceived: (content, contentType) async {
              // Process the content using the processor service
              final result = await _contentProcessor.processContent(
                content,
                contentType,
              );

              // Handle the result using the share handler
              await _shareHandler.handleResult(result);
            },
            onError: (error) {
              _logger.error('Sharing intent error: $error');

              // Handle the error using the share handler
              _shareHandler.handleError(error);
            },
          )
          .catchError((dynamic error, StackTrace stackTrace) {
            _logger.error(
              'Failed to initialize sharing service: $error',
              error,
              stackTrace,
            );
            // Optionally notify user of initialization failure
          }),
    );

    // Initialize deep link service for .pkpass files
    unawaited(
      _deepLinkService.initialize(
        onError: (error) {
          _logger.error('Deep link error: $error');
          _shareHandler.handleError(error.toString());
        },
        onWarning: (message) {
          _logger.warning('Deep link warning: $message');
          _shareHandler.handleWarning(message);
        },
      ),
    );

    // If the app was launched by tapping a notification from a terminated state
    // handle navigation after the first frame when the navigator is available.
    // We also safely request notification permissions here after the UI
    // is attached.
    if (!kIsWeb) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final notificationService = getIt<INotificationService>();
        await notificationService.requestPermission().catchError((
          Object e,
          StackTrace s,
        ) {
          _logger.error('Error requesting notification permission', e, s);
          return false;
        });

        if (Platform.isAndroid) {
          await notificationService.handleInitialNotification().catchError((
            Object e,
            StackTrace s,
          ) {
            _logger.error('Error handling initial notification', e, s);
          });
        }

        final bookingReminderService = getIt<BookingReminderService>();
        await bookingReminderService
            .loadActiveReminders()
            .then((_) => bookingReminderService.rescheduleMissed())
            .catchError((Object e, StackTrace s) {
              _logger.error(
                'Error rescheduling booking reminders',
                e,
                s,
              );
            });
      });
    }

    // iOS SMS queue: initialise notifications and drain any queued SMS
    // entries that were written by iOS Shortcuts while the app was closed.
    if (!kIsWeb && Platform.isIOS) {
      WidgetsBinding.instance.addObserver(_smsQueueService);
      unawaited(
        _smsQueueService
            .initialize()
            .then((_) => _smsQueueService.drainQueue())
            .catchError((Object e, StackTrace st) {
              _logger.error('SMSQueueService init/drain error', e, st);
            }),
      );
    }
  }

  Future<void> _handleDeepLink(MethodCall call) async {
    if (call.method == 'openTicket') {
      try {
        final arguments = call.arguments as Map<Object?, Object?>?;
        final ticketId = arguments?['ticketId'] as String?;
        if (ticketId == null || ticketId.isEmpty) {
          _logger.warning('Deep link received with empty ticket ID');
          return;
        }

        _logger.info('Deep link received for ticket: $ticketId');

        // Navigate to the ticket detail page with ID in path
        unawaited(router.push('/ticket/$ticketId'));
      } on Object catch (e, stackTrace) {
        _logger.error('Error handling deep link', e, stackTrace);
      }
    }
  }

  @override
  void dispose() {
    _logger.info('App disposing');
    _appUpdateHandler.dispose();
    _detachListener?.dispose();
    unawaited(_disposeSharingService());
    super.dispose();
  }

  Future<void> _disposeSharingService() async {
    try {
      await _sharingService.dispose();
    } on Object catch (e, st) {
      _logger.error('Error disposing sharing service', e, st);
    }
    try {
      await _deepLinkService.dispose();
    } on Object catch (e, st) {
      _logger.error('Error disposing deep link service', e, st);
    }
    if (!kIsWeb && Platform.isIOS) {
      WidgetsBinding.instance.removeObserver(_smsQueueService);
      try {
        await _smsQueueService.dispose();
      } on Object catch (e, st) {
        _logger.error('Error disposing SMS queue service', e, st);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);

    return MaterialApp.router(
      title: 'NammaWallet',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeProvider.themeMode,
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      scaffoldMessengerKey: _scaffoldMessengerKey,
    );
  }
}
