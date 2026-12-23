import '../core/notifications_web.dart'
    if (dart.library.io) '../core/notifications.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:dio/dio.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../core/api_client.dart';
import '../core/media_url.dart';
import '../domain/pet_repository.dart';

class AppRepository implements PetRepository {
  final SharedPreferences prefs;
  final ApiClient api;
  final _events = StreamController<Json>.broadcast();
  final Set<String> _savedIds = {};
  int _lastDemoId = 0;
  io.Socket? socket;
  @override
  final bool demo;
  late Json local;
  AppRepository(this.prefs, {this.demo = true}) : api = ApiClient(prefs) {
    local =
        jsonDecode(prefs.getString('demoData') ?? jsonEncode(_seed)) as Json;
    local.putIfAbsent(
      'profile',
      () => {'fullName': 'Mai Anh', 'avatarUrl': ''},
    );
    local.putIfAbsent(
      'notifications',
      () => jsonDecode(jsonEncode(_seed['notifications'])),
    );
    if (!demo && prefs.getString('token') != null) _connect();
  }
  @override
  String? get userId => demo ? 'me' : prefs.getString('userId');
  @override
  Stream<Json> get events => _events.stream;
  void _connect() {
    socket?.dispose();
    socket = io.io(
      api.dio.options.baseUrl.replaceFirst('/api/v1', ''),
      io.OptionBuilder()
          .setTransports(['websocket'])
          .setAuth({'token': prefs.getString('token')})
          .disableAutoConnect()
          .build(),
    );
    socket!.on('sos_broadcast', (data) => _events.add({'type': 'sos'}));
    socket!.on(
      'new_message',
      (data) => _events.add({'type': 'message', 'data': data}),
    );
    socket!.on(
      'notification_updated',
      (_) => _events.add({'type': 'notification'}),
    );
    socket!.connect();
    Notifications.enablePush(api).catchError((Object e) {
      _events.add({'type': 'notification_error'});
    });
  }

