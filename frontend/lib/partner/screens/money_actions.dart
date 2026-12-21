/// Refunds and spreadsheet downloads, used from several partner screens.
library;

import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/api_service.dart';
import '../partner_api.dart';
import 'partner_ui.dart';

/// Gives money back to the rider's EcoCharge wallet. The server applies the
/// role's limits.
Future<void> refundDialog(BuildContext context,
    {String? sessionId, String? swapId, required num left, required Future<void> Function() reload}) async {
  // One id per form, so a double tap can't refund twice.
  final requestId = 'app-${DateTime.now().microsecondsSinceEpoch}';
  final values = await showForm(context, 'Refund to the rider\'s wallet', [
    Field('amount', 'Amount in ₹, up to ${left.toStringAsFixed(2)}', type: FieldType.number),
    const Field('reason', 'Reason (the rider will see it)'),
  ]);
  if (values == null || !context.mounted) return;
  await runPartnerAction(
    context,
    () => PartnerApi().post('/refunds', {
      ...values,
      if (sessionId != null) 'sessionId': sessionId,
      if (swapId != null) 'swapId': swapId,
      'requestId': requestId,
    }),
    done: 'Refunded',
  );
  await reload();
}

/// Downloads a CSV and hands it to the share sheet (or the browser).
Future<void> shareCsv(BuildContext context, String path, String filename, [Map<String, String>? query]) async {
  try {
    final bytes = await PartnerApi().download(path, {...?query, 'format': 'csv'});
    await Share.shareXFiles(
      [XFile.fromData(Uint8List.fromList(bytes), mimeType: 'text/csv', name: filename)],
      fileNameOverrides: [filename],
    );
  } on ExportPending catch (pending) {
    if (!context.mounted) return;
    final open = await confirmDialog(
        context, 'Preparing a large file', 'Give it a minute, then open the link. It works for one day.',
        yes: 'Open link');
    if (open) await launchUrl(Uri.parse(pending.url), mode: LaunchMode.externalApplication);
  } catch (e) {
    if (context.mounted) say(context, e is ApiException ? e.message : "Couldn't download the file.");
  }
}
