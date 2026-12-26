import 'package:flutter/material.dart';

import 'dart:typed_data';
import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:petie/main.dart';
import 'package:petie/data/app_repository.dart';
import 'package:petie/domain/pet_repository.dart';
import 'package:petie/presentation/widgets/sos_map.dart';
import 'package:petie/presentation/explore_page.dart';
import 'package:petie/presentation/activity_page.dart';
import 'package:petie/presentation/home_page.dart';
import 'package:petie/presentation/profile_page.dart';
import 'package:petie/presentation/new_chat_page.dart';
import 'package:petie/presentation/app_bloc.dart';
import 'package:latlong2/latlong.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('pet story is available for tagged media for exactly 24 hours', () {
    final now = DateTime(2026, 12, 22, 13);
    Json postAt(DateTime createdAt) => {
      'isStory': true,
      'createdAt': createdAt.toIso8601String(),
      'taggedPets': [
        {'petId': 'milo'},
      ],
      'mediaUrls': ['https://media.example/milo.jpg'],
    };
    expect(
      isPetStoryActive(
        postAt(now.subtract(const Duration(hours: 23))),
        'milo',
        now,
      ),
      isTrue,
    );
    expect(
      isPetStoryActive(
        postAt(now.subtract(const Duration(hours: 24))),
        'milo',
        now,
      ),
      isFalse,
    );
    expect(
      isPetStoryActive(
        postAt(now.subtract(const Duration(minutes: 4))),
        'luna',
        now,
      ),
      isFalse,
    );
    expect(
      isPetStoryActive({...postAt(now), 'isStory': false}, 'milo', now),
      isFalse,
    );
  });
  test('demo story is available in stories and archive, not in feed', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    final petId = repo.local['pets'][0]['id'].toString();
    await repo.create('posts', {
      'caption': 'Một ngày của bé',
      'mediaUrls': ['https://example.com/story.jpg'],
      'petIds': [petId],
      'isStory': true,
    });
    final data = await repo.load();
    expect((data['storyPosts'] as List).length, 1);
    expect(
      (data['posts'] as List).any((post) => post['isStory'] == true),
      isFalse,
    );
    expect((await repo.storyArchive(petId)).length, 1);
  });
  test('demo public profile includes its pets and public details', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    final profile = await repo.publicProfile('demo:Mai Anh');
    expect(profile['petCount'], 1);
    expect((profile['pets'] as List).single, containsPair('name', 'Milo'));
    expect(
      (profile['pets'] as List).single,
      containsPair('breed', 'Golden Retriever'),
    );
  });
  test(
    'an older pet story can be highlighted and shown on its public profile',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = AppRepository(prefs);
      repo.local['posts'] = [
        {
          'id': 'old-story',
          'isStory': true,
          'caption': 'Milo ở công viên',
          'mediaUrls': ['https://petie.example/milo.jpg'],
          'taggedPets': [
            {'petId': 'milo'},
          ],
        },
      ];
      expect((await repo.storyArchive('milo')).single['id'], 'old-story');
      await repo.updatePet('milo', {
        'highlightPostIds': ['old-story'],
      });
      final profile = await AppRepository(prefs).publicProfile('demo:Mai Anh');
      final pet = (profile['pets'] as List).single;
      expect((pet['highlights'] as List).single['id'], 'old-story');
    },
  );
  testWidgets('profile shows highlighted pet stories and opens them', (
    tester,
  ) async {
    Map<String, dynamic>? openedPet;
    final pet = <String, dynamic>{
      'id': 'milo',
      'name': 'Milo',
      'highlightPostIds': ['story-1'],
    };
    await tester.pumpWidget(
      MaterialApp(
        home: ProfilePage(
          state: AppState(
            data: {
              'profile': {'id': 'owner', 'fullName': 'Mai Anh'},
              'pets': [pet],
              'posts': <Map<String, dynamic>>[],
            },
          ),
          onCreatePost: () {},
          onEditProfile: () {},
          onChangeAvatar: () {},
          onRefresh: () {},
          onPostSelected: (_) {},
          onAddPet: () {},
          onOpenPets: () {},
          onOpenSos: () {},
          onOpenHealth: () {},
          onOpenPetHighlights: (value) => openedPet = value,
        ),
      ),
    );
    await tester.ensureVisible(find.text('Tin nổi bật'));
    expect(find.text('Tin nổi bật'), findsOneWidget);
    await tester.tap(find.text('Milo').last);
    expect(openedPet?['id'], 'milo');
  });
  testWidgets('posting closes composer cleanly before refreshing feed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(PetieApp(prefs: prefs, demoMode: true));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Tạo bài viết'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextFormField).first, 'Bé đi dạo');
    await tester.tap(find.text('Chia sẻ').last);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    expect(find.text('Bé đi dạo'), findsOneWidget);
  });
  testWidgets('closing a story waits for its route before teardown', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    repo.local['posts'] = [
      {
        'id': 'story-test',
        'isStory': true,
        'createdAt': DateTime.now().toIso8601String(),
        'mediaUrls': ['https://example.com/milo.jpg'],
        'taggedPets': [
          {'petId': 'milo'},
        ],
      },
    ];
    await prefs.setString('demoData', jsonEncode(repo.local));
    await tester.pumpWidget(PetieApp(prefs: prefs, demoMode: true));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Milo').first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Đóng tin'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });
  test('video viewer only uses video media from a mixed post', () {
    expect(
      videoUrlsForPost({
        'mediaUrls': [
          'https://media.example/cover.jpg',
          'https://media.example/clip.MP4?token=one',
          'https://media.example/second.mp4',
        ],
      }),
      [
        'https://media.example/clip.MP4?token=one',
        'https://media.example/second.mp4',
      ],
    );
  });
  testWidgets('new message shows suggested recipients', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repository = AppRepository(prefs);
    repository.local['posts'] = [
      {
        'id': 'p1',
        'author': {'id': 'friend-1', 'fullName': 'Mai Anh'},
      },
    ];
    await tester.pumpWidget(
      MaterialApp(home: NewChatPage(repository: repository)),
    );
    await tester.pump();
    expect(find.text('Tin nhắn mới'), findsOneWidget);
    expect(find.text('Mai Anh'), findsOneWidget);
  });
  testWidgets('explore finds an account and opens its posts', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final post = {
      'id': 'p1',
      'author': {'id': 'u1', 'fullName': 'Mai Anh'},
      'caption': 'Milo',
      'mediaUrls': <String>[],
      'likeCount': 3,
    };
    await tester.pumpWidget(
      MaterialApp(
        home: ExplorePage(
          repository: AppRepository(prefs),
          state: AppState(
            data: {
              'posts': [post],
              'pets': <Map>[],
            },
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Mai');
    await tester.pump();
    expect(find.text('Tài khoản'), findsOneWidget);
    await tester.tap(find.text('Mai Anh'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('1 bài viết'), findsWidgets);
    final followButton = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text('Theo dõi'),
    );
    expect(followButton, findsOneWidget);
    await tester.tap(followButton);
    await tester.pumpAndSettle();
    expect(find.text('Đang theo dõi'), findsOneWidget);
    expect((await AppRepository(prefs).followState('u1'))['isFollowing'], true);
  });
  testWidgets('server search finds an account outside the loaded feed', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'userId': 'viewer'});
    final prefs = await SharedPreferences.getInstance();
    final repository = AppRepository(prefs, demo: false);
    final adapter = _SearchAdapter();
    repository.api.dio.httpClientAdapter = adapter;
    await tester.pumpWidget(
      MaterialApp(
        home: ExplorePage(
          state: const AppState(data: {'posts': [], 'pets': []}),
          repository: repository,
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Luna');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('Luna Cloud'), findsOneWidget);
    expect(adapter.queries, ['Luna']);
    await tester.tap(find.text('Luna Cloud'));
    await tester.pumpAndSettle();
    expect(find.text('4 bài viết'), findsOneWidget);
    expect(find.text('Theo dõi'), findsOneWidget);
  });
  testWidgets('CARTO map opens a lost pet from its marker', (tester) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 280,
            child: SosMap(
              center: const LatLng(10.7769, 106.7009),
              markers: [
                SosMapMarker(
                  id: 'lost-pet',
                  label: 'Milo đang thất lạc',
                  point: const LatLng(10.7769, 106.7009),
                  onTap: () => opened = true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
    expect(find.text('© CARTO'), findsOneWidget);
    await tester.tap(find.byTooltip('Milo đang thất lạc'));
    expect(opened, isTrue);
    await tester.pumpWidget(const SizedBox());
  });
  test('demo mutations survive repository recreation', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    await repo.like('p1');
    await repo.create('pets', {
      'name': 'Test',
      'species': 'CAT',
      'breed': 'Test',
      'gender': 'FEMALE',
    });
    await repo.sendMessage('r1', 'Xin chào');
    final avatarUrl = await repo.uploadImage([137, 80, 78, 71], 'png');
    await repo.updateProfile({'avatarUrl': avatarUrl});
    final restored = AppRepository(prefs);
    final data = await restored.load();
    expect(data['posts'][0]['liked'], true);
    expect(data['posts'][0]['likeCount'], 129);
    expect(data['pets'][0]['name'], 'Test');
    expect((await restored.messages('r1')).last['content'], 'Xin chào');
    expect(data['profile']['avatarUrl'], avatarUrl);
  });
  test('medical attachment uses authenticated private media routes', () async {
    SharedPreferences.setMockInitialValues({'token': 'test-token'});
    final prefs = await SharedPreferences.getInstance();
    final repository = AppRepository(prefs, demo: false);
    final adapter = _MedicalAdapter();
    repository.api.dio.httpClientAdapter = adapter;
    final url = await repository.uploadMedicalAttachment([
      255,
      216,
      255,
      0,
    ], 'jpeg');
    expect(url, contains('/api/v1/media/private/'));
    expect(await repository.readMedicalAttachment(url), [255, 216, 255, 0]);
    expect(adapter.requests, [
      'POST /api/v1/media/private',
      'GET /api/v1/media/private/12345678-1234-4123-8123-123456789abc.jpg',
    ]);
    expect(adapter.authHeaders, ['Bearer test-token', 'Bearer test-token']);
    expect(
      () => repository.readMedicalAttachment(
        'https://other.invalid/medical/photo.jpg',
      ),
      throwsFormatException,
    );
  });
  test('demo medical image can be read without an HTTP request', () async {
    SharedPreferences.setMockInitialValues({});
    final repository = AppRepository(await SharedPreferences.getInstance());
    final url = await repository.uploadMedicalAttachment([
      255,
      216,
      255,
      0,
    ], 'jpeg');
    expect(await repository.readMedicalAttachment(url), [255, 216, 255, 0]);
  });
  test('saved posts persist and are isolated from production', () async {
    SharedPreferences.setMockInitialValues({});
    final savedPrefs = await SharedPreferences.getInstance();
    final savedRepo = AppRepository(savedPrefs);
    await savedRepo.toggleSaved('p1');
    expect(AppRepository(savedPrefs).isSaved('p1'), true);
    expect(AppRepository(savedPrefs, demo: false).isSaved('p1'), false);
    await savedRepo.toggleSaved('p1');
    expect(AppRepository(savedPrefs).isSaved('p1'), false);
  });
  test(
    'production saved posts use the API rather than device storage',
    () async {
      SharedPreferences.setMockInitialValues({'userId': 'user-1'});
      final prefs = await SharedPreferences.getInstance();
      final requests = <String>[];
      final repository = AppRepository(prefs, demo: false);
      repository.api.dio.httpClientAdapter = _RecordingAdapter(requests);
      await repository.toggleSaved('post-1');
      expect(repository.isSaved('post-1'), true);
      await repository.toggleSaved('post-1');
      expect(repository.isSaved('post-1'), false);
      expect(requests, [
        'PUT /api/v1/posts/post-1/save',
        'DELETE /api/v1/posts/post-1/save',
      ]);
      expect(prefs.getStringList('savedPosts:user-1'), isNull);
    },
  );
  test('opening a demo chat clears and persists its unread count', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    (repo.local['rooms'] as List).first['unreadCount'] = 3;
    await repo.markRoomRead('r1');
    final restored = AppRepository(prefs);
    expect((await restored.load())['rooms'][0]['unreadCount'], 0);
  });
  test('shared post in demo chat keeps a tappable post reference', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    await repo.sendMessage('r1', '', postId: 'p1');
    final page = await AppRepository(prefs).messagePage('r1');
    final shared = (page['items'] as List).first;
    expect(shared['postId'], 'p1');
    expect(shared['post']['id'], 'p1');
  });
  test('chat history pages keep the newest message first', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    await repo.sendMessage('r1', 'Tin 1');
    await repo.sendMessage('r1', 'Tin 2');
    final first = await repo.messagePage('r1', limit: 2);
    expect((first['items'] as List).map((item) => item['content']), [
      'Tin 2',
      'Tin 1',
    ]);
    final older = await repo.messagePage(
      'r1',
      limit: 2,
      cursor: first['nextCursor'] as String,
    );
    expect((older['items'] as List).single['senderId'], 'neighbor');
    expect(older['nextCursor'], isNull);
  });
  test('production chat history forwards the cursor to the API', () async {
    SharedPreferences.setMockInitialValues({'userId': 'user-1'});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs, demo: false);
    Uri? requestedUri;
    repo.api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requestedUri = options.uri;
          handler.next(options);
        },
      ),
    );
    repo.api.dio.httpClientAdapter = _RecordingAdapter(
      [],
      response: '{"items":[{"id":"message-2"}],"nextCursor":null}',
    );
    final page = await repo.messagePage(
      'room-1',
      cursor: 'message-3',
      limit: 5,
    );
    expect((page['items'] as List).single['id'], 'message-2');
    expect(requestedUri?.path, '/api/v1/chat/rooms/room-1/messages/page');
    expect(requestedUri?.queryParameters, {
      'limit': '5',
      'cursor': 'message-3',
    });
  });
  test('starting a chat returns the room to open immediately', () async {
    SharedPreferences.setMockInitialValues({'userId': 'user-1'});
    final prefs = await SharedPreferences.getInstance();
    final requests = <String>[];
    final repo = AppRepository(prefs, demo: false);
    repo.api.dio.httpClientAdapter = _RecordingAdapter(
      requests,
      response: '{"id":"room-1"}',
    );
    expect((await repo.startChat('reporter-1'))['id'], 'room-1');
    expect(requests, ['POST /api/v1/chat/rooms']);
    expect((await AppRepository(prefs).startChat('reporter-1'))['id'], 'r1');
  });
  test('reading a demo notification persists across launches', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    expect((await repo.load())['notifications'][0]['readAt'], isNull);
    await repo.markNotificationRead('demo-message-1');
    expect(
      (await AppRepository(prefs).load())['notifications'][0]['readAt'],
      isNotNull,
    );
  });
  test('demo unread count includes the entire notification history', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    repo.local['notifications'] = [
      for (var index = 0; index < 60; index++)
        {'id': 'notification-$index', 'readAt': index < 55 ? null : 'read'},
    ];
    final loaded = await repo.load();
    expect(loaded['unreadNotificationCount'], 55);
    expect((loaded['notifications'] as List).length, 50);
  });
  test('production unread count comes from all server notifications', () async {
    SharedPreferences.setMockInitialValues({'userId': 'user-1'});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs, demo: false);
    Uri? storiesUri;
    repo.api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.uri.queryParameters['storiesOnly'] == 'true') {
            storiesUri = options.uri;
          }
          handler.next(options);
        },
      ),
    );
    repo.api.dio.httpClientAdapter = _InboxCountAdapter();
    final data = await repo.load();
    expect((data['notifications'] as List).length, 50);
    expect(data['unreadNotificationCount'], 75);
    expect(storiesUri?.queryParameters, {'limit': '50', 'storiesOnly': 'true'});
  });
  test('demo notification pages do not repeat older entries', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    final original = List<Map<String, dynamic>>.from(
      repo.local['notifications'],
    );
    repo.local['notifications'] = [
      for (var index = 0; index < 55; index++)
        {'id': 'notification-$index', 'title': 'Tin $index'},
      ...original,
    ];
    final first = await repo.notificationPage(limit: 50);
    expect((first['items'] as List).length, 50);
    final second = await repo.notificationPage(
      cursor: first['nextCursor'] as String,
      limit: 50,
    );
    expect((second['items'] as List).first['id'], 'notification-50');
    expect(second['nextCursor'], isNull);
  });
  test('production notification pages forward the cursor', () async {
    SharedPreferences.setMockInitialValues({'userId': 'user-1'});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs, demo: false);
    Uri? requestedUri;
    repo.api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requestedUri = options.uri;
          handler.next(options);
        },
      ),
    );
    repo.api.dio.httpClientAdapter = _RecordingAdapter(
      [],
      response: '{"items":[{"id":"notification-51"}],"nextCursor":null}',
    );
    final page = await repo.notificationPage(
      cursor: 'notification-50',
      limit: 10,
    );
    expect((page['items'] as List).single['id'], 'notification-51');
    expect(requestedUri?.path, '/api/v1/notifications/page');
    expect(requestedUri?.queryParameters, {
      'limit': '10',
      'cursor': 'notification-50',
    });
  });
  test('feed pages load posts after the first 50 without duplicates', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    repo.local['posts'] = [
      for (var index = 0; index < 65; index++)
        {'id': 'post-$index', 'caption': 'Bài $index'},
    ];
    final bloc = AppBloc(repo);
    final first = await bloc.stream.firstWhere(
      (state) => state.data['postsTotal'] == 65,
    );
    expect(first.list('posts').length, 50);
    expect(first.list('storyPosts'), isEmpty);
    bloc.add(LoadMorePosts());
    final second = await bloc.stream.firstWhere(
      (state) => state.data['postsPage'] == 2,
    );
    expect(second.list('posts').length, 65);
    expect(second.list('posts').map((post) => post['id']).toSet().length, 65);
    await bloc.close();
  });
  test('production feed page forwards page and limit', () async {
    SharedPreferences.setMockInitialValues({'userId': 'user-1'});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs, demo: false);
    Uri? requestedUri;
    repo.api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requestedUri = options.uri;
          handler.next(options);
        },
      ),
    );
    repo.api.dio.httpClientAdapter = _RecordingAdapter(
      [],
      response: '{"items":[{"id":"post-51"}],"page":2,"total":51}',
    );
    final page = await repo.feedPage(2);
    expect((page['items'] as List).single['id'], 'post-51');
    expect(requestedUri?.path, '/api/v1/posts');
    expect(requestedUri?.queryParameters, {'page': '2', 'limit': '50'});
  });
  test('production video feed requests only MP4 posts', () async {
    SharedPreferences.setMockInitialValues({'userId': 'user-1'});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs, demo: false);
    Uri? requestedUri;
    repo.api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requestedUri = options.uri;
          handler.next(options);
        },
      ),
    );
    repo.api.dio.httpClientAdapter = _RecordingAdapter(
      [],
      response: '{"items":[],"page":1,"total":0}',
    );
    await repo.mediaFeedPage(1);
    expect(requestedUri?.queryParameters, {
      'page': '1',
      'limit': '20',
      'videoOnly': 'true',
    });
  });
  test('post notifications can fetch an older post by ID', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final demo = AppRepository(prefs);
    demo.local['posts'] = [
      for (var index = 0; index < 51; index++)
        {'id': 'post-$index', 'caption': 'Bài $index'},
    ];
    expect((await demo.postDetail('post-50'))['caption'], 'Bài 50');

    final production = AppRepository(prefs, demo: false);
    Uri? requestedUri;
    production.api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requestedUri = options.uri;
          handler.next(options);
        },
      ),
    );
    production.api.dio.httpClientAdapter = _RecordingAdapter(
      [],
      response: '{"id":"post-50","caption":"Bài 50","comments":[]}',
    );
    expect((await production.postDetail('post-50'))['id'], 'post-50');
    expect(requestedUri?.path, '/api/v1/posts/post-50');
  });
  testWidgets('feed reveals a load-more control for the 51st post', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    repo.local['posts'] = [
      for (var index = 0; index < 51; index++)
        {
          'id': 'post-$index',
          'caption': 'Bài $index',
          'author': {'id': 'neighbor', 'fullName': 'Bạn của Petie'},
          'mediaUrls': <String>[],
        },
    ];
    await prefs.setString('demoData', jsonEncode(repo.local));
    await tester.pumpWidget(PetieApp(prefs: prefs, demoMode: true));
    await tester.pump(const Duration(seconds: 1));
    await tester.scrollUntilVisible(
      find.text('Xem thêm bài viết'),
      600,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Xem thêm bài viết'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xem thêm bài viết'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Bài 50'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Bài 50'), findsOneWidget);
  });
  test('medical records can be edited and deleted in demo mode', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    await repo.updateMedical('v1', {'title': 'Tái khám', 'nextDueDate': null});
    expect(
      (await AppRepository(prefs).load())['medical'][0]['title'],
      'Tái khám',
    );
    expect(
      (await AppRepository(prefs).load())['medical'][0]['nextDueDate'],
      isNull,
    );
    await repo.deleteMedical('v1');
    expect((await AppRepository(prefs).load())['medical'], isEmpty);
  });
  testWidgets(
    'medical attachment is selected from the device and can be cleared',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(PetieApp(prefs: prefs, demoMode: true));
      await tester.pump(const Duration(seconds: 1));
      tester
          .widget<PopupMenuButton<String>>(find.byType(PopupMenuButton<String>))
          .onSelected!('health');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.ensureVisible(find.text('Thêm hồ sơ'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Thêm hồ sơ'));
      await tester.pumpAndSettle();
      final field = find.widgetWithText(TextFormField, 'Ảnh đính kèm');
      expect(
        tester
            .widget<EditableText>(
              find.descendant(of: field, matching: find.byType(EditableText)),
            )
            .readOnly,
        true,
      );
      expect(find.byTooltip('Chọn ảnh từ thư viện'), findsOneWidget);
      expect(find.byTooltip('Xóa ảnh đính kèm'), findsOneWidget);
    },
  );
  test('medical reminders are removed when cleared or logged out', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    final nextDueDate = DateTime.now()
        .add(const Duration(days: 2))
        .toIso8601String();
    await repo.create('pets/milo/medical', {
      'logType': 'CHECKUP',
      'title': 'Tái khám',
      'performedAt': DateTime.now().toIso8601String(),
      'nextDueDate': nextDueDate,
    });
    final id = (repo.local['medical'] as List).first['id'] as String;
    expect(prefs.getStringList('medicalReminderIds:demo'), [id]);
    await repo.updateMedical(id, {'nextDueDate': null});
    expect(prefs.getStringList('medicalReminderIds:demo'), isEmpty);
    await repo.updateMedical(id, {'nextDueDate': nextDueDate});
    expect(prefs.getStringList('medicalReminderIds:demo'), [id]);
    await repo.logout();
    expect(prefs.getStringList('medicalReminderIds:demo'), isNull);
  });
  test(
    'comment replies retain their parent after reloading demo data',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = AppRepository(prefs);
      final parent = await repo.addComment('p1', 'Bình luận gốc');
      final reply = await repo.addComment(
        'p1',
        'Trả lời',
        parentId: parent['id'],
      );
      expect(reply['parentId'], parent['id']);
      final restored = AppRepository(prefs);
      final comments = (await restored.load())['posts'][0]['comments'] as List;
      expect(comments.last['parentId'], parent['id']);
    },
  );
  test(
    'comment pages load older replies without repeating the cursor',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = AppRepository(prefs);
      await repo.create('posts', {
        'caption': 'Bài kiểm thử',
        'mediaUrls': <String>[],
        'petIds': <String>[],
      });
      final postId = (repo.local['posts'] as List).first['id'] as String;
      final parent = await repo.addComment(postId, 'Gốc');
      await repo.addComment(postId, 'Trả lời A', parentId: parent['id']);
      await repo.addComment(postId, 'Trả lời B', parentId: parent['id']);

      final first = await repo.comments(postId, limit: 2);
      expect((first['items'] as List).map((item) => item['content']), [
        'Trả lời B',
        'Trả lời A',
      ]);
      final next = await repo.comments(
        postId,
        limit: 2,
        cursor: first['nextCursor'] as String,
      );
      expect((next['items'] as List).single['id'], parent['id']);
      expect(next['nextCursor'], isNull);
    },
  );
  test('production comments request forwards limit and cursor', () async {
    SharedPreferences.setMockInitialValues({'userId': 'user-1'});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs, demo: false);
    Uri? requestedUri;
    repo.api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requestedUri = options.uri;
          handler.next(options);
        },
      ),
    );
    repo.api.dio.httpClientAdapter = _RecordingAdapter(
      [],
      response: '{"items":[{"id":"comment-2"}],"nextCursor":null}',
    );
    final page = await repo.comments('post-1', cursor: 'comment-3', limit: 5);
    expect((page['items'] as List).single['id'], 'comment-2');
    expect(requestedUri?.path, '/api/v1/posts/post-1/comments');
    expect(requestedUri?.queryParameters, {
      'limit': '5',
      'cursor': 'comment-3',
    });
  });
  test('SOS sighting persists in demo mode', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    await repo.reportSighting('s1', {
      'latitude': 10.78,
      'longitude': 106.69,
      'note': 'Đã nhìn thấy ở công viên',
    });
    final reports = await AppRepository(prefs).sightings('s1');
    expect(reports.single['note'], 'Đã nhìn thấy ở công viên');
    expect(reports.single['latitude'], 10.78);
  });
  test('demo video attaches to a post and survives reload', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    final url = await repo.uploadVideo([0, 0, 0, 20, 102, 116, 121, 112]);
    await repo.create('posts', {
      'caption': 'Video của Milo',
      'mediaUrls': [url],
      'petIds': ['milo'],
    });
    final restored = await AppRepository(prefs).load();
    expect(restored['posts'][0]['mediaUrls'][0], url);
    expect(url, startsWith('data:video/mp4;base64,'));
    expect((await repo.mediaFeedPage(1))['items'], isNotEmpty);
  });
  test('editing a caption keeps every image in the post', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    await repo.create('posts', {
      'caption': 'Trước khi sửa',
      'mediaUrls': [
        'https://example.com/one.jpg',
        'https://example.com/two.jpg',
      ],
      'petIds': <String>[],
    });
    final created = await repo.load();
    final postId = created['posts'][0]['id'].toString();
    await repo.updatePost(postId, {'caption': 'Sau khi sửa'});
    final restored = await AppRepository(prefs).load();
    expect(restored['posts'][0]['caption'], 'Sau khi sửa');
    expect(restored['posts'][0]['mediaUrls'], [
      'https://example.com/one.jpg',
      'https://example.com/two.jpg',
    ]);
  });
  test('creating and resolving own SOS and posting with a pet', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = AppRepository(await SharedPreferences.getInstance());
    await repo.create('sos', {
      'petId': 'milo',
      'lostLatitude': 10.77,
      'lostLongitude': 106.7,
      'lastSeenAddress': 'Công viên',
      'contactPhone': '0901234567',
      'rewardAmount': 0,
    });
    var data = await repo.load();
    final own = data['sos'][0];
    expect(own['authorId'], 'me');
    final rescuePost = data['posts'][0];
    expect(rescuePost['sosDetails']['id'], own['id']);
    expect(rescuePost['caption'], contains('ĐANG TÌM MILO'));
    expect(rescuePost['caption'], contains('Khu vực: Công viên'));
    expect(
      (await repo.sosDetail(own['id'].toString()))?['pet']['name'],
      'Milo',
    );
    expect(await repo.sosDetail('s1'), isNull);
    await repo.resolve(own['id']);
    await repo.create('posts', {
      'caption': 'Xin chào',
      'mediaUrls': <String>[],
      'petIds': ['milo'],
    });
    data = await repo.load();
    expect(data['sos'][0]['status'], 'FOUND');
    expect(data['posts'][0]['taggedPets'][0]['pet']['name'], 'Milo');
    await repo.create('posts/${data['posts'][0]['id']}/comments', {
      'content': 'Đáng yêu',
    });
    expect((await repo.load())['posts'][0]['commentCount'], 1);
    final postId = data['posts'][0]['id'].toString();
    final commentId = (await repo.load())['posts'][0]['comments'][0]['id']
        .toString();
    expect((await repo.toggleCommentLike(postId, commentId))['liked'], true);
    final restored = await AppRepository(await SharedPreferences.getInstance())
        .load();
    expect(restored['posts'][0]['comments'][0]['likeCount'], 1);
    expect((await repo.toggleCommentLike(postId, commentId))['liked'], false);
  });
  testWidgets('main navigation opens health and SOS', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(PetieApp(prefs: prefs, demoMode: true));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('petie'), findsOneWidget);
    tester
        .widget<PopupMenuButton<String>>(find.byType(PopupMenuButton<String>))
        .onSelected!('health');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Hộ chiếu sức khỏe'), findsOneWidget);
    await tester.tap(find.byTooltip('SOS tìm bé'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Cùng đưa bé về nhà'), findsOneWidget);
  });
  testWidgets('activity distinguishes overdue and upcoming care', (
    tester,
  ) async {
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityPage(
          state: AppState(
            data: {
              'medical': [
                {
                  'title': 'Tái khám',
                  'nextDueDate': yesterday.toIso8601String(),
                },
                {
                  'title': 'Tiêm phòng',
                  'nextDueDate': tomorrow.toIso8601String(),
                },
              ],
            },
          ),
        ),
      ),
    );
    expect(find.textContaining('Quá hạn 1 ngày'), findsOneWidget);
    expect(find.textContaining('Đến hạn ngày mai'), findsOneWidget);
  });
  testWidgets('activity shows one recent chat row per person', (tester) async {
    Map<String, dynamic>? selectedRoom;
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityPage(
          state: AppState(
            data: {
              'rooms': [
                {
                  'id': 'room-new',
                  'otherUserId': 'alice-id',
                  'name': 'Alice',
                  'lastMessage': 'Tin mới nhất',
                },
                {
                  'id': 'room-old',
                  'otherUserId': 'alice-id',
                  'name': 'Alice cũ',
                  'lastMessage': 'Tin cũ',
                },
                {
                  'id': 'room-bob',
                  'otherUserId': 'bob-id',
                  'name': 'Bob',
                  'lastMessage': 'Chào bạn',
                },
              ],
              'notifications': [
                {
                  'id': 'message-one',
                  'kind': 'CHAT_MESSAGE',
                  'title': 'Bạn có tin nhắn mới',
                  'body': 'Không được lặp ở Dành cho bạn',
                },
              ],
            },
          ),
          onRoomSelected: (room) => selectedRoom = room,
        ),
      ),
    );
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('Alice cũ'), findsNothing);
    expect(find.text('Bob'), findsOneWidget);
    expect(find.text('Không được lặp ở Dành cho bạn'), findsNothing);
    await tester.tap(find.text('Alice'));
    await tester.pump();
    expect(selectedRoom?['id'], 'room-new');
  });
  testWidgets('activity uses server unread total beyond its first page', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ActivityPage(
          state: AppState(
            data: {
              'notifications': [
                {'id': 'notification-1', 'readAt': null},
              ],
              'unreadNotificationCount': 75,
            },
          ),
        ),
      ),
    );
    expect(find.text('Có 75 thông báo mới'), findsOneWidget);
  });
  testWidgets('activity sections show four rows and expand from five', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1100);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityPage(
          state: AppState(
            data: {
              'notifications': [
                for (var index = 1; index <= 5; index++)
                  {
                    'id': 'activity-$index',
                    'title': 'Hoạt động $index',
                    'body': 'Nội dung $index',
                  },
              ],
            },
          ),
        ),
      ),
    );
    expect(find.text('Hoạt động 4'), findsOneWidget);
    expect(find.text('Hoạt động 5'), findsNothing);
    expect(find.text('Xem thêm'), findsOneWidget);
    await tester.tap(find.text('Xem thêm'));
    await tester.pump();
    expect(find.text('Hoạt động 5'), findsOneWidget);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  testWidgets('activity loads notifications beyond the first 50', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    final all = [
      for (var index = 0; index < 55; index++)
        {
          'id': 'notification-$index',
          'title': 'Tin $index',
          'body': 'Nội dung $index',
          'readAt': null,
        },
    ];
    repo.local['notifications'] = all;
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityPage(
          state: AppState(data: {'notifications': all.take(50).toList()}),
          repository: repo,
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Xem thêm'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Xem thêm'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Xem thông báo cũ'),
      600,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Xem thông báo cũ'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Tin 50'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Tin 50'), findsOneWidget);
  });
  testWidgets('older notification stays read after selection', (tester) async {
    tester.view.physicalSize = const Size(800, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    final all = [
      for (var index = 0; index < 51; index++)
        {
          'id': 'notification-$index',
          'title': 'Tin $index',
          'body': 'Nội dung $index',
          'readAt': null,
        },
    ];
    repo.local['notifications'] = all;
    final bloc = AppBloc(repo);
    addTearDown(bloc.close);
    final selections = <Map<String, dynamic>>[];
    await tester.pumpWidget(
      BlocProvider.value(
        value: bloc,
        child: MaterialApp(
          home: ActivityPage(
            state: AppState(
              data: {
                'notifications': all.take(50).toList(),
                'unreadNotificationCount': 51,
              },
            ),
            repository: repo,
            onNotificationSelected: selections.add,
          ),
        ),
      ),
    );
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Xem thêm'),
      500,
      scrollable: list,
    );
    await tester.tap(find.text('Xem thêm'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Xem thông báo cũ'),
      600,
      scrollable: list,
    );
    await tester.tap(find.text('Xem thông báo cũ'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Tin 50'), 300, scrollable: list);
    await tester.tap(find.text('Tin 50'));
    await tester.pumpAndSettle();
    expect(selections.single['readAt'], isNull);
    expect((await repo.load())['unreadNotificationCount'], 50);
    await tester.scrollUntilVisible(
      find.text('Có 50 thông báo mới'),
      -600,
      scrollable: list,
    );
    expect(find.text('Có 50 thông báo mới'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Tin 50'), 600, scrollable: list);
    await tester.tap(find.text('Tin 50'));
    await tester.pumpAndSettle();
    expect(selections.last['readAt'], isNotNull);
    await tester.scrollUntilVisible(find.text('Tin 0'), -600, scrollable: list);
    await tester.tap(find.text('Tin 0'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tin 0'));
    await tester.pumpAndSettle();
    expect(selections.last['readAt'], isNotNull);
    expect((await repo.load())['unreadNotificationCount'], 49);
  });
  testWidgets('message search filters and clears conversations', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(PetieApp(prefs: prefs, demoMode: true));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(Icons.chat_bubble_outline),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Cộng đồng cứu hộ'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Tìm cuộc trò chuyện'),
      'không có',
    );
    await tester.pump();
    expect(find.text('Không tìm thấy hội thoại phù hợp.'), findsOneWidget);
    await tester.tap(find.byTooltip('Xóa tìm kiếm'));
    await tester.pump();
    expect(find.text('Cộng đồng cứu hộ'), findsOneWidget);
  });
  testWidgets('chat opens messages older than the newest 50', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = AppRepository(prefs);
    repo.local['messages']['r1'] = [
      for (var index = 0; index < 65; index++)
        {
          'id': 'message-$index',
          'content': 'Tin $index',
          'senderId': 'neighbor',
          'createdAt': DateTime(
            2026,
            12,
            20,
          ).add(Duration(minutes: index)).toIso8601String(),
        },
    ];
    await prefs.setString('demoData', jsonEncode(repo.local));
    await tester.pumpWidget(PetieApp(prefs: prefs, demoMode: true));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(Icons.chat_bubble_outline),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cộng đồng cứu hộ').first);
    await tester.pumpAndSettle();
    expect(find.byType(ChatPage), findsOneWidget);
    expect(find.byType(Scrollable), findsWidgets);
    expect(find.text('Tin 64'), findsOneWidget);
    final messageList = find
        .descendant(
          of: find.byType(ChatPage),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Xem tin nhắn cũ'),
      -600,
      scrollable: messageList,
    );
    await tester.tap(find.text('Xem tin nhắn cũ'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Tin 0'),
      -300,
      scrollable: messageList,
    );
    expect(find.text('Tin 0'), findsOneWidget);
  });
}

class _MedicalAdapter implements HttpClientAdapter {
  final requests = <String>[];
  final authHeaders = <String?>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add('${options.method} ${options.uri.path}');
    authHeaders.add(options.headers['Authorization'] as String?);
    if (options.method == 'POST') {
      return ResponseBody.fromString(
        '{"url":"https://petie.example/api/v1/media/private/12345678-1234-4123-8123-123456789abc.jpg"}',
        201,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    return ResponseBody.fromBytes(
      [255, 216, 255, 0],
      200,
      headers: {
        Headers.contentTypeHeader: ['image/jpeg'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _InboxCountAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    final Object body = switch (path) {
      '/api/v1/posts' => {'items': [], 'total': 0},
      '/api/v1/users/me' => {'id': 'user-1'},
      '/api/v1/users/user-1/follow' => {
        'followingCount': 0,
        'followerCount': 0,
        'isFollowing': false,
      },
      '/api/v1/notifications' => [
        for (var index = 0; index < 50; index++)
          {'id': 'notification-$index', 'readAt': null},
      ],
      '/api/v1/notifications/unread-count' => {'count': 75},
      _ => <Object>[],
    };
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _RecordingAdapter implements HttpClientAdapter {
  final List<String> requests;
  final String response;
  _RecordingAdapter(this.requests, {this.response = '{"saved":true}'});

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add('${options.method} ${options.uri.path}');
    return ResponseBody.fromString(
      response,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _SearchAdapter implements HttpClientAdapter {
  final queries = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    String body;
    if (options.uri.path == '/api/v1/search') {
      queries.add(options.uri.queryParameters['q'] ?? '');
      body = '{"users":[{"id":"remote-user","fullName":"Luna Cloud","avatarUrl":null}],"posts":[],"hasMoreUsers":false,"hasMorePosts":false}';
    } else if (options.uri.path == '/api/v1/users/remote-user/profile') {
      body = '{"id":"remote-user","fullName":"Luna Cloud","avatarUrl":null,"posts":[],"postCount":4}';
    } else {
      body = '{"followerCount":0,"followingCount":0,"isFollowing":false}';
    }
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
