import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:home_widget/home_widget.dart';
import 'package:namma_wallet/src/common/database/ticket_dao_interface.dart';
import 'package:namma_wallet/src/common/di/locator.dart';
import 'package:namma_wallet/src/common/domain/models/extras_model.dart';
import 'package:namma_wallet/src/common/domain/models/tag_model.dart';
import 'package:namma_wallet/src/common/domain/models/ticket.dart';
import 'package:namma_wallet/src/common/enums/ticket_type.dart';
import 'package:namma_wallet/src/common/helper/date_time_converter.dart';
import 'package:namma_wallet/src/common/helper/original_file_storage.dart';
import 'package:namma_wallet/src/common/services/haptic/haptic_service_extension.dart';
import 'package:namma_wallet/src/common/services/haptic/haptic_service_interface.dart';
import 'package:namma_wallet/src/common/services/logger/logger_interface.dart';
import 'package:namma_wallet/src/common/services/notification/reminder_preferences_service.dart';
import 'package:namma_wallet/src/common/services/push_notification/notification_service_interface.dart';
import 'package:namma_wallet/src/common/services/ticket_change_notifier.dart';
import 'package:namma_wallet/src/common/services/widget/widget_service_interface.dart';
import 'package:namma_wallet/src/common/theme/styles.dart';
import 'package:namma_wallet/src/common/widgets/rounded_back_button.dart';
import 'package:namma_wallet/src/common/widgets/snackbar_widget.dart';
import 'package:namma_wallet/src/common/widgets/ticket_reminder_config_dialog.dart';
import 'package:namma_wallet/src/features/export/application/ticket_export_service.dart';
import 'package:namma_wallet/src/features/home/domain/ticket_extensions.dart';
import 'package:namma_wallet/src/features/travel/presentation/widgets/original_file_viewer_widget.dart';
import 'package:namma_wallet/src/features/travel/presentation/widgets/travel_row_widget.dart';
import 'package:namma_wallet/src/features/travel/presentation/widgets/travel_ticket_shape_line.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:screenshot/screenshot.dart';
import 'package:url_launcher/url_launcher.dart';

class TravelTicketView extends StatefulWidget {
  const TravelTicketView({
    required this.ticket,
    this.openedFromImport = false,
    super.key,
  });

  final Ticket ticket;
  final bool openedFromImport;

  @override
  State<TravelTicketView> createState() => _TravelTicketViewState();
}

class _TravelTicketViewState extends State<TravelTicketView> {
  bool _isDeleting = false;
  bool _isExporting = false;
  final ScreenshotController _screenshotController = ScreenshotController();
  bool _reminderEnabled = false;
  bool _isLoadingReminder = true;

  late IReminderPreferencesService _reminderPreferencesService;

  // Helper method to handle empty values
  String getValueOrDefault(String? value) {
    return (value?.isEmpty ?? true) ? '--' : value!;
  }

  // Helper methods moved to TicketExtrasExtension in ticket_extensions.dart

  /// Regex that matches clean label titles
  /// (alphabetic with spaces/hyphens, no digits).
  static final _validExtraTitleRegex = RegExp(r'^[A-Za-z][A-Za-z\s\-_/]+$');

  List<ExtrasModel> getFilteredExtras(Ticket ticket) {
    if (ticket.extras == null) return [];

    final from = ticket.fromLocation;
    final to = ticket.toLocation;

    return ticket.extras!.where((extra) {
      final title = extra.title?.trim();
      if (title == null || title.isEmpty) return false;

      final lowerTitle = title.toLowerCase();

      // Always filter out QR Data from UI text grid
      // (rendered visually as QR code)
      if (lowerTitle == 'qr data') return false;

      // Filter out From and To if both exist
      if (from != null &&
          to != null &&
          (lowerTitle == 'from' || lowerTitle == 'to')) {
        return false;
      }

      // Filter out bogus date/time fragment titles
      // (e.g. "November 08 (09" from OCR colon-splits)
      if (!_validExtraTitleRegex.hasMatch(title)) {
        return false;
      }

      return true;
    }).toList();
  }

