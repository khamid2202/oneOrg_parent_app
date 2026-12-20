import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../api/api_client.dart';
import '../api/parent_api.dart';
import '../l10n/l10n.dart';
import '../state/children.dart';
import '../state/push.dart';
import '../state/query_cache.dart';
import '../util/dates.dart';
import '../widgets/chat_photo.dart';
import '../widgets/common.dart';
import '../widgets/emoji_panel.dart';
import '../widgets/query.dart';
import '../widgets/states.dart';
import '../widgets/theme.dart';
import 'shell.dart';

typedef Json = Map<String, dynamic>;

List<Json> _list(Object? v) => (v as List? ?? const []).cast<Json>();

const kChatThreadsKey = 'chat:threads';

/// The longest message the server takes.
const _maxLength = 2000;

/// The teachers of a chat: "Karimova Nodira, Saidov Aziz".
String chatTeachers(Json thread) => _list(thread['teachers']).map((t) => '${t['full_name'] ?? ''}').join(', ');

/// The Messages tab: one row per child, with their class teacher and the last
/// message.
class ChatsTab extends StatefulWidget {
  const ChatsTab({super.key});
  @override
  State<ChatsTab> createState() => _ChatsTabState();
}

class _ChatsTabState extends State<ChatsTab> {
  Timer? _timer;
  bool _shown = true;
  bool _active = true;
  Future<void> Function()? _reload;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onShow: () => _active = true, onHide: () => _active = false);
    // Only while the list is in front: never in the background.
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_shown && _active && (ModalRoute.of(context)?.isCurrent ?? true)) _reload?.call();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _shown = TabShown.of(context);
    final api = context.read<ParentApi>();
    return Query<Json>(
      cacheKey: kChatThreadsKey,
      load: api.chatThreads,
      builder: (context, q) {
        _reload = q.reload;
        final threads = _list(q.data?['result']);
        return RefreshIndicator(
          onRefresh: q.reload,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              PageTitle(context.t('nav.messages')),
              const SizedBox(height: 12),
              if (q.loading)
                const LoadingState()
              else if (q.data == null)
                ErrorState(error: q.error, onRetry: q.reload)
              else if (threads.isEmpty)
                // A student's own login has no chats.
                EmptyState(text: context.t('chat.parentsOnly'), icon: Icons.chat_bubble_outline)
              else ...[
                SectionTitle(context.t('chat.title')),
                PanelList(
                  children: [for (final t in threads) _ThreadRow(thread: t, many: threads.length > 1)],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _ThreadRow extends StatelessWidget {
  const _ThreadRow({required this.thread, required this.many});
  final Json thread;

  /// More than one child: say whose teacher this is.
  final bool many;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final teachers = chatTeachers(thread);
    final last = thread['last_message'] as Map?;
    final unread = asNum(thread['unread_count'])?.toInt() ?? 0;
    final preview = last == null
        ? context.t(thread['can_write'] == true ? 'chat.start' : _blockedKey(thread))
        : '${last['sender_side'] == 'teacher' ? '' : '${last['sender_name'] ?? ''}: '}${last['has_photo'] == true ? '📷 ${context.t('chat.photo')}' : last['body'] ?? ''}';
    final child = [
      '${thread['full_name'] ?? ''}'.split(' ').take(2).join(' '),
      '${thread['class_name'] ?? ''}',
    ].where((s) => s.isNotEmpty && s != 'null').join(' · ');
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => openPage(context, ChatScreen(personId: (thread['person_id'] as num).toInt())),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: c.accentSoft,
                child: Icon(Icons.chat_bubble_outline_rounded, size: 22, color: c.accentInk),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            teachers.isEmpty ? context.t('chat.teacher') : teachers,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (last?['created_at'] != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            _when(context, '${last!['created_at']}'),
                            style: TextStyle(fontSize: 12, color: c.muted),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      many ? child : context.t('chat.teacher'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: c.muted),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        color: unread > 0 ? c.ink : c.muted,
                        fontWeight: unread > 0 ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              if (thread['muted'] == true) ...[
                const SizedBox(width: 8),
                Icon(Icons.notifications_off_outlined, size: 18, color: c.muted),
              ],
              if (unread > 0) ...[const SizedBox(width: 8), Badge(label: Text('$unread'))],
            ],
          ),
        ),
      ),
    );
  }

  /// "14:05" today, else "13 Nov".
  static String _when(BuildContext context, String at) {
    final d = DateTime.tryParse(at)?.toLocal();
    if (d == null) return '';
    return iso(d) == today() ? DateFormat('HH:mm').format(d) : Fmt(context.lang).day(d);
  }
}

