import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../domain/pet_repository.dart';
import '../core/media_url.dart';

const _pink = Color(0xFFC13584);

String? rescueTagLink(String code) {
  const configured = String.fromEnvironment('WEB_URL');
  final base = configured.isNotEmpty
      ? Uri.tryParse(configured)
      : (kIsWeb ? Uri.base : Uri.parse('https://petie-frontend.onrender.com/'));
  if (base == null || !base.hasScheme || base.host.isEmpty) return null;
  return base
      .replace(queryParameters: {'petTag': code})
      .toString()
      .split('#')
      .first;
}

String _reportTime(Object? value) {
  final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
  if (date == null) return '';
  String two(int number) => number.toString().padLeft(2, '0');
  return '${two(date.hour)}:${two(date.minute)} ${two(date.day)}/${two(date.month)}/${date.year}';
}

class RescueTagOwnerPage extends StatefulWidget {
  const RescueTagOwnerPage({
    super.key,
    required this.repository,
    required this.pet,
    required this.onMessage,
  });
  final PetRepository repository;
  final Json pet;
  final Future<void> Function(String userId, String? name) onMessage;

  @override
  State<RescueTagOwnerPage> createState() => _RescueTagOwnerPageState();
}

class _RescueTagOwnerPageState extends State<RescueTagOwnerPage> {
  late Future<Json> tag;
  late Future<List<Json>> reports;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    final id = widget.pet['id'].toString();
    tag = widget.repository.rescueTag(id);
    reports = widget.repository.rescueTagReports(id);
  }

  Future<void> _change(Future<Json> Function() action) async {
    setState(() => busy = true);
    try {
      await action();
      if (!mounted) return;
      setState(_reload);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_error(e))));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Thẻ QR tìm chủ')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 550),
        child: FutureBuilder<Json>(
          future: tag,
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              if (snapshot.hasError) {
                return Center(child: Text(_error(snapshot.error!)));
              }
              return const Center(child: CircularProgressIndicator());
            }
            final value = snapshot.data!;
            final enabled = value['enabled'] == true;
            final code = value['code']?.toString();
            final link = enabled && code != null ? rescueTagLink(code) : null;
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        const Icon(Icons.pets_rounded, color: _pink, size: 42),
                        const SizedBox(height: 12),
                        Text(
                          widget.pet['name']?.toString() ?? '',
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Người nhặt quét mã để gửi lời nhắn và vị trí cho bạn. Số điện thoại của bạn không hiển thị.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        SwitchListTile.adaptive(
                          value: enabled,
                          onChanged: busy
                              ? null
                              : (v) => _change(
                                  () => widget.repository.setRescueTag(
                                    widget.pet['id'].toString(),
                                    v,
                                  ),
                                ),
                          title: const Text('Bật thẻ tìm chủ'),
                          subtitle: Text(enabled ? 'Đang hoạt động' : 'Đã tắt'),
                        ),
                        if (link != null) ...[
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: QrImageView(
                              data: link,
                              size: 230,
                              version: QrVersions.auto,
                            ),
                          ),
                          const SizedBox(height: 12),
                          SelectableText(
                            link,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: link),
                              );
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Đã sao chép liên kết'),
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.copy_rounded),
                            label: const Text('Sao chép liên kết'),
                          ),
                          TextButton.icon(
                            onPressed: busy
                                ? null
                                : () => _change(
                                    () => widget.repository.rotateRescueTag(
                                      widget.pet['id'].toString(),
                                    ),
                                  ),
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Đổi mã QR cũ'),
                          ),
                        ] else if (enabled) ...[
                          const SizedBox(height: 12),
                          const Text(
                            'Để tạo mã QR trên điện thoại, build ứng dụng với WEB_URL là địa chỉ web công khai của Petie.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Lượt quét gần đây',
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 10),
                FutureBuilder<List<Json>>(
                  future: reports,
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.data!.isEmpty) {
                      return const Text('Chưa có tin nhắn từ thẻ tìm chủ.');
                    }
                    return Column(
                      children: snapshot.data!.map((report) {
                        final lat = report['latitude'] as num?;
                        final lon = report['longitude'] as num?;
                        final reporter = report['reporter'] is Map
                            ? Map<String, dynamic>.from(
                                report['reporter'] as Map,
                              )
                            : null;
                        final reporterId = report['reporterId']?.toString();
                        final canMessage =
                            reporterId != null &&
                            reporterId.isNotEmpty &&
                            reporterId != widget.repository.userId;
                        final avatarUrl = reporter?['avatarUrl']?.toString();
                        return Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundImage:
                                  avatarUrl == null || avatarUrl.isEmpty
                                  ? null
                                  : NetworkImage(publicMediaUrl(avatarUrl)),
                              child: avatarUrl == null || avatarUrl.isEmpty
                                  ? const Icon(
                                      Icons.location_on_outlined,
                                      color: _pink,
                                    )
                                  : null,
                            ),
                            title: Text(
                              (report['note']?.toString().isNotEmpty ?? false)
                                  ? report['note'].toString()
                                  : 'Có người đã gửi vị trí',
                            ),
                            subtitle: Text(
                              [
                                if (reporter?['fullName'] != null)
                                  'Người gửi: ${reporter!['fullName']}',
                                if (reporterId == null || reporterId.isEmpty)
                                  'Người gửi ẩn danh hoặc báo tin cũ',
                                if (reporterId == widget.repository.userId)
                                  'Bạn đã gửi báo tin này',
                                _reportTime(report['createdAt']),
                                if (lat != null && lon != null)
                                  'Vị trí: ${lat.toStringAsFixed(5)}, ${lon.toStringAsFixed(5)}',
                              ].where((line) => line.isNotEmpty).join('\n'),
                            ),
                            trailing: canMessage
                                ? const Icon(
                                    Icons.chat_bubble_outline,
                                    color: _pink,
                                  )
                                : lat != null && lon != null
                                ? const Icon(Icons.copy_rounded)
                                : const Icon(Icons.info_outline_rounded),
                            onTap: canMessage
                                ? () async {
                                    final onMessage = widget.onMessage;
                                    final reporterName = reporter?['fullName']
                                        ?.toString();
                                    Navigator.of(context).pop();
                                    await onMessage(reporterId, reporterName);
                                  }
                                : lat == null || lon == null
                                ? () => ScaffoldMessenger.of(context)
                                      .showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Báo tin này do chính tài khoản đang mở trang gửi. Hãy dùng một tài khoản Petie khác để bắt đầu cuộc trò chuyện.',
                                          ),
                                        ),
                                      )
                                : () async {
                                    await Clipboard.setData(
                                      ClipboardData(text: '$lat,$lon'),
                                    );
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text('Đã sao chép tọa độ'),
                                        ),
                                      );
                                    }
                                  },
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class PublicRescueTagPage extends StatefulWidget {
  const PublicRescueTagPage({
    super.key,
    required this.repository,
    required this.code,
  });

  final PetRepository repository;
  final String code;

  @override
  State<PublicRescueTagPage> createState() => _PublicRescueTagPageState();
}