  List<TagModel> getFilteredTags(Ticket ticket) {
    if (ticket.tags == null) return [];
    return ticket.tags!;
  }

  bool get _isEvent => widget.ticket.type == TicketType.event;

  IconData get _ticketIcon {
    switch (widget.ticket.type) {
      case TicketType.bus:
        return Icons.airport_shuttle_outlined;
      case TicketType.train:
        return Icons.tram_outlined;
      case TicketType.event:
        return Icons.event_outlined;
      case TicketType.flight:
        return Icons.flight_outlined;
      case TicketType.metro:
        return Icons.subway_outlined;
      case null:
        return Icons.confirmation_number_outlined;
    }
  }

  String? get _conductorPhoneNumber {
    final value =
        widget.ticket.getExtraByTitle('conductor contact') ??
        widget.ticket.getExtraByTitle('conductor mobile no');
    if (value == null) return null;

    final cleaned = value.trim();
    if (cleaned.isEmpty || cleaned == '--') {
      return null;
    }

    return cleaned;
  }

  String? qrPayload(Ticket ticket) {
    return ticket.extras
        ?.where((e) => e.title == 'QR Data')
        .map((e) => e.value)
        .firstWhere(
          (v) => v != null && v.trim().isNotEmpty,
          orElse: () => null,
        );
  }

  Future<void> _callConductor(String phoneNumber) async {
    final dialable = phoneNumber.replaceAll(RegExp(r'[^\d+]'), '');
    if (dialable.isEmpty) {
      showSnackbar(context, 'Invalid conductor phone number', isError: true);
      return;
    }

    final uri = Uri(scheme: 'tel', path: dialable);
    try {
      if (await canLaunchUrl(uri)) {
        final launched = await launchUrl(uri);
        if (launched) {
          return;
        }
      }
    } on Exception catch (e, stackTrace) {
      getIt<ILogger>().error(
        '[TravelTicketView] Failed to launch dialer',
        e,
        stackTrace,
      );
    }

    if (!mounted) return;
    showSnackbar(context, 'Could not open dialer', isError: true);
  }

  Future<void> _pinToHomeScreen() async {
    const iOSWidgetName = 'TicketWidget';
    const androidWidgetName = 'TicketHomeWidget';
    const dataKey = 'ticket_data';

    try {
      if (Platform.isIOS) {
        await HomeWidget.saveWidgetData(dataKey, widget.ticket.toJson());
        await HomeWidget.updateWidget(
          androidName: androidWidgetName,
          iOSName: iOSWidgetName,
        );
      } else if (Platform.isAndroid) {
        await getIt<IWidgetService>().updateWidgetWithTicket(widget.ticket);
      } else {
        throw UnsupportedError('Unsupported platform');
      }

      if (mounted) {
        showSnackbar(context, 'Ticket pinned to home screen successfully!');
      }
    } on Object catch (e, stackTrace) {
      getIt<ILogger>().error(
        '[TravelTicketView] Failed to pin ticket to home screen',
        e,
        stackTrace,
      );
      if (mounted) {
        showSnackbar(context, 'Failed to pin ticket: $e', isError: true);
      }
    }
  }

  Future<void> _showDeleteConfirmation() async {
    if (widget.ticket.ticketId == null) {
      showSnackbar(context, 'Cannot delete this ticket', isError: true);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Ticket'),
        content: const Text('Are you sure you want to delete this ticket?'),
        actions: [
          TextButton(
            onPressed: () => context.pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => context.pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (mounted && (confirmed ?? false)) {
      getIt<IHapticService>().triggerHaptic(HapticType.selection);
      await _deleteTicket();
    }
  }

  @override
  void initState() {
    super.initState();
    _reminderPreferencesService = getIt<IReminderPreferencesService>();
    unawaited(_loadReminderState());
  }

  Future<void> _loadReminderState() async {
    try {
      final prefs = await _reminderPreferencesService.getRemainderPreferences(
        widget.ticket.ticketId ?? '',
      );
      if (mounted) {
        setState(() {
          _reminderEnabled = prefs.isEnabled;
          _isLoadingReminder = false;
        });
      }
    } on Exception catch (e, st) {
      getIt<ILogger>().error(
        '[TravelTicketView] Failed to load reminder state',
        e,
        st,
      );
      if (mounted) {
        setState(() {
          _isLoadingReminder = false;
        });
      }
    }
  }

  Future<void> _showReminderConfigDialog() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) =>
          TicketReminderConfigDialog(ticket: widget.ticket, context: context),
    );

    if ((result ?? false) && mounted) {
      // Reload reminder state to reflect the saved changes
      await _loadReminderState();
    }
  }