  Future<void> _save() => prefs.setString('demoData', jsonEncode(local));
  String _newDemoId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    _lastDemoId = now > _lastDemoId ? now : _lastDemoId + 1;
    return _lastDemoId.toString();
  }

  String get _savedKey => 'savedPosts:${demo ? 'demo' : userId}';
  String get _medicalReminderKey =>
      'medicalReminderIds:${demo ? 'demo' : userId}';

  Future<void> _tryReminder(Json log) async {
    try {
      await Notifications.remind(log);
    } catch (_) {
      _events.add({'type': 'notification_error'});
    }
  }

  Future<void> _tryCancelReminder(String id) async {
    try {
      await Notifications.cancelReminder(id);
    } catch (_) {
      _events.add({'type': 'notification_error'});
    }
  }

  bool _hasFutureReminder(Json log) {
    final due = DateTime.tryParse(log['nextDueDate']?.toString() ?? '');
    return due != null && due.isAfter(DateTime.now());
  }

  Future<void> _updateMedicalReminder(Json log) async {
    final id = log['id']?.toString();
    if (id == null) return;
    await _tryReminder(log);
    final ids = (prefs.getStringList(_medicalReminderKey) ?? []).toSet();
    if (_hasFutureReminder(log)) {
      ids.add(id);
    } else {
      ids.remove(id);
    }
    await prefs.setStringList(_medicalReminderKey, ids.toList());
  }

  Future<void> _syncMedicalReminders(List<Json> logs) async {
    final old = (prefs.getStringList(_medicalReminderKey) ?? []).toSet();
    final current = <String>{};
    for (final log in logs) {
      final id = log['id']?.toString();
      if (id == null) continue;
      await _tryReminder(log);
      if (_hasFutureReminder(log)) current.add(id);
    }
    for (final id in old.difference(current)) {
      await _tryCancelReminder(id);
    }
    await prefs.setStringList(_medicalReminderKey, current.toList());
  }

  Future<void> _clearMedicalReminders() async {
    for (final id in prefs.getStringList(_medicalReminderKey) ?? []) {
      await _tryCancelReminder(id);
    }
    await prefs.remove(_medicalReminderKey);
  }

  @override
  bool isSaved(String id) => demo
      ? (prefs.getStringList(_savedKey) ?? []).contains(id)
      : _savedIds.contains(id);

  String get _followingKey => 'following:${demo ? 'demo' : userId}';

  @override
  Future<Json> followState(String targetId) async {
    if (!demo) {
      return Json.from((await api.dio.get('/users/$targetId/follow')).data);
    }
    final following = (prefs.getStringList(_followingKey) ?? []).contains(
      targetId,
    );
    return {
      'followerCount': following ? 1 : 0,
      'followingCount': 0,
      'isFollowing': following,
    };
  }

  @override
  Future<Json> setFollowing(String targetId, bool following) async {
    if (!demo) {
      final response = following
          ? await api.dio.put('/users/$targetId/follow')
          : await api.dio.delete('/users/$targetId/follow');
      return Json.from(response.data);
    }
    final ids = (prefs.getStringList(_followingKey) ?? []).toSet();
    if (following) {
      ids.add(targetId);
    } else {
      ids.remove(targetId);
    }
    await prefs.setStringList(_followingKey, ids.toList());
    return followState(targetId);
  }

  @override
  Future<Json> search(String query, {int page = 1}) async {
    if (demo) {
      return {
        'users': [],
        'posts': [],
        'hasMoreUsers': false,
        'hasMorePosts': false,
      };
    }
    return Json.from(
      (await api.dio.get(
        '/search',
        queryParameters: {'q': query, 'page': page, 'limit': 12},
      )).data,
    );
  }

  @override
  Future<List<Json>> suggestedUsers() async {
    if (demo) {
      final seen = <String>{};
      return List<Json>.from(local['posts'] ?? [])
          .map((post) => post['author'])
          .whereType<Map>()
          .map(
            (author) => {
              ...Json.from(author),
              'id': author['id'] ?? 'demo:${author['fullName']}',
            },
          )
          .where(
            (author) =>
                author['id'] != userId && seen.add(author['id'].toString()),
          )
          .take(10)
          .toList();
    }
    return List<Json>.from((await api.dio.get('/users/suggested')).data);
  }

  @override
  Future<Json> publicProfile(String targetId) async {
    if (!demo) {
      final profile = Json.from(
        (await api.dio.get('/users/$targetId/profile')).data,
      );
      final pages = await Future.wait([
        api.dio.get(
          '/users/$targetId/posts',
          queryParameters: {'page': 1, 'limit': 50},
        ),
        api.dio.get(
          '/users/$targetId/pets',
          queryParameters: {'page': 1, 'limit': 50},
        ),
      ]);
      profile['posts'] = List<Json>.from(pages[0].data['items'] ?? []);
      profile['pets'] = List<Json>.from(pages[1].data['items'] ?? []);
      for (final pet in profile['pets'] as List<Json>) {
        final ids = (pet['highlightPostIds'] as List? ?? const [])
            .map((id) => id.toString())
            .toList();
        final highlights = await Future.wait(
          ids.map((id) async {
            try {
              return Json.from((await api.dio.get('/posts/$id')).data);
            } catch (_) {
              return <String, dynamic>{};
            }
          }),
        );
        pet['highlights'] = highlights
            .where((post) => post.isNotEmpty)
            .toList();
      }
      return profile;
    }
    final name = targetId.startsWith('demo:') ? targetId.substring(5) : null;
    final posts = List<Json>.from(local['posts'] ?? [])
        .where(
          (post) =>
              post['isStory'] != true &&
              (post['author']?['id'] == targetId ||
                  (name != null && post['author']?['fullName'] == name)),
        )
        .toList();
    final pets = List<Json>.from(local['pets'] ?? [])
        .where(
          (pet) =>
              pet['ownerId'] == targetId ||
              (name != null && pet['ownerName'] == name),
        )
        .toList();
    for (final pet in pets) {
      final ids = (pet['highlightPostIds'] as List? ?? const []).toSet();
      pet['highlights'] = List<Json>.from(local['posts'] ?? [])
          .where((post) => ids.contains(post['id']))
          .toList();
    }
    return {
      'id': targetId,
      'fullName': name ?? '',
      'posts': posts,
      'pets': pets,
      'postCount': posts.length,
      'petCount': pets.length,
    };
  }

  @override
  Future<void> toggleSaved(String id) async {
    if (!demo) {
      final saved = _savedIds.contains(id);
      if (saved) {
        await api.dio.delete('/posts/$id/save');
        _savedIds.remove(id);
      } else {
        await api.dio.put('/posts/$id/save');
        _savedIds.add(id);
      }
      return;
    }
    final ids = (prefs.getStringList(_savedKey) ?? []).toSet();
    if (!ids.remove(id)) ids.add(id);
    if (!await prefs.setStringList(_savedKey, ids.toList())) {
      throw Exception('Không lưu được bài viết trên thiết bị.');
    }
  }

  @override
  Future<void> repost(String id) async {
    if (!demo) {
      await api.dio.post('/posts/$id/repost');
      return;
    }
    final original = (local['posts'] as List).firstWhere(
      (post) => post['id'] == id,
    );
    (local['posts'] as List).insert(0, {
      'id': _newDemoId(),
      'authorId': 'me',
      'reposterId': 'me',
      'originalPostId': id,
      'originalPost': {
        'id': original['id'],
        'caption': original['caption'],
        'mediaUrls': original['mediaUrls'],
        'author': original['author'],
      },
      'author': {'fullName': 'Bạn'},
      'caption': null,
      'mediaUrls': <String>[],
      'likeCount': 0,
      'commentCount': 0,
      'comments': <Json>[],
      'liked': false,
      'createdAt': DateTime.now().toIso8601String(),
    });
    await _save();
  }

  @override
  Future<Json> load() async {
    if (demo) {
      await _syncMedicalReminders(List<Json>.from(local['medical'] ?? []));
      final data = jsonDecode(jsonEncode(local)) as Json;
      data['hasLocation'] =
          prefs.getDouble('latitude') != null &&
          prefs.getDouble('longitude') != null;
      data['unreadNotificationCount'] = List<Json>.from(
        data['notifications'] ?? [],
      ).where((notification) => notification['readAt'] == null).length;
      data['notifications'] = List<Json>.from(data['notifications'] ?? [])
          .take(50)
          .toList();
      final posts = List<Json>.from(data['posts'] ?? []);
      data['storyPosts'] = posts
          .where((post) => post['isStory'] == true)
          .toList();
      final feedPosts = posts.where((post) => post['isStory'] != true).toList();
      data['posts'] = feedPosts.take(50).toList();
      data['postsTotal'] = feedPosts.length;
      data['postsPage'] = 1;
      final profile = Json.from(data['profile'] as Map);
      profile['followingCount'] =
          (prefs.getStringList(_followingKey) ?? []).length;
      profile['followerCount'] = 0;
      data['profile'] = profile;
      return data;
    }
    if (userId == null) {
      return {
        'pets': [],
        'posts': [],
        'storyPosts': [],
        'postsTotal': 0,
        'postsPage': 1,
        'sos': [],
        'medical': [],
        'rooms': [],
        'notifications': [],
        'unreadNotificationCount': 0,
      };
    }
    final result = await Future.wait([
      api.dio.get('/pets'),
      api.dio.get('/posts?limit=50'),
      api.dio.get('/posts?limit=50&storiesOnly=true'),
      api.dio.get(
        '/sos/nearby',
        queryParameters: {
          'lat': prefs.getDouble('latitude') ?? 10.7769,
          'lng': prefs.getDouble('longitude') ?? 106.7009,
          'radius': 5,
        },
      ),
      api.dio.get('/medical'),
      api.dio.get('/chat/rooms'),
      api.dio.get('/users/me'),
    ]);
    _savedIds.clear();
    try {
      final saved = await api.dio.get('/posts/saved');
      _savedIds.addAll(List<String>.from(saved.data));
    } on DioException catch (error) {
      if (error.response?.statusCode != 404) rethrow;
    }
    List<Json> notifications = [];
    try {
      notifications = List<Json>.from(
        (await api.dio.get('/notifications')).data,
      );
    } on DioException catch (error) {
      if (error.response?.statusCode != 404) rethrow;
    }
    var unreadNotificationCount = notifications
        .where((notification) => notification['readAt'] == null)
        .length;
    try {
      final count = await api.dio.get('/notifications/unread-count');
      unreadNotificationCount = (count.data['count'] as num).toInt();
    } on DioException catch (error) {
      if (error.response?.statusCode != 404) rethrow;
    }
    final profile = Json.from(result[6].data);
    try {
      profile.addAll(await followState(userId!));
    } on DioException catch (error) {
      if (error.response?.statusCode != 404) rethrow;
    }
    await _syncMedicalReminders(List<Json>.from(result[4].data));
    return {
      'centerLat': prefs.getDouble('latitude') ?? 10.7769,
      'centerLng': prefs.getDouble('longitude') ?? 106.7009,
      'hasLocation':
          prefs.getDouble('latitude') != null &&
          prefs.getDouble('longitude') != null,
      'pets': result[0].data,
      'posts': result[1].data['items'],
      'postsTotal': result[1].data['total'],
      'postsPage': 1,
      'storyPosts': result[2].data['items'],
      'sos': result[3].data,
      'medical': result[4].data,
      'rooms': result[5].data,
      'notifications': notifications,
      'unreadNotificationCount': unreadNotificationCount,
      'profile': profile,
    };
  }

  @override
  Future<Json> feedPage(int page, {int limit = 50}) async {
    if (!demo) {
      return Json.from(
        (await api.dio.get(
          '/posts',
          queryParameters: {'page': page, 'limit': limit},
        )).data,
      );
    }
    final posts = List<Json>.from(local['posts'] ?? [])
        .where((post) => post['isStory'] != true)
        .toList();
    final start = (page - 1) * limit;
    final items = start >= posts.length
        ? <Json>[]
        : posts.skip(start).take(limit).toList();
    return {'items': items, 'page': page, 'total': posts.length};
  }

  @override
  Future<Json> mediaFeedPage(int page, {int limit = 20}) async {
    if (!demo) {
      return Json.from(
        (await api.dio.get(
          '/posts',
          queryParameters: {'page': page, 'limit': limit, 'videoOnly': true},
        )).data,
      );
    }
    final posts = List<Json>.from(local['posts'] ?? [])
        .where((post) => post['isStory'] != true)
        .where(
          (post) => (post['mediaUrls'] as List? ?? []).any(
            (url) => isVideoMediaUrl(url.toString()),
          ),
        )
        .toList();
    return {
      'items': posts.skip((page - 1) * limit).take(limit).toList(),
      'page': page,
      'total': posts.length,
    };
  }

  @override
  Future<Json> postDetail(String id) async {
    if (!demo) {
      return Json.from((await api.dio.get('/posts/$id')).data as Map);
    }
    return List<Json>.from(local['posts'] ?? [])
        .firstWhere((post) => post['id'] == id);
  }

  @override
  Future<void> authenticate(String email, String password, String? name) async {
    final response = await api.dio.post(
      '/auth/${name == null ? 'login' : 'register'}',
      data: {'email': email, 'password': password, 'fullName': ?name},
    );
    if (userId != null && userId != response.data['user']['id']) {
      await _clearMedicalReminders();
    }
    await prefs.setString('token', response.data['accessToken']);
    await prefs.setString('refreshToken', response.data['refreshToken']);
    await prefs.setString('userId', response.data['user']['id']);
    _connect();
  }

  @override
  Future<void> logout() async {
    socket?.dispose();
    _savedIds.clear();
    await _clearMedicalReminders();
    await prefs.remove('token');
    await prefs.remove('userId');
    await prefs.remove('refreshToken');
  }

  @override
  Future<void> create(String resource, Json data) async {
    if (!demo) {
      final response = await api.dio.post('/$resource', data: data);
      if (resource.contains('/medical')) {
        await _updateMedicalReminder(Json.from(response.data));
      }
      return;
    }
    final item = <String, dynamic>{
      ...data,
      'id': _newDemoId(),
      'createdAt': DateTime.now().toIso8601String(),
    };
    if (resource.contains('/medical')) await _updateMedicalReminder(item);
    String key = resource;
    if (resource.contains('/medical')) {
      key = 'medical';
      item['petId'] = resource.split('/')[1];
    }
    if (resource.contains('/comments')) {
      final post = (local['posts'] as List).firstWhere(
        (p) => p['id'] == resource.split('/')[1],
      );
      (post['comments'] as List).add({
        ...item,
        'user': {'fullName': 'Bạn'},
      });
      post['commentCount'] = (post['comments'] as List).length;
      await _save();
      return;
    }
    if (key == 'posts') {
      item.addAll({
        'author': {'fullName': 'Bạn'},
        'likeCount': 0,
        'commentCount': 0,
        'comments': [],
        'liked': false,
      });
    }
    if (key == 'sos') {
      item['status'] = 'MISSING';
      item['authorId'] = 'me';
      (local['pets'] as List).firstWhere(
        (p) => p['id'] == data['petId'],
      )['isMissing'] = true;
      item['pet'] = (local['pets'] as List).firstWhere(
        (p) => p['id'] == data['petId'],
      );
      final rescuePostId = _newDemoId();
      item['postId'] = rescuePostId;
      (local['posts'] as List).insert(0, {
        'id': rescuePostId,
        'authorId': 'me',
        'author': {'fullName': 'Bạn'},
        'caption': [
          '🚨 ĐANG TÌM ${item['pet']['name'].toString().toUpperCase()}',
          'Khu vực: ${data['lastSeenAddress']}',
          if ((data['rewardAmount'] as num? ?? 0) > 0)
            'Hậu tạ: ${data['rewardAmount']}đ',
          'Nếu nhìn thấy bé, hãy báo qua mục SOS trên bài viết này.',
        ].join('\n'),
        'mediaUrls': [
          if ((item['pet']['avatarUrl'] ?? '').toString().isNotEmpty)
            item['pet']['avatarUrl'],
        ],
        'taggedPets': [
          {'pet': item['pet']},
        ],
        'sosDetails': {
          'id': item['id'],
          'status': 'MISSING',
          'lastSeenAddress': data['lastSeenAddress'],
          'rewardAmount': data['rewardAmount'] ?? 0,
          'reportedAt': item['reportedAt'] ?? item['createdAt'],
        },
        'likeCount': 0,
        'commentCount': 0,
        'comments': [],
        'liked': false,
      });
    }
    if (key == 'posts') {
      item['taggedPets'] = (data['petIds'] as List? ?? [])
          .map(
            (id) => {
              'pet': (local['pets'] as List).firstWhere((p) => p['id'] == id),
            },
          )
          .toList();
    }
    (local[key] as List).insert(0, item);
    await _save();
  }

  @override
  Future<void> updatePet(String id, Json data) async {
    if (!demo) {
      await api.dio.put('/pets/$id', data: data);
      return;
    }
    (local['pets'] as List).firstWhere((p) => p['id'] == id).addAll(data);
    await _save();
  }

  @override
  Future<List<Json>> storyArchive(String petId) async {
    if (!demo) {
      final pet = Json.from((await api.dio.get('/pets/$petId')).data);
      return List<Json>.from(
        (pet['taggedPosts'] as List? ?? const [])
            .map((tag) => Json.from(tag['post']))
            .where(
              (post) =>
                  post['isStory'] == true &&
                  (post['mediaUrls'] as List? ?? const []).isNotEmpty,
            ),
      );
    }
    return List<Json>.from(local['posts'] ?? [])
        .where(
          (post) =>
              post['isStory'] == true &&
              (post['mediaUrls'] as List? ?? const []).isNotEmpty &&
              (post['taggedPets'] as List? ?? const []).any(
                (tag) => tag['petId'] == petId || tag['pet']?['id'] == petId,
              ),
        )
        .toList();
  }

  Json _demoPet(String id) => Json.from(
    (local['pets'] as List).firstWhere((pet) => pet['id'] == id) as Map,
  );

  @override
  Future<Json> rescueTag(String petId) async {
    if (!demo) {
      return Json.from((await api.dio.get('/pets/$petId/rescue-tag')).data);
    }
    final pet = _demoPet(petId);
    return {
      'enabled': pet['rescueTagEnabled'] == true,
      'code': pet['rescueTagCode'],
    };
  }

  @override
  Future<Json> setRescueTag(String petId, bool enabled) async {
    if (!demo) {
      return Json.from(
        (await api.dio.put(
          '/pets/$petId/rescue-tag',
          data: {'enabled': enabled},
        )).data,
      );
    }
    final pet = (local['pets'] as List).firstWhere(
      (item) => item['id'] == petId,
    );
    pet['rescueTagEnabled'] = enabled;
    pet['rescueTagCode'] ??= _newDemoId().padLeft(24, '0');
    await _save();
    return rescueTag(petId);
  }

  @override
  Future<Json> rotateRescueTag(String petId) async {
    if (!demo) {
      return Json.from(
        (await api.dio.post('/pets/$petId/rescue-tag/rotate')).data,
      );
    }
    final pet = (local['pets'] as List).firstWhere(
      (item) => item['id'] == petId,
    );
    pet['rescueTagEnabled'] = true;
    pet['rescueTagCode'] = _newDemoId().padLeft(24, '0');
    await _save();
    return rescueTag(petId);
  }

  @override
  Future<List<Json>> rescueTagReports(String petId) async {
    if (!demo) {
      return List<Json>.from(
        (await api.dio.get('/pets/$petId/rescue-tag/reports')).data,
      );
    }
    return List<Json>.from((local['rescueTagReports'] as Map?)?[petId] ?? []);
  }

  @override
  Future<Json> publicRescueTag(String code) async {
    if (!demo) {
      return Json.from((await api.dio.get('/rescue-tags/$code')).data);
    }
    final matches = (local['pets'] as List).where(
      (pet) => pet['rescueTagCode'] == code && pet['rescueTagEnabled'] == true,
    );
    if (matches.isEmpty) throw StateError('Thẻ tìm chủ không còn hoạt động');
    final pet = matches.first;
    return {
      'name': pet['name'],
      'species': pet['species'],
      'breed': pet['breed'],
      'avatarUrl': pet['avatarUrl'],
      'isMissing': pet['isMissing'] == true,
    };
  }

  @override
  Future<void> reportRescueTag(String code, Json data) async {
    if (!demo) {
      await api.dio.post('/rescue-tags/$code/reports', data: data);
      return;
    }
    await publicRescueTag(code);
    final pet = (local['pets'] as List).firstWhere(
      (item) => item['rescueTagCode'] == code,
    );
    final reportsByPet =
        local.putIfAbsent('rescueTagReports', () => <String, dynamic>{}) as Map;
    final reports = reportsByPet.putIfAbsent(pet['id'], () => <Json>[]) as List;
    reports.insert(0, {
      'id': _newDemoId(),
      'petId': pet['id'],
      'createdAt': DateTime.now().toIso8601String(),
      ...data,
    });
    (local['notifications'] as List).insert(0, {
      'id': _newDemoId(),
      'kind': 'PET_TAG_REPORT',
      'title': 'Có người đã quét thẻ của ${pet['name']}',
      'body': data['note'] ?? 'Có vị trí mới từ thẻ tìm chủ',
      'referenceId': pet['id'],
      'createdAt': DateTime.now().toIso8601String(),
      'isRead': false,
    });
    await _save();
    _events.add({'type': 'notification'});
  }

  @override
  Future<void> updateMedical(String id, Json data) async {
    if (!demo) {
      final response = await api.dio.patch('/medical/$id', data: data);
      await _updateMedicalReminder(Json.from(response.data));
      return;
    }
    final log = (local['medical'] as List).firstWhere((log) => log['id'] == id);
    log.addAll(data);
    await _updateMedicalReminder(Json.from(log));
    await _save();
  }

  @override
  Future<void> deleteMedical(String id) async {
    if (!demo) {
      await api.dio.delete('/medical/$id');
      await _tryCancelReminder(id);
      final ids = (prefs.getStringList(_medicalReminderKey) ?? []).toSet()
        ..remove(id);
      await prefs.setStringList(_medicalReminderKey, ids.toList());
      return;
    }
    (local['medical'] as List).removeWhere((log) => log['id'] == id);
    await _tryCancelReminder(id);
    final ids = (prefs.getStringList(_medicalReminderKey) ?? []).toSet()
      ..remove(id);
    await prefs.setStringList(_medicalReminderKey, ids.toList());
    await _save();
  }

  @override
  Future<void> updateProfile(Json data) async {
    if (!demo) {
      await api.dio.patch('/users/me', data: data);
      return;
    }
    local['profile'] = {...Json.from(local['profile'] as Map), ...data};
    await _save();
  }

  @override
  Future<void> updatePost(String id, Json data) async {
    if (!demo) {
      await api.dio.patch('/posts/$id', data: data);
      return;
    }
    (local['posts'] as List)
        .firstWhere((post) => post['id'] == id)
        .addAll(data);
    await _save();
  }

  @override
  Future<void> deletePost(String id) async {
    if (!demo) {
      await api.dio.delete('/posts/$id');
      return;
    }
    (local['posts'] as List).removeWhere((post) => post['id'] == id);
    await _save();
  }

  @override
  Future<String> uploadImage(List<int> bytes, String extension) async {
    if (bytes.length > 4 * 1024 * 1024) throw Exception('Ảnh cần nhỏ hơn 4 MB');
    if (demo) return 'data:image/$extension;base64,${base64Encode(bytes)}';
    final result = await api.dio.post(
      '/media',
      data: {'content': base64Encode(bytes), 'extension': extension},
    );
    return result.data['url'] as String;
  }

  @override
  Future<String> uploadMedicalAttachment(
    List<int> bytes,
    String extension,
  ) async {
    if (bytes.length > 4 * 1024 * 1024) throw Exception('Ảnh cần nhỏ hơn 4 MB');
    if (demo) return 'data:image/$extension;base64,${base64Encode(bytes)}';
    final result = await api.dio.post(
      '/media/private',
      data: {'content': base64Encode(bytes), 'extension': extension},
    );
    return result.data['url'] as String;
  }

  @override
  Future<Uint8List> readMedicalAttachment(String url) async {
    if (url.startsWith('data:image/')) {
      return base64Decode(url.split(',').last);
    }
    final uri = Uri.parse(url);
    final match = RegExp(
      r'^/api/v1/media/private/([0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\.(?:jpg|png|webp))$',
    ).firstMatch(uri.path);
    if (match == null || uri.hasQuery || uri.hasFragment) {
      throw const FormatException('Đường dẫn ảnh y tế không hợp lệ');
    }
    final response = await api.dio.get<List<int>>(
      '/media/private/${match.group(1)}',
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(response.data!);
  }

  @override
  Future<String> uploadVideo(List<int> bytes) async {
    if (bytes.length > 25 * 1024 * 1024) {
      throw Exception('Video MP4 cần nhỏ hơn 25 MB');
    }
    if (demo) return 'data:video/mp4;base64,${base64Encode(bytes)}';
    final result = await api.dio.post(
      '/media',
      data: {'content': base64Encode(bytes), 'extension': 'mp4'},
    );
    return result.data['url'] as String;
  }

  @override
  Future<void> updateLocation(double latitude, double longitude) async {
    await prefs.setDouble('latitude', latitude);
    await prefs.setDouble('longitude', longitude);
    if (!demo) {
      await api.dio.put(
        '/users/location',
        data: {'latitude': latitude, 'longitude': longitude},
      );
    }
  }

  @override
  Future<void> like(String id) async {
    if (!demo) {
      await api.dio.post('/posts/$id/like');
      return;
    }
    final p = (local['posts'] as List).firstWhere((p) => p['id'] == id);
    p['liked'] = !(p['liked'] == true);
    p['likeCount'] += p['liked'] == true ? 1 : -1;
    await _save();
  }

  @override
  Future<Json> addComment(
    String postId,
    String content, {
    String? parentId,
  }) async {
    final data = <String, dynamic>{'content': content};
    if (parentId != null) data['parentId'] = parentId;
    if (!demo) {
      final response = await api.dio.post(
        '/posts/$postId/comments',
        data: data,
      );
      return Json.from(response.data as Map);
    }
    if (parentId != null) {
      final post = (local['posts'] as List).firstWhere(
        (p) => p['id'] == postId,
      );
      if (!(post['comments'] as List).any(
        (comment) => comment['id'] == parentId,
      )) {
        throw Exception('Không tìm thấy bình luận được trả lời');
      }
    }
    await create('posts/$postId/comments', data);
    final post = (local['posts'] as List).firstWhere((p) => p['id'] == postId);
    return Json.from((post['comments'] as List).last as Map);
  }

  @override
  Future<Json> comments(String postId, {String? cursor, int limit = 30}) async {
    if (!demo) {
      final response = await api.dio.get(
        '/posts/$postId/comments',
        queryParameters: {'limit': limit, 'cursor': ?cursor},
      );
      return Json.from(response.data as Map);
    }
    final post = (local['posts'] as List).firstWhere((p) => p['id'] == postId);
    final all = List<Json>.from(post['comments'] as List).reversed.toList();
    final start = cursor == null
        ? 0
        : all.indexWhere((comment) => comment['id'] == cursor) + 1;
    if (cursor != null && start == 0) {
      throw StateError('Con trỏ bình luận không hợp lệ');
    }
    final end = start + limit < all.length ? start + limit : all.length;
    final items = all.sublist(start, end);
    return {
      'items': items,
      'nextCursor': end < all.length ? items.last['id'] : null,
    };
  }

  @override
  Future<Json> toggleCommentLike(String postId, String commentId) async {
    if (!demo) {
      final response = await api.dio.post(
        '/posts/$postId/comments/$commentId/like',
      );
      return Json.from(response.data as Map);
    }
    final post = (local['posts'] as List).firstWhere((p) => p['id'] == postId);
    final comment = (post['comments'] as List).firstWhere(
      (item) => item['id'] == commentId,
    );
    final liked = comment['likedByMe'] != true;
    comment['likedByMe'] = liked;
    comment['likeCount'] =
        (comment['likeCount'] as num? ?? 0).toInt() + (liked ? 1 : -1);
    await _save();
    return {'liked': liked, 'likeCount': comment['likeCount']};
  }

  @override
  Future<void> resolve(String id) async {
    if (!demo) {
      await api.dio.patch('/sos/$id/resolve', data: {'status': 'FOUND'});
      return;
    }
    (local['sos'] as List).firstWhere((s) => s['id'] == id)['status'] = 'FOUND';
    await _save();
  }

  @override
  Future<void> reportSighting(String sosId, Json data) async {
    if (!demo) {
      await api.dio.post('/sos/$sosId/sightings', data: data);
      return;
    }
    final alert = (local['sos'] as List).firstWhere(
      (item) => item['id'] == sosId,
    );
    if (alert['status'] != 'MISSING' || alert['authorId'] == userId) {
      throw Exception('Không thể báo đã thấy cho SOS này');
    }
    final sightings =
        local.putIfAbsent('sightings', () => <String, dynamic>{}) as Map;
    final reports = sightings.putIfAbsent(sosId, () => <Json>[]) as List;
    reports.add({
      ...data,
      'id': _newDemoId(),
      'reporterId': userId,
      'createdAt': DateTime.now().toIso8601String(),
      'reporter': {'fullName': 'Bạn'},
    });
    await _save();
  }

  @override
  Future<List<Json>> sightings(String sosId) async {
    if (!demo) {
      return List<Json>.from((await api.dio.get('/sos/$sosId/sightings')).data);
    }
    return List<Json>.from((local['sightings'] as Map?)?[sosId] ?? []);
  }

  @override
  Future<Json?> sosDetail(String sosId) async {
    if (!demo) {
      try {
        return Json.from((await api.dio.get('/sos/$sosId')).data);
      } on DioException catch (error) {
        if (error.response?.statusCode == 404) return null;
        rethrow;
      }
    }
    for (final alert in List<Json>.from(local['sos'] ?? [])) {
      if (alert['id'] == sosId && alert['authorId'] == userId) return alert;
    }
    return null;
  }

  @override
  Future<List<Json>> messages(String roomId) async {
    if (!demo) {
      socket?.emit('join_room', roomId);
      return List<Json>.from(
        (await api.dio.get('/chat/rooms/$roomId/messages')).data,
      );
    }
    return List<Json>.from(local['messages'][roomId] ?? []);
  }

  @override
  Future<Json> messagePage(
    String roomId, {
    String? cursor,
    int limit = 50,
  }) async {
    if (!demo) {
      socket?.emit('join_room', roomId);
      final response = await api.dio.get(
        '/chat/rooms/$roomId/messages/page',
        queryParameters: {'limit': limit, 'cursor': ?cursor},
      );
      return Json.from(response.data as Map);
    }
    final source = List<Json>.from(local['messages'][roomId] ?? []);
    final all = [
      for (var i = source.length - 1; i >= 0; i--)
        {...source[i], 'id': source[i]['id'] ?? 'demo-$roomId-$i'},
    ];
    final start = cursor == null
        ? 0
        : all.indexWhere((message) => message['id'] == cursor) + 1;
    if (cursor != null && start == 0) {
      throw StateError('Con trỏ tin nhắn không hợp lệ');
    }
    final end = start + limit < all.length ? start + limit : all.length;
    final items = all.sublist(start, end);
    return {
      'items': items,
      'nextCursor': end < all.length ? items.last['id'] : null,
    };
  }

  @override
  Future<Json> startChat(String otherId) async {
    if (!demo) {
      return Json.from(
        (await api.dio.post('/chat/rooms', data: {'userId': otherId})).data,
      );
    }
    return {'id': 'r1', 'name': 'Cộng đồng cứu hộ'};
  }

  @override
  Future<void> markRoomRead(String roomId) async {
    if (!demo) {
      await api.dio.put('/chat/rooms/$roomId/read');
      return;
    }
    for (final room in List<Json>.from(local['rooms'] ?? [])) {
      if (room['id'] == roomId) room['unreadCount'] = 0;
    }
    await _save();
  }

  @override
  Future<void> markNotificationRead(String id) async {
    if (!demo) {
      await api.dio.put('/notifications/$id/read');
      return;
    }
    for (final notification in List<Json>.from(local['notifications'] ?? [])) {
      if (notification['id'] == id) {
        notification['readAt'] = DateTime.now().toIso8601String();
      }
    }
    await _save();
  }

  @override
  Future<Json> notificationPage({String? cursor, int limit = 50}) async {
    if (!demo) {
      final response = await api.dio.get(
        '/notifications/page',
        queryParameters: {'limit': limit, 'cursor': ?cursor},
      );
      return Json.from(response.data as Map);
    }
    final all = List<Json>.from(local['notifications'] ?? []);
    final start = cursor == null
        ? 0
        : all.indexWhere((notification) => notification['id'] == cursor) + 1;
    if (cursor != null && start == 0) {
      throw StateError('Con trỏ thông báo không hợp lệ');
    }
    final end = start + limit < all.length ? start + limit : all.length;
    final items = all.sublist(start, end);
    return {
      'items': items,
      'nextCursor': end < all.length ? items.last['id'] : null,
    };
  }

  @override
  Future<void> sendMessage(
    String roomId,
    String content, {
    String? mediaUrl,
    String? postId,
  }) async {
    if (!demo) {
      final data = <String, String>{'content': content};
      if (mediaUrl != null) data['mediaUrl'] = mediaUrl;
      if (postId != null) data['postId'] = postId;
      await api.dio.post('/chat/rooms/$roomId/messages', data: data);
      return;
    }
    local['messages'].putIfAbsent(roomId, () => []);
    final message = <String, dynamic>{
      'id': _newDemoId(),
      'content': content,
      'senderId': 'me',
      'createdAt': DateTime.now().toIso8601String(),
    };
    if (mediaUrl != null) message['mediaUrl'] = mediaUrl;
    if (postId != null) {
      message['postId'] = postId;
      message['post'] = await postDetail(postId);
    }
    (local['messages'][roomId] as List).add(message);
    await _save();
    _events.add({'type': 'message'});
  }
}