String _blockedKey(Json? thread) => thread?['blocked_reason'] == 'NOT_ENROLLED' ? 'chat.notEnrolled' : 'chat.noTeacher';

/// A message typed here that the server hasn't confirmed yet.
class _Outgoing {
  _Outgoing(this.body, [this.photo]) : clientId = _uuid();
  final String clientId;

  /// Empty for a photo.
  final String body;
  final Uint8List? photo;
  final at = DateTime.now();
  String? errorKey;
}

/// A child's chat with their homeroom teachers: text and photos.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.personId});
  final int personId;
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late final ParentApi _api = context.read<ParentApi>();
  late final Push _push = context.read<Push>();
  late final QueryCache _cache = context.read<QueryCache>();
  late final Unread _unread = context.read<Unread>();
  late final Children _children = context.read<Children>();
  late final AppLifecycleListener _lifecycle;
  final _text = TextEditingController();
  final _scroll = ScrollController();
  Timer? _timer;

  /// Saved messages by id, oldest first.
  List<Json> _messages = const [];
  final _outgoing = <_Outgoing>[];
  int _seen = 0;
  int _readUpTo = 0;
  bool _hasOlder = false;
  bool _loaded = false;
  bool _loadingOlder = false;
  bool _polling = false;
  bool _active = true;
  Object? _error;

  Json? get _thread => _list(
    _cache.peek<Json>(kChatThreadsKey)?['result'],
  ).where((t) => (t['person_id'] as num?)?.toInt() == widget.personId).firstOrNull;

  static int _id(Json m) => asNum(m['id'])!.toInt();

  @override
  void initState() {
    super.initState();
    _push.openChat = widget.personId;
    _lifecycle = AppLifecycleListener(
      onShow: () {
        _active = true;
        _push.openChat = widget.personId;
        _poll();
      },
      onHide: () {
        _active = false;
        _push.openChat = null;
      },
    );
    _scroll.addListener(() {
      if (_scroll.hasClients && _scroll.position.extentAfter < 300) _loadOlder();
    });
    _open();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    if (_push.openChat == widget.personId) _push.openChat = null;
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    setState(() => _error = null);
    try {
      // From a push the list may not be loaded yet; it says who the teachers are.
      final threads = _thread == null
          ? _cache.fetch<Json>(kChatThreadsKey, _api.chatThreads).then<Object?>((r) => r).catchError((_) => null)
          : Future<Object?>.value();
      final (data, _) = await (_api.chatMessages(widget.personId), threads).wait;
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _hasOlder = (data['meta'] as Map?)?['has_more'] == true;
        _merge(data);
      });
      _markRead();
    } on ParallelWaitError<dynamic, dynamic> catch (e) {
      final errors = e.errors as (AsyncError?, AsyncError?);
      if (mounted) setState(() => _error = errors.$1?.error ?? errors.$2?.error);
    }
  }

  /// Puts new rows in, whichever request they came from, each one once.
  void _merge(Json data) {
    final byId = {for (final m in _messages) _id(m): m};
    for (final m in _list(data['result'])) {
      byId[_id(m)] = m;
      _outgoing.removeWhere((o) => o.clientId == m['client_id']);
    }
    _messages = [for (final id in byId.keys.toList()..sort()) byId[id]!];
    final seen = asNum((data['meta'] as Map?)?['seen_message_id'])?.toInt() ?? 0;
    if (seen > _seen) _seen = seen;
  }

  Future<void> _poll() async {
    if (!_loaded || _polling || !_active || !mounted) return;
    _polling = true;
    try {
      // With no messages yet, 0 reads from the start.
      final data = await _api.chatMessages(widget.personId, afterId: _messages.isEmpty ? 0 : _id(_messages.last));
      if (!mounted) return;
      final before = (_messages.length, _seen, _outgoing.length);
      _merge(data);
      if (before != (_messages.length, _seen, _outgoing.length)) setState(() {});
      _markRead();
    } catch (_) {
      // The next try is four seconds away.
    } finally {
      _polling = false;
    }
  }

  Future<void> _loadOlder() async {
    if (!_hasOlder || _loadingOlder || _messages.isEmpty) return;
    _loadingOlder = true;
    try {
      final data = await _api.chatMessages(widget.personId, beforeId: _id(_messages.first));
      if (!mounted) return;
      setState(() {
        _hasOlder = (data['meta'] as Map?)?['has_more'] == true;
        _merge(data);
      });
    } catch (_) {
      // Scrolling again asks again.
    } finally {
      _loadingOlder = false;
    }
  }

  Future<void> _markRead() async {
    final theirs = _messages.where((m) => m['mine'] != true).lastOrNull;
    if (theirs == null || !_active) return;
    final last = _id(theirs);
    if (last <= _readUpTo) return;
    final before = _readUpTo;
    _readUpTo = last;
    try {
      await _api.markChatRead(widget.personId, last);
      _unread.refresh(_children.list);
      await _cache.fetch<Json>(kChatThreadsKey, _api.chatThreads);
      _cache.refresh();
    } catch (_) {
      _readUpTo = before;
    }
  }

  void _send() {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    final message = _Outgoing(body);
    _outgoing.add(message);
    _text.clear();
    _deliver(message);
  }

  Future<void> _sendPhotos() async {
    final List<Uint8List> photos;
    try {
      photos = await chooseChatPhotos(
        context,
        cameraLabel: tr(_lang, 'chat.camera'),
        galleryLabel: tr(_lang, 'chat.gallery'),
        sendLabel: tr(_lang, 'chat.send'),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(_lang, 'chat.noPhotoAccess'))));
      return;
    }
    if (!mounted || photos.isEmpty) return;
    final messages = [for (final p in photos) _Outgoing('', p)];
    setState(() => _outgoing.addAll(messages));
    // One after another, so they arrive in this order.
    for (final m in messages) {
      if (!mounted) return;
      await _deliver(m);
    }
  }

  String _photoKey(Json m) => '${widget.personId}/${m['id']}';

  /// Sends a message, or sends it again: the server saves it once.
  Future<void> _deliver(_Outgoing message) async {
    setState(() => message.errorKey = null);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    try {
      final photo = message.photo;
      final data = photo == null
          ? await _api.sendChatMessage(widget.personId, message.clientId, message.body)
          : await _api.sendChatPhoto(widget.personId, message.clientId, photo);
      if (photo != null) rememberChatPhoto(_photoKey(data['result'] as Json), photo);
      if (!mounted) return;
      setState(() {
        _merge({
          'result': [data['result']],
        });
        _outgoing.remove(message);
      });
      // Someone may have written in between: the poll fetches after the
      // newest id only, so read the last page once.
      final page = await _api.chatMessages(widget.personId);
      if (mounted) setState(() => _merge(page));
    } catch (e) {
      if (!mounted || !_outgoing.contains(message)) return;
      setState(
        () => message.errorKey = switch (statusOf(e)) {
          409 => 'chat.closed',
          429 => 'chat.tooFast',
          _ => errorKey(e),
        },
      );
    }
  }

  Future<void> _toggleMute() async {
    final muted = _thread?['muted'] != true;
    try {
      await _api.muteChat(widget.personId, muted);
      await _cache.fetch<Json>(kChatThreadsKey, _api.chatThreads);
      _cache.refresh();
      if (!mounted) return;
      setState(() {});
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr(_lang, muted ? 'chat.muted' : 'chat.unmuted'))));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(_lang, errorKey(e)))));
    }
  }

  String _lang = 'uz';

  @override
  Widget build(BuildContext context) {
    _lang = context.lang;
    final thread = _thread;
    final child = _children.list.where((c) => c.id == widget.personId).firstOrNull;
    final teachers = thread == null ? '' : chatTeachers(thread);
    final muted = thread?['muted'] == true;

    final Widget body;
    if (!_loaded && _error != null) {
      body = statusOf(_error) == 403
          ? EmptyState(text: context.t('chat.parentsOnly'), icon: Icons.lock_outline)
          : ErrorState(error: _error, onRetry: _open);
    } else if (!_loaded) {
      body = const Padding(padding: EdgeInsets.all(16), child: LoadingState());
    } else {
      body = Column(
        children: [
          Expanded(child: _messageList(context)),
          if (thread == null || thread['can_write'] == true)
            _Composer(controller: _text, onSend: _send, onPhoto: _sendPhotos)
          else
            _Closed(text: context.t(_blockedKey(thread))),
        ],
      );
    }

    return SubPage(
      // A conversation: pulling down scrolls back, it doesn't reload.
      refresh: false,
      title: teachers.isEmpty ? context.t('chat.teacher') : teachers,
      subtitle: child == null ? null : [child.shortName, child.className].where((s) => s.isNotEmpty).join(' · '),
      actions: [
        if (thread != null)
          IconButton(
            tooltip: context.t(muted ? 'chat.unmute' : 'chat.mute'),
            onPressed: _toggleMute,
            icon: Icon(muted ? Icons.notifications_off_outlined : Icons.notifications_none),
          ),
        const SizedBox(width: 4),
      ],
      child: body,
    );
  }

  Widget _messageList(BuildContext context) {
    final c = context.c;
    // Newest first: the list is drawn from the bottom up.
    final rows = <Widget>[
      for (final o in _outgoing.reversed)
        _Bubble(
          key: ValueKey(o.clientId),
          body: o.body,
          time: o.at,
          mine: true,
          status: o.errorKey == null ? _Status.sending : _Status.failed,
          errorText: o.errorKey == null ? null : context.t(o.errorKey!),
          onTap: o.errorKey == null ? null : () => _deliver(o),
          photo: o.photo == null
              ? null
              : ChatPhoto(
                  label: context.t('chat.photo'),
                  bytes: o.photo,
                  onTap: o.errorKey == null ? null : () => _deliver(o),
                ),
        ),
    ];
    for (var i = _messages.length - 1; i >= 0; i--) {
      final m = _messages[i];
      final at = DateTime.tryParse('${m['created_at']}')?.toLocal() ?? DateTime.now();
      final prev = i > 0 ? _messages[i - 1] : null;
      final prevAt = prev == null ? null : DateTime.tryParse('${prev['created_at']}')?.toLocal();
      final newDay = prevAt == null || iso(prevAt) != iso(at);
      final mine = m['mine'] == true;
      rows.add(
        _Bubble(
          key: ValueKey(m['client_id'] ?? m['id']),
          body: '${m['body'] ?? ''}',
          photo: m['has_photo'] != true
              ? null
              : ChatPhoto(
                  key: ValueKey(m['id']),
                  label: context.t('chat.photo'),
                  photoKey: _photoKey(m),
                  load: () => _api.chatPhoto(widget.personId, _id(m)),
                ),
          time: at,
          mine: mine,
          // The name once per run of messages; another parent's too.
          sender: mine || (!newDay && prev?['sender_name'] == m['sender_name'] && prev?['mine'] != true)
              ? null
              : _senderOf(context, m),
          status: !mine ? null : (_id(m) <= _seen ? _Status.seen : _Status.sent),
        ),
      );
      if (newDay) {
        rows.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              iso(at) == today() ? context.t('common.today') : Fmt(context.lang).dayLong(at),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.muted),
            ),
          ),
        );
      }
    }
    if (_hasOlder) {
      rows.add(
        const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
        ),
      );
    } else {
      rows.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 20, 12, 8),
          child: Text(
            context.t('chat.about'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: c.muted),
          ),
        ),
      );
    }
    return ListView(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: rows,
    );
  }

  static String _senderOf(BuildContext context, Json m) {
    final name = '${m['sender_name'] ?? ''}';
    if (m['sender_side'] == 'teacher') return name;
    final relation = '${m['sender_relation'] ?? ''}'.toLowerCase();
    const known = {'mother', 'father'};
    return known.contains(relation) ? '$name · ${context.t('chat.relation.$relation')}' : name;
  }
}