  Future<void> _deleteTicket() async {
    if (widget.ticket.ticketId == null) return;

    setState(() {
      _isDeleting = true;
    });

    try {
      await getIt<ITicketDAO>().deleteTicket(widget.ticket.ticketId!);

      // Cancel all scheduled reminders and delete preferences for this ticket
      if (Platform.isAndroid) {
        await getIt<INotificationService>().cancelAllRemindersForTicket(
          widget.ticket,
        );
      }

      // Notify listeners that ticket data changed
      getIt<TicketChangeNotifier>().notifyTicketChanged();

      // Check if deleted ticket is pinned to widget and clear it
      await _clearWidgetIfPinned();

      getIt<ILogger>().info(
        '[TravelTicketView] Successfully deleted ticket with '
        'ID: ${widget.ticket.ticketId}',
      );

      if (mounted) {
        final hapticService = getIt<IHapticService>();

        showSnackbar(context, 'Ticket deleted successfully');
        hapticService.triggerHaptic(HapticType.success);

        // Check if we can pop (normal navigation) or need to
        // go home (deep link)
        if (context.canPop()) {
          context.pop(true); // Return true to indicate ticket was deleted
        } else {
          // Opened via deep link with no navigation history, go to home
          getIt<ILogger>().info(
            '[TravelTicketView] No navigation history after delete, '
            'navigating to home',
          );
          context.go('/');
        }
      }
    } on Object catch (e, stackTrace) {
      getIt<ILogger>().error(
        '[TravelTicketView] Failed to delete ticket',
        e,
        stackTrace,
      );

      if (mounted) {
        final hapticService = getIt<IHapticService>();

        showSnackbar(context, 'Failed to delete ticket: $e', isError: true);

        hapticService.triggerHaptic(HapticType.error);
      }
    } finally {
      if (mounted) {
        setState(() {
          _isDeleting = false;
        });
      }
    }
  }

  Future<void> _clearWidgetIfPinned() async {
    const dataKey = 'ticket_data';
    const iOSWidgetName = 'TicketWidget';
    const androidWidgetName = 'TicketHomeWidget';

    try {
      final pinnedData = await HomeWidget.getWidgetData<String>(dataKey);
      if (pinnedData == null) return;

      // Check if the pinned ticket ID matches the deleted ticket
      final ticketId = widget.ticket.ticketId;
      if (ticketId != null && pinnedData.contains('"ticket_id":"$ticketId"')) {
        await HomeWidget.saveWidgetData<String>(dataKey, null);
        await HomeWidget.updateWidget(
          androidName: androidWidgetName,
          iOSName: iOSWidgetName,
        );

        getIt<ILogger>().info(
          '[TravelTicketView] Cleared widget data for deleted ticket',
        );
      }
    } on Object catch (e, stackTrace) {
      getIt<ILogger>().error(
        '[TravelTicketView] Failed to clear widget data',
        e,
        stackTrace,
      );
    }
  }

