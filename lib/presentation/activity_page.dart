import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'app_bloc.dart';
import '../domain/pet_repository.dart';

const _coral = Color(0xFFC13584);
const _orange = Color(0xFFFF7A59);

class ActivityPage extends StatefulWidget {
  final AppState state;
  final PetRepository? repository;
  final ValueChanged<Map<String, dynamic>>? onMedicalSelected;
  final ValueChanged<Map<String, dynamic>>? onSosSelected;
  final ValueChanged<Map<String, dynamic>>? onRoomSelected;
  final ValueChanged<Map<String, dynamic>>? onNotificationSelected;

  const ActivityPage({
    super.key,
    required this.state,
    this.repository,
    this.onMedicalSelected,
    this.onSosSelected,
    this.onRoomSelected,
    this.onNotificationSelected,
  });

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  final List<Json> _olderNotifications = [];
  final Set<String> _locallyReadIds = {};
  final Set<String> _expandedSections = {};
  String? _nextCursor;
  bool _loadingOlder = false;
  bool _reachedEnd = false;

  @override
  void didUpdateWidget(covariant ActivityPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.state.data, widget.state.data)) {
      _locallyReadIds.clear();
    }
  }

  Future<void> _selectNotification(Json item) async {
    final selected = Json.from(item);
    final id = selected['id']?.toString();
    if (id != null && _locallyReadIds.contains(id)) {
      selected['readAt'] = DateTime.now().toIso8601String();
    }
    if (id != null && selected['readAt'] == null && widget.repository != null) {
      try {
        await widget.repository!.markNotificationRead(id);
        if (!mounted) return;
        setState(() {
          _locallyReadIds.add(id);
          for (final older in _olderNotifications) {
            if (older['id'] == id) {
              older['readAt'] = DateTime.now().toIso8601String();
            }
          }
        });
        context.read<AppBloc>().add(LoadApp());
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không đánh dấu được thông báo đã đọc.'),
          ),
        );
      }
    }
    if (mounted) widget.onNotificationSelected?.call(selected);
  }

  Future<void> _loadOlder(List<Json> current) async {
    final repository = widget.repository;
    if (repository == null || _loadingOlder || current.isEmpty) return;
    final cursor = _nextCursor ?? current.last['id']?.toString();
    if (cursor == null) return;
    setState(() => _loadingOlder = true);
    try {
      final page = await repository.notificationPage(cursor: cursor);
      if (!mounted) return;
      setState(() {
        final seen = current.map((item) => item['id']).toSet();
        _olderNotifications.addAll(
          List<Json>.from(page['items'] ?? [])
              .where((item) => seen.add(item['id'])),
        );
        _nextCursor = page['nextCursor']?.toString();
        _reachedEnd = _nextCursor == null;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không tải được thông báo cũ. Vui lòng thử lại.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final due =
        widget.state
            .list('medical')
            .where((item) => item['nextDueDate'] != null)
            .toList()
          ..sort(
            (a, b) => a['nextDueDate'].toString().compareTo(
              b['nextDueDate'].toString(),
            ),
          );
    final alerts = widget.state
        .list('sos')
        .where((item) => item['status'] == 'MISSING')
        .toList();
    final rooms = widget.state.list('rooms');
    final notifications = [
      ...widget.state.list('notifications'),
      ..._olderNotifications.where(
        (older) => !widget.state
            .list('notifications')
            .any((current) => current['id'] == older['id']),
      ),
    ];
    final visibleNotifications = notifications
        .where((item) => item['kind'] != 'CHAT_MESSAGE')
        .toList();
    final seenPeople = <String>{};
    final recentRooms = rooms.where((room) {
      final otherUserId = room['otherUserId']?.toString();
      final name = room['name']?.toString().trim().toLowerCase();
      final key = otherUserId != null && otherUserId.isNotEmpty
          ? 'user:$otherUserId'
          : name != null && name.isNotEmpty
          ? 'name:$name'
          : 'room:${room['id']}';
      return seenPeople.add(key);
    }).toList();
    final unread =
        (widget.state.data['unreadNotificationCount'] as num?)?.toInt() ??
        notifications
            .where(
              (item) =>
                  item['readAt'] == null ||
                  _locallyReadIds.contains(item['id']?.toString()),
            )
            .length;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Hoạt động',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          _hero((unread - _locallyReadIds.length).clamp(0, unread)),
          const SizedBox(height: 20),
          if (visibleNotifications.isNotEmpty) ...[
            const _Label('Dành cho bạn'),
            ..._sectionRows(
              'notifications',
              visibleNotifications,
              (item) => _activityTile(
                icon: switch (item['kind']) {
                  'CHAT_MESSAGE' ||
                  'POST_COMMENT' ||
                  'COMMENT_REPLY' => Icons.chat_bubble_rounded,
                  'POST_LIKE' || 'COMMENT_LIKE' => Icons.favorite_rounded,
                  _ => Icons.pets_rounded,
                },
                title: item['title']?.toString() ?? 'Hoạt động mới',
                subtitle: item['body']?.toString() ?? '',
                color:
                    item['readAt'] == null &&
                        !_locallyReadIds.contains(item['id']?.toString())
                    ? _coral
                    : Colors.grey,
                onTap: widget.onNotificationSelected == null
                    ? null
                    : () => _selectNotification(item),
              ),
            ),
            if (widget.repository != null &&
                !_reachedEnd &&
                (_nextCursor != null || notifications.length >= 50))
              Center(
                child: TextButton(
                  onPressed: _loadingOlder
                      ? null
                      : () => _loadOlder(notifications),
                  child: Text(
                    _loadingOlder ? 'Đang tải...' : 'Xem thông báo cũ',
                  ),
                ),
              ),
          ],
          if (due.isNotEmpty) ...[
            const _Label('Nhắc lịch sức khỏe'),
            ..._sectionRows(
              'medical',
              due,
              (item) => _activityTile(
                icon: Icons.health_and_safety_rounded,
                title: item['title'] ?? 'Lịch chăm sóc',
                subtitle: _reminderStatus(item['nextDueDate']),
                color: _isOverdue(item['nextDueDate'])
                    ? const Color(0xFFE63946)
                    : _coral,
                onTap: widget.onMedicalSelected == null
                    ? null
                    : () => widget.onMedicalSelected!(
                        Map<String, dynamic>.from(item),
                      ),
              ),
            ),
          ],
          if (alerts.isNotEmpty) ...[
            const _Label('SOS gần bạn'),
            ..._sectionRows(
              'sos',
              alerts,
              (item) => _activityTile(
                icon: Icons.radar_rounded,
                title: '${item['pet']?['name'] ?? 'Một bé'} đang thất lạc',
                subtitle: item['lastSeenAddress'] ?? 'Xem trên bản đồ SOS',
                color: const Color(0xFFE63946),
                onTap: widget.onSosSelected == null
                    ? null
                    : () => widget.onSosSelected!(
                        Map<String, dynamic>.from(item),
                      ),
              ),
            ),
          ],
          if (recentRooms.isNotEmpty) ...[
            const _Label('Tin nhắn'),
            ..._sectionRows(
              'rooms',
              recentRooms,
              (room) => _activityTile(
                icon: Icons.chat_bubble_rounded,
                title: room['name'] ?? 'Trò chuyện',
                subtitle:
                    room['lastMessage'] ?? 'Bạn có một cuộc trò chuyện mới',
                color: _orange,
                onTap: widget.onRoomSelected == null
                    ? null
                    : () => widget.onRoomSelected!(
                        Map<String, dynamic>.from(room),
                      ),
              ),
            ),
          ],
          if (due.isEmpty &&
              alerts.isEmpty &&
              rooms.isEmpty &&
              notifications.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 100),
              child: Center(child: Text('Bạn đã xem hết mọi hoạt động.')),
            ),
        ],
      ),
    );
  }

  List<Widget> _sectionRows(
    String key,
    List<Json> items,
    Widget Function(Json item) buildRow,
  ) {
    final expanded = _expandedSections.contains(key);
    final shown = expanded || items.length < 5 ? items : items.take(4);
    return [
      ...shown.map(buildRow),
      if (items.length >= 5)
        Center(
          child: TextButton(
            onPressed: () => setState(() {
              if (expanded) {
                _expandedSections.remove(key);
              } else {
                _expandedSections.add(key);
              }
            }),
            child: Text(expanded ? 'Thu gọn' : 'Xem thêm'),
          ),
        ),
    ];
  }

  bool _isOverdue(dynamic value) {
    final due = DateTime.tryParse(value?.toString() ?? '');
    if (due == null) return false;
    return DateUtils.dateOnly(due.toLocal())
        .isBefore(DateUtils.dateOnly(DateTime.now()));
  }

  String _reminderStatus(dynamic value) {
    final due = DateTime.tryParse(value?.toString() ?? '');
    if (due == null) return 'Chưa có ngày nhắc hợp lệ';
    final date = DateUtils.dateOnly(due.toLocal());
    final days = date.difference(DateUtils.dateOnly(DateTime.now())).inDays;
    final label = date.toIso8601String().split('T').first;
    if (days < 0) return 'Quá hạn ${-days} ngày · $label';
    if (days == 0) return 'Đến hạn hôm nay · $label';
    if (days == 1) return 'Đến hạn ngày mai · $label';
    return 'Nhắc lại vào $label';
  }

  Widget _hero(int count) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: const LinearGradient(colors: [_coral, _orange]),
    ),
    child: Row(
      children: [
        const Icon(Icons.favorite_rounded, color: Colors.white, size: 36),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            count == 0 ? 'Bạn đã xem hết thông báo' : 'Có $count thông báo mới',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _activityTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    VoidCallback? onTap,
  }) => Card(
    margin: const EdgeInsets.only(bottom: 10),
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: .15),
        child: Icon(icon, color: color),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: onTap == null ? null : const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    ),
  );
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 8, 2, 10),
    child: Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
    ),
  );
}