final Json _seed = {
  'pets': [
    {
      'id': 'milo',
      'name': 'Milo',
      'ownerName': 'Mai Anh',
      'species': 'DOG',
      'breed': 'Golden Retriever',
      'gender': 'MALE',
      'weightKg': 12.5,
      'bio': 'Thích đi dạo và những cái ôm 🐾',
      'avatarUrl':
          'https://images.unsplash.com/photo-1552053831-71594a27632d?w=800',
    },
    {
      'id': 'luna',
      'name': 'Luna',
      'ownerName': 'Nhà của Luna',
      'species': 'CAT',
      'breed': 'Mèo Anh lông ngắn',
      'gender': 'FEMALE',
      'weightKg': 3.8,
      'bio': 'Ngủ một chút, đáng yêu cả ngày.',
      'avatarUrl':
          'https://images.unsplash.com/photo-1573865526739-10659fec78a5?w=800',
    },
  ],
  'posts': [
    {
      'id': 'p1',
      'author': {'fullName': 'Mai Anh & Milo'},
      'caption': 'Một chiếc nắng và một chiếc cún hạnh phúc ☀️\nCuối tuần của mọi người thế nào?',
      'mediaUrls': [
        'https://images.unsplash.com/photo-1552053831-71594a27632d?w=1000',
      ],
      'likeCount': 128,
      'commentCount': 0,
      'comments': [],
      'liked': false,
      'species': 'DOG',
    },
    {
      'id': 'p2',
      'author': {'fullName': 'Nhà của Luna'},
      'caption': 'Trưởng phòng giám sát giấc ngủ đã vào ca 💤',
      'mediaUrls': [
        'https://images.unsplash.com/photo-1573865526739-10659fec78a5?w=1000',
      ],
      'likeCount': 86,
      'commentCount': 0,
      'comments': [],
      'liked': false,
      'species': 'CAT',
    },
  ],
  'sos': [
    {
      'id': 's1',
      'authorId': 'neighbor',
      'petId': 'bong',
      'pet': {'name': 'Bông', 'breed': 'Mèo tam thể', 'species': 'CAT'},
      'lastSeenAddress': 'Công viên Lê Văn Tám, Quận 1',
      'lostLatitude': 10.787,
      'lostLongitude': 106.695,
      'status': 'MISSING',
      'rewardAmount': 500000,
      'contactPhone': '',
      'reportedAt': '2026-10-20T07:00:00Z',
    },
  ],
  'medical': [
    {
      'id': 'v1',
      'petId': 'milo',
      'logType': 'VACCINATION',
      'title': 'Vaccine tổng hợp 7 bệnh',
      'clinicName': 'PetCare Sài Gòn',
      'performedAt': '2026-09-10',
      'nextDueDate': '2026-11-10',
      'notes': 'Sức khỏe tốt sau tiêm.',
    },
  ],
  'rooms': [
    {
      'id': 'r1',
      'name': 'Cộng đồng cứu hộ',
      'lastMessage': 'Cùng giúp các bé về nhà nhé!',
    },
  ],
  'notifications': [
    {
      'id': 'demo-message-1',
      'kind': 'CHAT_MESSAGE',
      'title': 'Bạn có tin nhắn mới',
      'body': 'Cùng giúp các bé về nhà nhé!',
      'referenceId': 'r1',
      'readAt': null,
    },
  ],
  'messages': {
    'r1': [
      {
        'content': 'Chào bạn! Bạn có thông tin về bé Bông không?',
        'senderId': 'neighbor',
      },
    ],
  },
};
