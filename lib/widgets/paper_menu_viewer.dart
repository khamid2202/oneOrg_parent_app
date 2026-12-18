import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/l10n.dart';

/// The chef's paper menu inside the app: a photo to zoom, or a PDF to
/// scroll and zoom. The browser stays one tap away, to save or share it.
class PaperMenuViewer extends StatefulWidget {
  const PaperMenuViewer({super.key, required this.uri, required this.pdf});

  final Uri uri;
  final bool pdf;

  static Future<void> open(BuildContext context, {required Uri uri, required bool pdf}) =>
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => PaperMenuViewer(uri: uri, pdf: pdf),
        ),
      );

  @override
  State<PaperMenuViewer> createState() => _PaperMenuViewerState();
}

class _PaperMenuViewerState extends State<PaperMenuViewer> {
  /// Changed to load again after a failure.
  int _attempt = 0;

  Future<void> _openInBrowser() async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = context.t('menu.fileFailed');
    final ok = await launchUrl(widget.uri, mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!ok) messenger.showSnackBar(SnackBar(content: Text(failed)));
  }

  Widget _failed() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.broken_image_outlined, size: 40, color: Colors.white70),
          const SizedBox(height: 12),
          Text(
            context.t('menu.fileFailed'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
            onPressed: () => setState(() => _attempt++),
            child: Text(context.t('common.retry')),
          ),
        ],
      ),
    ),
  );

  static const _spinner = Center(child: CircularProgressIndicator(color: Colors.white));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        leading: const CloseButton(),
        title: Text(context.t('menu.paper')),
        actions: [
          IconButton(
            tooltip: context.t('menu.openBrowser'),
            icon: const Icon(Icons.open_in_new),
            onPressed: _openInBrowser,
          ),
        ],
      ),
      body: SafeArea(
        child: KeyedSubtree(
          key: ValueKey(_attempt),
          child: widget.pdf
              ? PdfViewer.uri(
                  widget.uri,
                  params: PdfViewerParams(
                    backgroundColor: Colors.black,
                    loadingBannerBuilder: (_, _, _) => _spinner,
                    errorBannerBuilder: (_, _, _, _) => _failed(),
                  ),
                )
              : InteractiveViewer(
                  maxScale: 6,
                  child: Center(
                    child: Image.network(
                      widget.uri.toString(),
                      loadingBuilder: (_, child, progress) => progress == null ? child : _spinner,
                      errorBuilder: (_, _, _) => _failed(),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