class _PublicRescueTagPageState extends State<PublicRescueTagPage> {
  late Future<Json> pet;
  final note = TextEditingController();
  Position? position;
  bool sending = false;
  bool sent = false;

  @override
  void initState() {
    super.initState();
    pet = widget.repository.publicRescueTag(widget.code);
  }

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> _location() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError('Hãy bật dịch vụ vị trí');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw StateError('Chưa được cấp quyền vị trí');
      }
      final result = await Geolocator.getCurrentPosition();
      if (mounted) setState(() => position = result);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_error(e))));
      }
    }
  }

  Future<void> _send() async {
    if (note.text.trim().isEmpty && position == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nhập lời nhắn hoặc chia sẻ vị trí')),
      );
      return;
    }
    setState(() => sending = true);
    try {
      await widget.repository.reportRescueTag(widget.code, {
        'note': note.text.trim(),
        if (position != null) 'latitude': position!.latitude,
        if (position != null) 'longitude': position!.longitude,
      });
      if (mounted) setState(() => sent = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_error(e))));
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Petie • Tìm chủ cho bé')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: FutureBuilder<Json>(
          future: pet,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error(snapshot.error!)),
              );
            }
            if (!snapshot.hasData) return const CircularProgressIndicator();
            final data = snapshot.data!;
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        CircleAvatar(
                          radius: 52,
                          backgroundImage:
                              (data['avatarUrl']?.toString().isNotEmpty ??
                                  false)
                              ? NetworkImage(
                                  publicMediaUrl(data['avatarUrl'].toString()),
                                )
                              : null,
                          child: data['avatarUrl'] == null
                              ? const Icon(Icons.pets, size: 44)
                              : null,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          data['name']?.toString() ?? 'Thú cưng',
                          style: Theme.of(context).textTheme.headlineMedium
                              ?.copyWith(fontWeight: FontWeight.w900),
                        ),
                        Text(
                          data['breed']?.toString() ??
                              data['species']?.toString() ??
                              '',
                        ),
                        if (data['isMissing'] == true)
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Chip(label: Text('Bé đang được tìm kiếm')),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                if (sent)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Icon(Icons.favorite, color: _pink, size: 42),
                          SizedBox(height: 10),
                          Text(
                            'Cảm ơn bạn! Chủ của bé đã nhận được tin nhắn.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  )
                else ...[
                  Text(
                    'Giúp bé trở về nhà',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Gửi tình trạng hiện tại hoặc nơi bạn gặp bé. Chủ nuôi sẽ nhận thông báo trong Petie.',
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: note,
                    maxLines: 4,
                    maxLength: 400,
                    decoration: const InputDecoration(
                      hintText: 'Ví dụ: Mình thấy bé ở gần cổng công viên...',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: sending ? null : _location,
                    icon: const Icon(Icons.my_location),
                    label: Text(
                      position == null
                          ? 'Thêm vị trí hiện tại'
                          : 'Đã thêm vị trí hiện tại',
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: sending ? null : _send,
                    child: Text(sending ? 'Đang gửi...' : 'Gửi cho chủ nuôi'),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Vị trí chỉ được gửi khi bạn bấm thêm vị trí. Không cần tài khoản Petie.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    ),
  );
}

String _error(Object error) {
  if (error is DioException && error.response?.statusCode == 404) {
    return 'Thẻ tìm chủ không còn hoạt động.';
  }
  if (error is DioException && error.response?.statusCode == 429) {
    return 'Bạn đã gửi quá nhiều tin. Hãy thử lại sau.';
  }
  if (error is StateError) return error.message;
  return 'Không thể kết nối. Hãy thử lại sau.';
}