enum _Status { sending, failed, sent, seen }

class _Bubble extends StatelessWidget {
  const _Bubble({
    super.key,
    required this.body,
    required this.time,
    required this.mine,
    this.sender,
    this.status,
    this.errorText,
    this.onTap,
    this.photo,
  });
  final String body;
  final Widget? photo;
  final DateTime time;
  final bool mine;
  final String? sender, errorText;
  final _Status? status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // White on the deep violet in both themes; the light accent of the dark
    // theme would be too pale behind white text.
    final ink = mine ? Colors.white : c.ink;
    final soft = mine ? const Color(0xFFE2D8FB) : c.muted;
    final failed = status == _Status.failed;
    final error = Theme.of(context).brightness == Brightness.dark ? const Color(0xFFFB7185) : const Color(0xFFE11D48);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
        child: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              if (sender != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
                  child: Text(
                    sender!,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.muted),
                  ),
                ),
              GestureDetector(
                onTap: onTap,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                  decoration: BoxDecoration(
                    color: mine ? kHeroFill : c.surface,
                    borderRadius: BorderRadius.circular(16).copyWith(
                      bottomRight: mine ? const Radius.circular(4) : null,
                      bottomLeft: mine ? null : const Radius.circular(4),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      photo ??
                          SelectableText(
                            body,
                            style: TextStyle(fontSize: 15, height: 1.35, color: ink),
                            onTap: onTap,
                          ),
                      const SizedBox(height: 2),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(DateFormat('HH:mm').format(time), style: TextStyle(fontSize: 11, color: soft)),
                          if (status != null) ...[
                            const SizedBox(width: 4),
                            Icon(
                              switch (status!) {
                                _Status.sending => Icons.schedule,
                                _Status.failed => Icons.error_outline,
                                _Status.sent => Icons.done,
                                _Status.seen => Icons.done_all,
                              },
                              size: 14,
                              color: soft,
                              semanticLabel: context.t('chat.status.${status!.name}'),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (failed)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                  child: Text(
                    '${errorText ?? ''} ${context.t('chat.tapRetry')}',
                    style: TextStyle(fontSize: 12, color: error),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Composer extends StatefulWidget {
  const _Composer({required this.controller, required this.onSend, required this.onPhoto});
  final TextEditingController controller;
  final VoidCallback onSend, onPhoto;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  late final _focus = FocusNode()..addListener(_onFocus);

  /// The emoji panel is open in the keyboard's place.
  bool _emojis = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _toggleEmojis() {
    if (_emojis) {
      _focus.requestFocus(); // the keyboard comes back, the panel goes
    } else {
      _focus.unfocus();
      setState(() => _emojis = true);
    }
  }

  void _onFocus() {
    if (_focus.hasFocus && _emojis) setState(() => _emojis = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Material(
      color: c.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: widget.controller,
                      focusNode: _focus,
                      minLines: 1,
                      maxLines: 5,
                      maxLength: _maxLength,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: context.t('chat.hint'),
                        prefixIcon: IconButton(
                          tooltip: context.t(_emojis ? 'chat.keyboard' : 'chat.emojis'),
                          onPressed: _toggleEmojis,
                          icon: Icon(_emojis ? Icons.keyboard_outlined : Icons.emoji_emotions_outlined, color: c.muted),
                        ),
                        suffixIcon: IconButton(
                          tooltip: context.t('chat.photo'),
                          onPressed: widget.onPhoto,
                          icon: Icon(Icons.add_photo_alternate_outlined, color: c.muted),
                        ),
                        counterText: '',
                        filled: true,
                        fillColor: c.sunken,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  ValueListenableBuilder(
                    valueListenable: widget.controller,
                    builder: (context, value, _) => IconButton(
                      tooltip: context.t('chat.send'),
                      onPressed: value.text.trim().isEmpty ? null : widget.onSend,
                      icon: const Icon(Icons.send_rounded),
                      color: c.accent,
                    ),
                  ),
                ],
              ),
              if (_emojis) EmojiPanel(controller: widget.controller, max: _maxLength),
            ],
          ),
        ),
      ),
    );
  }
}

class _Closed extends StatelessWidget {
  const _Closed({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: context.c.surface,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: context.c.muted),
        ),
      ),
    ),
  );
}

/// A random (version 4) UUID.
String _uuid() {
  final r = Random.secure();
  final b = [for (var i = 0; i < 16; i++) r.nextInt(256)];
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}
