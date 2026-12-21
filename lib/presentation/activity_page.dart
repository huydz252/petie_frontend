import 'package:flutter/material.dart';

import 'app_bloc.dart';

const _coral = Color(0xFFC13584);
const _orange = Color(0xFFFF7A59);

class ActivityPage extends StatelessWidget {
  final AppState state;
  final ValueChanged<Map<String, dynamic>>? onMedicalSelected;
  final ValueChanged<Map<String, dynamic>>? onSosSelected;
  final ValueChanged<Map<String, dynamic>>? onRoomSelected;
  final ValueChanged<Map<String, dynamic>>? onNotificationSelected;

  const ActivityPage({
    super.key,
    required this.state,
    this.onMedicalSelected,
    this.onSosSelected,
    this.onRoomSelected,
    this.onNotificationSelected,
  });

  @override
  Widget build(BuildContext context) {
    final due =
        state
            .list('medical')
            .where((item) => item['nextDueDate'] != null)
            .toList()
          ..sort(
            (a, b) => a['nextDueDate'].toString().compareTo(
              b['nextDueDate'].toString(),
            ),
          );
    final alerts = state
        .list('sos')
        .where((item) => item['status'] == 'MISSING')
        .toList();
    final rooms = state.list('rooms');
    final notifications = state.list('notifications');
    final unread = notifications.where((item) => item['readAt'] == null).length;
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
          _hero(unread),
          const SizedBox(height: 20),
          if (notifications.isNotEmpty) ...[
            const _Label('Dành cho bạn'),
            ...notifications.map(
              (item) => _activityTile(
                icon: item['kind'] == 'CHAT_MESSAGE'
                    ? Icons.chat_bubble_rounded
                    : Icons.pets_rounded,
                title: item['title']?.toString() ?? 'Hoạt động mới',
                subtitle: item['body']?.toString() ?? '',
                color: item['readAt'] == null ? _coral : Colors.grey,
                onTap: onNotificationSelected == null
                    ? null
                    : () => onNotificationSelected!(
                        Map<String, dynamic>.from(item),
                      ),
              ),
            ),
          ],
          if (due.isNotEmpty) ...[
            const _Label('Nhắc lịch sức khỏe'),
            ...due.map(
              (item) => _activityTile(
                icon: Icons.health_and_safety_rounded,
                title: item['title'] ?? 'Lịch chăm sóc',
                subtitle: _reminderStatus(item['nextDueDate']),
                color: _isOverdue(item['nextDueDate'])
                    ? const Color(0xFFE63946)
                    : _coral,
                onTap: onMedicalSelected == null
                    ? null
                    : () => onMedicalSelected!(Map<String, dynamic>.from(item)),
              ),
            ),
          ],
          if (alerts.isNotEmpty) ...[
            const _Label('SOS gần bạn'),
            ...alerts.map(
              (item) => _activityTile(
                icon: Icons.radar_rounded,
                title: '${item['pet']?['name'] ?? 'Một bé'} đang thất lạc',
                subtitle: item['lastSeenAddress'] ?? 'Xem trên bản đồ SOS',
                color: const Color(0xFFE63946),
                onTap: onSosSelected == null
                    ? null
                    : () => onSosSelected!(Map<String, dynamic>.from(item)),
              ),
            ),
          ],
          if (rooms.isNotEmpty) ...[
            const _Label('Tin nhắn'),
            ...rooms.map(
              (room) => _activityTile(
                icon: Icons.chat_bubble_rounded,
                title: room['name'] ?? 'Trò chuyện',
                subtitle:
                    room['lastMessage'] ?? 'Bạn có một cuộc trò chuyện mới',
                color: _orange,
                onTap: onRoomSelected == null
                    ? null
                    : () => onRoomSelected!(Map<String, dynamic>.from(room)),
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