  Future<void> _openOriginalFile(String fileName) async {
    final filePath = await resolveOriginalFilePath(fileName);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OriginalFileViewerWidget(filePath: filePath),
      ),
    );
  }

  Future<void> _exportTicket(TicketExportFormat format) async {
    if (_isExporting) return;

    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;

    setState(() => _isExporting = true);

    try {
      // Wait for the rebuild that hides the buttons before capturing.
      await WidgetsBinding.instance.endOfFrame;

      const pixelRatio = 3.0;
      final pngBytes = await _screenshotController.capture(
        pixelRatio: pixelRatio,
      );
      if (pngBytes == null) {
        if (mounted) {
          showSnackbar(context, 'Failed to capture ticket', isError: true);
        }
        return;
      }

      await const TicketExportService().export(
        pngBytes: pngBytes,
        format: format,
        pixelRatio: pixelRatio,
        text: widget.ticket.primaryText ?? 'My Ticket',
        sharePositionOrigin: origin,
      );
    } on Object catch (e, stackTrace) {
      getIt<ILogger>().error(
        '[TravelTicketView] Failed to export ticket',
        e,
        stackTrace,
      );
      if (mounted) {
        showSnackbar(context, 'Failed to export ticket: $e', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        leading: const RoundedBackButton(),
        title: const Text('Ticket View'),
        actions: [
          if (!_isLoadingReminder &&
              widget.ticket.startTime != null &&
              widget.ticket.startTime!.isAfter(DateTime.now()) &&
              Platform.isAndroid)
            Center(
              child: CircleAvatar(
                radius: 24,
                backgroundColor: _reminderEnabled
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.surfaceContainer,
                child: IconButton(
                  onPressed: _showReminderConfigDialog,
                  icon: Icon(
                    Icons.notifications_active_outlined,
                    size: 20,
                    color: _reminderEnabled
                        ? Colors.white
                        : Theme.of(context).colorScheme.onSurface,
                  ),
                  tooltip: 'Reminder settings',
                ),
              ),
            ),
          const SizedBox(width: 8),
          Center(
            child: CircleAvatar(
              radius: 24,
              backgroundColor: Theme.of(context).colorScheme.primary,
              child: IconButton(
                onPressed: _pinToHomeScreen,
                icon: const Icon(
                  Icons.push_pin_outlined,
                  size: 20,
                  color: Colors.white,
                ),
                tooltip: 'Pin to home screen',
              ),
            ),
          ),
          const SizedBox(width: 8),
          Center(
            child: CircleAvatar(
              radius: 24,
              backgroundColor: Theme.of(context).colorScheme.primary,
              child: _isExporting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : PopupMenuButton<TicketExportFormat>(
                      onSelected: _exportTicket,
                      icon: const Icon(
                        Icons.share_outlined,
                        size: 20,
                        color: Colors.white,
                      ),
                      tooltip: 'Export ticket',
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                          value: TicketExportFormat.image,
                          child: Text('Export as image'),
                        ),
                        PopupMenuItem(
                          value: TicketExportFormat.pdf,
                          child: Text('Export as PDF'),
                        ),
                      ],
                    ),
            ),
          ),
          const SizedBox(width: 8),
          if (widget.ticket.originalFilePath != null)
            Center(
              child: CircleAvatar(
                radius: 24,
                backgroundColor: Theme.of(context).colorScheme.primary,
                child: IconButton(
                  onPressed: () => unawaited(
                    _openOriginalFile(widget.ticket.originalFilePath!),
                  ),
                  icon: const Icon(
                    Icons.description_outlined,
                    size: 20,
                    color: Colors.white,
                  ),
                  tooltip: 'View original file',
                ),
              ),
            ),
          const SizedBox(width: 8),
          if (widget.ticket.ticketId != null)
            Center(
              child: CircleAvatar(
                radius: 24,
                backgroundColor: Colors.red.shade400,
                child: _isDeleting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : IconButton(
                        onPressed: _isDeleting ? null : _showDeleteConfirmation,
                        icon: const Icon(
                          Icons.delete,
                          size: 20,
                          color: Colors.white,
                        ),
                        tooltip: 'Delete ticket',
                      ),
              ),
            ),
          const SizedBox(width: 16),
        ],
      ),
      body: SingleChildScrollView(
        child: Screenshot(
          controller: _screenshotController,
          child: ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: Column(
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 16, left: 16, right: 16),
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(16),
                      topRight: Radius.circular(16),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.1),
                        blurRadius: 8,
                        spreadRadius: 1,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      //* Image (if exists)
                      if (widget.ticket.imagePath != null) ...[
                        Builder(
                          builder: (context) {
                            final file = File(widget.ticket.imagePath!);
                            if (file.existsSync()) {
                              return Column(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: Image.file(
                                      file,
                                      width: double.infinity,
                                      height: 150,
                                      fit: BoxFit.cover,
                                      errorBuilder: (context, error, stackTrace) {
                                        getIt<ILogger>().error(
                                          '[TravelTicketView] Failed to load '
                                          'ticket image from path: '
                                          '${widget.ticket.imagePath}',
                                          error,
                                          stackTrace,
                                        );
                                        return const SizedBox.shrink();
                                      },
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                ],
                              );
                            }
                            return const SizedBox.shrink();
                          },
                        ),
                      ],

                      //* Icon & Service
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: 0.1),
                            child: Icon(
                              _ticketIcon,
                              size: 18,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                          const SizedBox(width: 16),
                          //* Description (Secondary text)
                          if (widget.ticket.secondaryText?.isNotEmpty ?? false)
                            Expanded(
                              child: Text(
                                widget.ticket.secondaryText ?? '',
                                style: Paragraph03(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface,
                                ).regular,
                                overflow: TextOverflow.ellipsis,
                                maxLines: 2,
                              ),
                            ),
                        ],
                      ),

                      const SizedBox(height: 16),

                      //* Route Display (From → To with chips)
                      ...() {
                        final from = widget.ticket.fromLocation;
                        final to = widget.ticket.toLocation;

                        if (from != null && to != null) {
                          return <Widget>[
                            // Origin chip
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.surface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color:
                                      Theme.of(
                                            context,
                                          ).colorScheme.onSurface
                                          .withValues(alpha: 0.1),
                                  width: 0.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.05),
                                    blurRadius: 4,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.trip_origin,
                                    size: 20,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      from,
                                      style: Paragraph02(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurface,
                                      ).semiBold,
                                      overflow: TextOverflow.ellipsis,
                                      maxLines: 2,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // Arrow
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                child: Icon(
                                  Icons.arrow_downward_rounded,
                                  size: 24,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.primary.withValues(alpha: 0.6),
                                ),
                              ),
                            ),

                            // Destination chip
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.surface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color:
                                      Theme.of(
                                            context,
                                          ).colorScheme.onSurface
                                          .withValues(alpha: 0.1),
                                  width: 0.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.05),
                                    blurRadius: 4,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.location_on,
                                    size: 20,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      to,
                                      style: Paragraph02(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurface,
                                      ).semiBold,
                                      overflow: TextOverflow.ellipsis,
                                      maxLines: 2,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ];
                        } else {
                          // Fallback to primaryText
                          final primaryText = widget.ticket.primaryText;
                          if (primaryText == null || primaryText.isEmpty) {
                            return <Widget>[];
                          }

                          return <Widget>[
                            Text(
                              widget.ticket.primaryText ?? '',
                              style: Paragraph01(
                                color: Theme.of(context).colorScheme.onSurface,
                              ).semiBold,
                              overflow: TextOverflow.ellipsis,
                              maxLines: 3,
                            ),
                          ];
                        }
                      }(),

                      const SizedBox(height: 12),

                      //* Date - Time
                      TravelRowWidget(
                        title1: _isEvent ? 'Event Date' : 'Journey Date',
                        title2: 'Time',
                        value1: widget.ticket.startTime != null
                            ? DateTimeConverter.instance.formatDate(
                                widget.ticket.startTime!,
                              )
                            : 'Unknown',
                        value2: widget.ticket.startTime != null
                            ? DateTimeConverter.instance.formatTime(
                                widget.ticket.startTime!,
                              )
                            : 'Unknown',
                      ),

                      const SizedBox(height: 16),

                      if (widget.ticket.directionsUrl != null &&
                          !_isExporting) ...[
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              try {
                                final uri = Uri.parse(
                                  widget.ticket.directionsUrl!,
                                );
                                if (await canLaunchUrl(uri)) {
                                  await launchUrl(uri);
                                } else {
                                  if (context.mounted) {
                                    showSnackbar(
                                      context,
                                      'Could not open map URL',
                                      isError: true,
                                    );
                                  }
                                }
                              } on FormatException {
                                if (context.mounted) {
                                  showSnackbar(
                                    context,
                                    'Invalid directional URL',
                                    isError: true,
                                  );
                                }
                              }
                            },
                            icon: const Icon(Icons.map_outlined),
                            label: const Text('Get Directions'),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              side: BorderSide(
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      ...() {
                        final filteredExtras = getFilteredExtras(widget.ticket);
                        if (filteredExtras.isEmpty) return <Widget>[];

                        return <Widget>[
                          const SizedBox(height: 12),
                          // 2-column grid layout
                          for (var i = 0; i < filteredExtras.length; i += 2)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Left item
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          filteredExtras[i].title ?? '-',
                                          style: Paragraph03(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurface
                                                .withValues(alpha: 0.7),
                                          ).regular,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          filteredExtras[i].value ?? '-',
                                          overflow: TextOverflow.ellipsis,
                                          maxLines: 2,
                                          style: Paragraph03(
                                            color: Theme.of(
                                              context,
                                            ).colorScheme.onSurface,
                                          ).semiBold,
                                        ),
                                      ],
                                    ),
                                  ),
                                  // Right item (if exists)
                                  if (i + 1 < filteredExtras.length)
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            filteredExtras[i + 1].title ?? '-',
                                            style: Paragraph03(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurface
                                                  .withValues(alpha: 0.7),
                                            ).regular,
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            filteredExtras[i + 1].value ?? '-',
                                            overflow: TextOverflow.ellipsis,
                                            maxLines: 2,
                                            textAlign: TextAlign.end,
                                            style: Paragraph03(
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.onSurface,
                                            ).semiBold,
                                          ),
                                        ],
                                      ),
                                    )
                                  else
                                    const Expanded(child: SizedBox()),
                                ],
                              ),
                            ),
                        ];
                      }(),
                    ],
                  ),
                ),
                CustomPaint(
                  size: Size(MediaQuery.of(context).size.width * 0.95, 40),
                  painter: TravelTicketShapeLine(
                    backgroundColor: Theme.of(context).colorScheme.surface,
                    dashedLineColor: Theme.of(
                      context,
                    ).colorScheme.onSurface.withValues(alpha: 0.3),
                  ),
                ),
                if (widget.ticket.hasPnrOrId ||
                    qrPayload(widget.ticket) != null)
                  Container(
                    margin: const EdgeInsets.only(
                      bottom: 16,
                      left: 16,
                      right: 16,
                    ),
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: const BorderRadius.only(
                        bottomLeft: Radius.circular(16),
                        bottomRight: Radius.circular(16),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.1),
                          blurRadius: 8,
                          spreadRadius: 1,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Center(
                      child: QrImageView(
                        data:
                            qrPayload(widget.ticket) ??
                            widget.ticket.pnrOrId ??
                            'xxx',
                        size: 200,
                        backgroundColor: _isExporting
                            ? Colors.white
                            : Colors.transparent,
                        eyeStyle: QrEyeStyle(
                          eyeShape: QrEyeShape.square,
                          color: _isExporting
                              ? Colors.black
                              : Theme.of(context).colorScheme.onSurface,
                        ),
                        dataModuleStyle: QrDataModuleStyle(
                          dataModuleShape: QrDataModuleShape.square,
                          color: _isExporting
                              ? Colors.black
                              : Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                if (_conductorPhoneNumber != null && !_isExporting) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () async {
                          await _callConductor(_conductorPhoneNumber!);
                        },
                        icon: const Icon(Icons.call),
                        label: const Text('Call Conductor'),
                        style: FilledButton.styleFrom(
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
