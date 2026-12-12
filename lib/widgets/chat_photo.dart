import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// The last photos shown, by chat and message. A message's photo never
/// changes, and they stay off the phone's storage.
final _loaded = <String, Uint8List>{};

void rememberChatPhoto(String key, Uint8List bytes) {
  _loaded.remove(key);
  _loaded[key] = bytes;
  while (_loaded.length > 40) {
    _loaded.remove(_loaded.keys.first);
  }
}

/// A photo in a message: loaded once, opened full screen with a tap.
class ChatPhoto extends StatefulWidget {
  const ChatPhoto({
    super.key,
    required this.label,
    this.bytes,
    this.photoKey = '',
    this.load,
    this.onTap,
  });

  /// "Photo", for screen readers.
  final String label;

  /// A photo that is still being sent.
  final Uint8List? bytes;

  final String photoKey;
  final Future<Uint8List> Function()? load;

  /// Instead of opening it.
  final VoidCallback? onTap;

  @override
  State<ChatPhoto> createState() => _ChatPhotoState();
}

class _ChatPhotoState extends State<ChatPhoto> {
  Uint8List? _bytes;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _bytes = widget.bytes ?? _loaded[widget.photoKey];
    if (_bytes == null) _load();
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final bytes = await widget.load!();
      rememberChatPhoto(widget.photoKey, bytes);
      if (mounted) setState(() => _bytes = bytes);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    // One size for all, so the chat doesn't jump as photos come in.
    return Semantics(
      label: widget.label,
      button: true,
      child: GestureDetector(
        onTap:
            widget.onTap ??
            (bytes != null
                ? () => _open(context, bytes)
                : _failed
                ? _load
                : null),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: 220,
            height: 220,
            color: const Color(0x22888888),
            child: bytes != null
                ? Image.memory(
                    bytes,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.broken_image_outlined),
                  )
                : Center(
                    child: _failed
                        ? const Icon(Icons.refresh_rounded, size: 32)
                        : const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                  ),
          ),
        ),
      ),
    );
  }

  static void _open(BuildContext context, Uint8List bytes) =>
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => _PhotoPage(photos: [bytes]),
        ),
      );
}

/// Asks for the camera or the gallery, then shows the photos before they go:
/// a sent one can't be taken back. Empty when the user changed their mind;
/// throws when the phone doesn't allow the camera or the photos.
Future<List<Uint8List>> chooseChatPhotos(
  BuildContext context, {
  required String cameraLabel,
  required String galleryLabel,
  required String sendLabel,
}) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: Text(cameraLabel),
            onTap: () => Navigator.pop(sheet, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(galleryLabel),
            onTap: () => Navigator.pop(sheet, ImageSource.gallery),
          ),
        ],
      ),
    ),
  );
  if (source == null) return const [];

  // Small enough for a phone connection, large enough to read a document.
  const side = 1600.0, quality = 80;
  final picker = ImagePicker();
  final files = source == ImageSource.camera
      ? [
          ?await picker.pickImage(
            source: source,
            maxWidth: side,
            maxHeight: side,
            imageQuality: quality,
            requestFullMetadata: false,
          ),
        ]
      : await picker.pickMultiImage(
          maxWidth: side,
          maxHeight: side,
          imageQuality: quality,
          limit: 10,
          requestFullMetadata: false,
        );
  // Some older phones don't know the limit.
  final photos = [for (final f in files.take(10)) await f.readAsBytes()];
  if (photos.isEmpty || !context.mounted) return const [];
  final send = await Navigator.of(context, rootNavigator: true).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _PhotoPage(photos: photos, sendLabel: sendLabel),
    ),
  );
  return send == true ? photos : const [];
}

/// Photos on black, to zoom and swipe through; with [sendLabel] also to send.
class _PhotoPage extends StatefulWidget {
  const _PhotoPage({required this.photos, this.sendLabel});
  final List<Uint8List> photos;
  final String? sendLabel;

  @override
  State<_PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<_PhotoPage> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final count = widget.photos.length;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        leading: const CloseButton(),
        title: count > 1 ? Text('${_page + 1} / $count') : null,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView(
                onPageChanged: (i) => setState(() => _page = i),
                children: [
                  for (final photo in widget.photos)
                    InteractiveViewer(
                      maxScale: 5,
                      child: Center(child: Image.memory(photo)),
                    ),
                ],
              ),
            ),
            if (widget.sendLabel case final label?)
              Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                    ),
                    onPressed: () => Navigator.pop(context, true),
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: Text(count > 1 ? '$label ($count)' : label),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
