import 'dart:typed_data';
import 'dart:ui';

import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

enum TicketExportFormat { image, pdf }

/// Turns a captured ticket PNG into a shareable PNG or PDF file.
class TicketExportService {
  const TicketExportService();

  Future<void> export({
    required Uint8List pngBytes,
    required TicketExportFormat format,
    required double pixelRatio,
    String? text,
    Rect? sharePositionOrigin,
  }) async {
    final isPdf = format == TicketExportFormat.pdf;
    final bytes = isPdf ? await _toPdf(pngBytes, pixelRatio) : pngBytes;
    final mimeType = isPdf ? 'application/pdf' : 'image/png';
    final fileName =
        'ticket_${DateTime.now().millisecondsSinceEpoch}'
        '.${isPdf ? 'pdf' : 'png'}';

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: mimeType)],
        fileNameOverrides: [fileName],
        text: text,
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  }

  /// A single page sized to the ticket, so nothing is cropped or stretched.
  Future<Uint8List> _toPdf(Uint8List pngBytes, double pixelRatio) async {
    final document = PdfDocument();
    try {
      final image = PdfBitmap(pngBytes);
      final size = Size(image.width / pixelRatio, image.height / pixelRatio);

      document.pageSettings
        ..margins.all = 0
        ..orientation = size.width > size.height
            ? PdfPageOrientation.landscape
            : PdfPageOrientation.portrait
        ..size = size;

      document.pages.add().graphics.drawImage(image, Offset.zero & size);

      return Uint8List.fromList(await document.save());
    } finally {
      document.dispose();
    }
  }
}
