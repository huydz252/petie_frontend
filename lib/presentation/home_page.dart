import 'activity_page.dart';
import 'explore_page.dart';
import 'new_chat_page.dart';
import 'profile_page.dart';
import 'public_profile_page.dart';
import 'rescue_tag_page.dart';

import 'package:lottie/lottie.dart';

import 'dart:convert';
import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:geolocator/geolocator.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:video_player/video_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/pet_repository.dart';
import '../core/media_url.dart';
import 'app_bloc.dart';

const coral = Color(0xFFC13584);
const instaOrange = Color(0xFFFF7A59);
const instaPurple = Color(0xFF833AB4);

bool isPetStoryActive(Json post, String petId, DateTime now) {
  if (post['isStory'] != true) return false;
  final createdAt = DateTime.tryParse(post['createdAt']?.toString() ?? '')
      ?.toLocal();
  if (createdAt == null ||
      now.difference(createdAt) < Duration.zero ||
      now.difference(createdAt) >= const Duration(hours: 24)) {
    return false;
  }
  final tags = post['taggedPets'] as List? ?? const [];
  final tagged = tags.any((tag) {
    final taggedPet = tag['pet'] as Map?;
    return tag['petId']?.toString() == petId ||
        taggedPet?['id']?.toString() == petId;
  });
  return tagged && (post['mediaUrls'] as List? ?? const []).isNotEmpty;
}

List<String> videoUrlsForPost(Json post) =>
    (post['mediaUrls'] as List? ?? const [])
        .map((url) => url.toString())
        .where(isVideoMediaUrl)
        .toList();

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _PrivateMedicalImage extends StatefulWidget {
  const _PrivateMedicalImage({required this.repository, required this.url});

  final PetRepository repository;
  final String url;

  @override
  State<_PrivateMedicalImage> createState() => _PrivateMedicalImageState();
}

class _PrivateMedicalImageState extends State<_PrivateMedicalImage> {
  late Future<Uint8List> image;

  @override
  void initState() {
    super.initState();
    image = widget.repository.readMedicalAttachment(widget.url);
  }

  @override
  void didUpdateWidget(covariant _PrivateMedicalImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.repository != widget.repository) {
      image = widget.repository.readMedicalAttachment(widget.url);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: image,
    builder: (context, snapshot) {
      if (snapshot.hasData) {
        return Image.memory(snapshot.data!, fit: BoxFit.cover);
      }
      return Center(
        child: snapshot.hasError
            ? const Icon(Icons.broken_image_outlined)
            : const CircularProgressIndicator(strokeWidth: 2),
      );
    },
  );
}

class _HomePageState extends State<HomePage> {
  int tab = 0;
  bool sidebarExpanded = true;
  bool uploadingAvatar = false;
  Json? selectedRoom;
  final roomSearchController = TextEditingController();
  String roomQuery = '';
  final sosSearchController = TextEditingController();
  String sosQuery = '';
  bool sosRewardOnly = false;
  bool sosSavedOnly = false;
  bool sosNearestFirst = false;
  String? savedSosUserId;
  final Set<String> savedSosIds = {};
  String species = 'ALL';
  Json? focusedPost;
  String? selectedPet;
  final Set<String> viewedStories = {};
  AppBloc get bloc => context.read<AppBloc>();

  void _refreshFeed() {
    setState(() {
      tab = 0;
      species = 'ALL';
      focusedPost = null;
    });
    bloc.add(LoadApp());
  }

  Future<void> _openSelectedPost(Json post) async {
    if (post['originalPostId'] != null) {
      try {
        post = await bloc.repository.postDetail(
          post['originalPostId'].toString(),
        );
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Không mở được bài viết gốc.')),
          );
        }
        return;
      }
      if (!mounted) return;
    }
    final videos = videoUrlsForPost(post);
    if (videos.isEmpty) {
      _comments(post);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _MediaViewerPage(
          repository: bloc.repository,
          firstPost: post,
          initialVideoUrl: videos.first,
          onComments: _comments,
        ),
      ),
    );
  }

  void _openPostAuthor(Json post, {BuildContext? overlayContext}) {
    final author = post['author'] as Map?;
    final id =
        (post['authorId'] ?? author?['id'])?.toString() ??
        (bloc.repository.demo && author?['fullName'] != null
            ? 'demo:${author!['fullName']}'
            : null);
    if (id == null || id.isEmpty) return;
    if (overlayContext != null) Navigator.of(overlayContext).pop();
    if (id == bloc.repository.userId) {
      _openProfile(bloc.state);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PublicProfilePage(
          repository: bloc.repository,
          userId: id,
          onPostSelected: _openSelectedPost,
          onMessage: (user) => _startChat(
            user['id']?.toString() ?? id,
            name: user['fullName']?.toString(),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    roomSearchController.dispose();
    sosSearchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<AppBloc, AppState>(
    listener: (context, state) {
      final userId = bloc.repository.userId;
      if (userId != null && userId != savedSosUserId) {
        unawaited(_loadSavedSos(userId));
      }
      if (state.error != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(state.error!)));
      }
    },
    builder: (context, state) {
      if (!bloc.repository.demo && bloc.repository.userId == null) {
        return _login();
      }
      final screenWidth = MediaQuery.sizeOf(context).width;
      final compactToolbar = screenWidth < 600;
      final desktopWeb = kIsWeb && screenWidth >= 900;
      final unreadMessages = _unreadTotal(state);
      final unreadNotifications = _unreadNotifications(state);
      return Scaffold(
        appBar: desktopWeb || tab == 4 || tab == 5 || tab == 6 || tab == 8
            ? null
            : AppBar(
                toolbarHeight: 64,
                leading: tab == 0
                    ? IconButton(
                        tooltip: 'Tạo bài viết',
                        onPressed: () => _create(state),
                        icon: const Icon(Icons.add_rounded),
                      )
                    : null,
                title: InkWell(
                  onTap: _refreshFeed,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: const BoxDecoration(
                            borderRadius: BorderRadius.all(Radius.circular(12)),
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [instaPurple, coral, instaOrange],
                            ),
                          ),
                          child: const Icon(
                            Icons.pets_rounded,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 9),
                        ShaderMask(
                          blendMode: BlendMode.srcIn,
                          shaderCallback: (bounds) => const LinearGradient(
                            colors: [instaPurple, coral, instaOrange],
                          ).createShader(bounds),
                          child: const Text(
                            'petie',
                            style: TextStyle(
                              fontSize: 29,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -1.3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        if (bloc.repository.demo && !compactToolbar)
                          const Chip(
                            label: Text('DEMO', style: TextStyle(fontSize: 10)),
                          ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  if (compactToolbar)
                    PopupMenuButton<String>(
                      tooltip: 'Thêm tùy chọn',
                      onSelected: (choice) {
                        switch (choice) {
                          case 'activity':
                            _openActivity(state);
                            break;
                          case 'pets':
                            setState(() => tab = 1);
                            break;
                          case 'health':
                            setState(() => tab = 3);
                            break;
                          case 'sos':
                            setState(() => tab = 2);
                            break;
                          case 'explore':
                            _openExplore(state);
                            break;
                          case 'refresh':
                            bloc.add(LoadApp());
                            break;
                          case 'logout':
                            bloc.add(
                              Mutate((repository) => repository.logout()),
                            );
                            break;
                        }
                      },
                      itemBuilder: (context) => [
                        const PopupMenuItem(
                          value: 'pets',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.pets_outlined),
                            title: Text('Thú cưng'),
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'health',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.favorite_outline),
                            title: Text('Sổ y tế'),
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'sos',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.radar_rounded),
                            title: Text('SOS tìm bé'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'activity',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              Icons.notifications_none_rounded,
                            ),
                            title: Text(
                              unreadNotifications == 0
                                  ? 'Hoạt động'
                                  : 'Hoạt động ($unreadNotifications)',
                            ),
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'explore',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.search_rounded),
                            title: Text('Khám phá'),
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'refresh',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.refresh_rounded),
                            title: Text('Làm mới'),
                          ),
                        ),
                        if (!bloc.repository.demo)
                          const PopupMenuItem(
                            value: 'logout',
                            child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(Icons.logout),
                              title: Text('Đăng xuất'),
                            ),
                          ),
                      ],
                    )
                  else ...[
                    IconButton(
                      tooltip: 'Hoạt động',
                      onPressed: () => _openActivity(state),
                      icon: Badge(
                        isLabelVisible: unreadNotifications > 0,
                        label: Text(
                          unreadNotifications > 99
                              ? '99+'
                              : '$unreadNotifications',
                        ),
                        child: const Icon(Icons.notifications_none_rounded),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Khám phá',
                      onPressed: () => _openExplore(state),
                      icon: const Icon(Icons.search_rounded),
                    ),
                  ],
                  if (compactToolbar)
                    IconButton(
                      tooltip: 'SOS tìm bé',
                      onPressed: () => setState(() => tab = 2),
                      icon: const Icon(Icons.radar_rounded),
                    ),
                  if (!compactToolbar)
                    Padding(
                      padding: const EdgeInsets.only(right: 2),
                      child: InkResponse(
                        radius: 26,
                        onTap: () => _openProfile(state),
                        child: Container(
                          width: 36,
                          height: 36,
                          padding: const EdgeInsets.all(2),
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: [instaPurple, coral, instaOrange],
                            ),
                          ),
                          child: const CircleAvatar(
                            backgroundColor: Color(0xFFFFF5F8),
                            child: Icon(
                              Icons.person_rounded,
                              color: coral,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (!compactToolbar)
                    IconButton(
                      tooltip: 'Làm mới',
                      onPressed: () => bloc.add(LoadApp()),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  if (!compactToolbar && !bloc.repository.demo)
                    IconButton(
                      onPressed: () => bloc.add(Mutate((r) => r.logout())),
                      icon: const Icon(Icons.logout),
                    ),
                ],
              ),
        body: Row(
          children: [
            if (desktopWeb) _desktopSidebar(state),
            Expanded(
              child: Column(
                children: [
                  if (state.loading)
                    const LinearProgressIndicator(minHeight: 2),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: desktopWeb && tab == 4
                              ? double.infinity
                              : 760,
                        ),
                        child: switch (tab) {
                          0 => _feed(state),
                          1 => _pets(state),
                          2 => _sos(state),
                          3 => _health(state),
                          4 => _rooms(state),
                          5 => _exploreView(state),
                          6 => _profileView(state, inline: true),
                          7 when desktopWeb => _activityView(
                            state,
                            inline: true,
                          ),
                          8 => _MediaViewerPage(
                            repository: bloc.repository,
                            firstPost: null,
                            onComments: _comments,
                          ),
                          _ => _feed(state),
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        floatingActionButton: tab > 0 && tab < 4
            ? FloatingActionButton.extended(
                backgroundColor: tab == 2 ? const Color(0xFFE63946) : coral,
                foregroundColor: Colors.white,
                onPressed: () => _create(state),
                icon: Icon(tab == 2 ? Icons.sos : Icons.add),
                label: Text(
                  ['Thêm thú cưng', 'Báo thất lạc', 'Thêm hồ sơ'][tab - 1],
                ),
              )
            : null,
        bottomNavigationBar: desktopWeb
            ? null
            : NavigationBar(
                selectedIndex: switch (tab) {
                  8 => 1,
                  4 => 2,
                  5 => 3,
                  6 => 4,
                  _ => 0,
                },
                onDestinationSelected: (value) {
                  if (value == 0) {
                    _refreshFeed();
                  } else {
                    setState(() => tab = [0, 8, 4, 5, 6][value]);
                  }
                },
                labelBehavior:
                    NavigationDestinationLabelBehavior.onlyShowSelected,
                destinations: [
                  const NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home),
                    label: 'Bảng tin',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.play_circle_outline_rounded),
                    selectedIcon: Icon(Icons.play_circle_fill_rounded),
                    label: 'Video',
                  ),
                  NavigationDestination(
                    icon: Badge(
                      isLabelVisible: unreadMessages > 0,
                      label: Text(
                        unreadMessages > 99 ? '99+' : '$unreadMessages',
                      ),
                      child: const Icon(Icons.chat_bubble_outline),
                    ),
                    label: 'Tin nhắn',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.search_rounded),
                    label: 'Khám phá',
                  ),
                  NavigationDestination(
                    icon: CircleAvatar(
                      radius: 14,
                      backgroundImage:
                          state.data['profile']?['avatarUrl'] is String &&
                              state.data['profile']['avatarUrl']
                                  .toString()
                                  .isNotEmpty
                          ? NetworkImage(
                              publicMediaUrl(
                                state.data['profile']['avatarUrl'].toString(),
                              ),
                            )
                          : null,
                      child:
                          state.data['profile']?['avatarUrl'] is String &&
                              state.data['profile']['avatarUrl']
                                  .toString()
                                  .isNotEmpty
                          ? null
                          : const Icon(Icons.person_rounded, size: 18),
                    ),
                    label: 'Hồ sơ',
                  ),
                ],
              ),
      );
    },
  );
  Widget _desktopSidebar(AppState state) {
    final entries = <(IconData, String, VoidCallback, bool)>[
      (Icons.home_rounded, 'Bảng tin', _refreshFeed, tab == 0),
      (Icons.search_rounded, 'Khám phá', () => _openExplore(state), tab == 5),
      (Icons.pets_rounded, 'Thú cưng', () => setState(() => tab = 1), tab == 1),
      (Icons.radar_rounded, 'SOS', () => setState(() => tab = 2), tab == 2),
      (
        Icons.favorite_border_rounded,
        'Sổ y tế',
        () => setState(() => tab = 3),
        tab == 3,
      ),
      (
        Icons.chat_bubble_outline_rounded,
        'Tin nhắn',
        () => setState(() => tab = 4),
        tab == 4,
      ),
      (
        Icons.notifications_none_rounded,
        'Hoạt động',
        () => _openActivity(state),
        tab == 7,
      ),
      (
        Icons.person_outline_rounded,
        'Hồ sơ',
        () => _openProfile(state),
        tab == 6,
      ),
    ];
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: sidebarExpanded ? 230 : 74,
      decoration: BoxDecoration(
        border: Border(
          right: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 18, 12, 26),
              child: Row(
                children: [
                  const Icon(Icons.pets_rounded, color: coral, size: 34),
                  if (sidebarExpanded)
                    const Padding(
                      padding: EdgeInsets.only(left: 12),
                      child: Text(
                        'petie',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          color: coral,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            for (final entry in entries)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 2,
                ),
                child: ListTile(
                  dense: true,
                  selected: entry.$4,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  leading: entry.$2 == 'Tin nhắn' || entry.$2 == 'Hoạt động'
                      ? Badge(
                          isLabelVisible:
                              (entry.$2 == 'Tin nhắn'
                                  ? _unreadTotal(state)
                                  : _unreadNotifications(state)) >
                              0,
                          label: Text(
                            (entry.$2 == 'Tin nhắn'
                                        ? _unreadTotal(state)
                                        : _unreadNotifications(state)) >
                                    99
                                ? '99+'
                                : '${entry.$2 == 'Tin nhắn' ? _unreadTotal(state) : _unreadNotifications(state)}',
                          ),
                          child: Icon(entry.$1, size: 25),
                        )
                      : Icon(entry.$1, size: 25),
                  title: sidebarExpanded
                      ? Text(
                          entry.$2,
                          style: TextStyle(
                            fontWeight: entry.$4
                                ? FontWeight.w800
                                : FontWeight.w500,
                          ),
                        )
                      : null,
                  onTap: entry.$3,
                ),
              ),
            const Spacer(),
            ListTile(
              leading: Icon(
                sidebarExpanded ? Icons.menu_open_rounded : Icons.menu_rounded,
              ),
              title: sidebarExpanded ? const Text('Thu gọn') : null,
              onTap: () => setState(() => sidebarExpanded = !sidebarExpanded),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  bool get _desktopWeb => kIsWeb && MediaQuery.sizeOf(context).width >= 900;

  void _openProfile(AppState state) {
    if (_desktopWeb) {
      setState(() => tab = 6);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BlocBuilder<AppBloc, AppState>(
          builder: (_, latest) => _profileView(latest, inline: false),
        ),
      ),
    );
  }

  Widget _profileView(AppState state, {required bool inline}) => ProfilePage(
    state: state,
    onEditProfile: () {
      if (!inline) Navigator.pop(context);
      _editProfile(state);
    },
    onRefresh: () => bloc.add(LoadApp()),
    onChangeAvatar: _changeAvatar,
    onLogout: bloc.repository.demo
        ? null
        : () {
            if (!inline) Navigator.pop(context);
            bloc.add(Mutate((repository) => repository.logout()));
          },
    onCreatePost: () {
      if (!inline) Navigator.pop(context);
      setState(() => tab = 0);
      _create(state);
    },
    onPostSelected: _openSelectedPost,
    onAddPet: () {
      if (!inline) Navigator.pop(context);
      setState(() => tab = 1);
    },
    onOpenPets: () {
      if (!inline) Navigator.pop(context);
      setState(() => tab = 1);
    },
    onOpenSos: () {
      if (!inline) Navigator.pop(context);
      setState(() => tab = 2);
    },
    onOpenHealth: () {
      if (!inline) Navigator.pop(context);
      setState(() => tab = 3);
    },
    onOpenPetHighlights: (pet) {
      if (!inline) Navigator.pop(context);
      _showPetStory(bloc.state, pet);
    },
  );

  void _openActivity(AppState state) {
    if (_desktopWeb) {
      setState(() => tab = 7);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _activityView(state, inline: false)),
    );
  }

  Widget _activityView(AppState state, {required bool inline}) => ActivityPage(
    state: state,
    repository: bloc.repository,
    onNotificationSelected: (item) {
      final referenceId = item['referenceId']?.toString();
      if (item['kind'] == 'CHAT_MESSAGE') {
        final rooms = state
            .list('rooms')
            .where((room) => room['id'] == referenceId);
        if (rooms.isNotEmpty) {
          final room = rooms.first;
          if (inline) {
            setState(() {
              selectedRoom = room;
              tab = 4;
            });
          } else {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(
                builder: (_) => ChatPage(
                  repository: bloc.repository,
                  room: room,
                  onOpenPost: (id) => _openPostNotification(id, inline: false),
                ),
              ),
            );
          }
        }
      } else if (item['kind'] == 'SOS_SIGHTING') {
        _openSosNotification(state, referenceId, inline: inline);
      } else if (item['kind'] == 'PET_TAG_REPORT') {
        final pets = state
            .list('pets')
            .where((pet) => pet['id'] == referenceId);
        if (pets.isNotEmpty) {
          if (!inline) Navigator.pop(context);
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => RescueTagOwnerPage(
                repository: bloc.repository,
                pet: pets.first,
                onMessage: (userId, name) => _startChat(userId, name: name),
              ),
            ),
          );
        }
      } else if (const {
        'POST_LIKE',
        'POST_COMMENT',
        'COMMENT_REPLY',
        'COMMENT_LIKE',
      }.contains(item['kind'])) {
        _openPostNotification(referenceId, inline: inline);
      }
    },
    onMedicalSelected: (item) {
      if (!inline) Navigator.pop(context);
      setState(() {
        tab = 3;
        selectedPet = item['petId']?.toString();
      });
    },
    onSosSelected: (item) {
      if (!inline) Navigator.pop(context);
      setState(() => tab = 2);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _sosDetail(item);
      });
    },
    onRoomSelected: (room) {
      if (inline) {
        setState(() {
          selectedRoom = room;
          tab = 4;
        });
      } else {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => ChatPage(
              repository: bloc.repository,
              room: room,
              onOpenPost: (id) => _openPostNotification(id, inline: false),
            ),
          ),
        );
      }
    },
  );

  Future<void> _openPostNotification(
    String? postId, {
    required bool inline,
  }) async {
    if (postId == null) return;
    try {
      final post = await bloc.repository.postDetail(postId);
      if (!mounted) return;
      if (!inline) Navigator.pop(context);
      setState(() {
        tab = 0;
        species = 'ALL';
        focusedPost = post;
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Không tìm thấy bài viết này.')),
      );
    }
  }

  Future<void> _openSosNotification(
    AppState state,
    String? sosId, {
    required bool inline,
  }) async {
    if (!inline) Navigator.pop(context);
    setState(() => tab = 2);
    if (sosId == null) return;
    Json? alert;
    try {
      alert = await bloc.repository.sosDetail(sosId);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Không tải được chi tiết SOS.')),
      );
    }
    alert ??= state
        .list('sos')
        .where((item) => item['id'] == sosId)
        .firstOrNull;
    if (!mounted || alert == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sosDetail(alert!);
    });
  }

  void _editProfile(AppState state) => _form(
    'Chỉnh sửa hồ sơ',
    {'fullName': 'Tên hiển thị', 'avatarUrl': 'Ảnh đại diện (không bắt buộc)'},
    (value) =>
        bloc.add(Mutate((repository) => repository.updateProfile(value))),
    initial: state.data['profile'] as Map<String, dynamic>? ?? const {},
    optional: {'avatarUrl'},
  );

  Future<void> _changeAvatar() async {
    if (uploadingAvatar) return;
    uploadingAvatar = true;
    try {
      final image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        imageQuality: 85,
      );
      if (image == null) return;
      final extension = image.name.split('.').last.toLowerCase();
      const allowed = {'jpeg', 'jpg', 'png', 'webp'};
      final url = await bloc.repository.uploadImage(
        await image.readAsBytes(),
        allowed.contains(extension) ? extension : 'jpeg',
      );
      bloc.add(
        Mutate((repository) => repository.updateProfile({'avatarUrl': url})),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Không thể cập nhật ảnh đại diện. Hãy thử ảnh dưới 4 MB.',
            ),
          ),
        );
      }
    } finally {
      uploadingAvatar = false;
    }
  }

  Widget _feed(AppState state) {
    final loadedPosts = state.list('posts');
    final feedPosts = [
      if (focusedPost != null &&
          !loadedPosts.any((post) => post['id'] == focusedPost!['id']))
        focusedPost!,
      ...loadedPosts,
    ];
    final totalPosts =
        (state.data['postsTotal'] as num?)?.toInt() ?? loadedPosts.length;
    final posts = feedPosts.where((post) {
      if (species == 'ALL') return true;
      if (species == 'LIKED') return post['liked'] == true;
      if (species == 'SAVED') return bloc.repository.isSaved(post['id']);
      final types = [
        post['species'],
        for (final tag in post['taggedPets'] as List? ?? [])
          tag['pet']?['species'],
      ].whereType<String>();
      return species == 'OTHER'
          ? types.any((type) => type != 'DOG' && type != 'CAT')
          : types.contains(species);
    }).toList();
    if (focusedPost != null) {
      final index = posts.indexWhere(
        (post) => post['id'] == focusedPost!['id'],
      );
      if (index > 0) posts.insert(0, posts.removeAt(index));
    }
    return RefreshIndicator(
      onRefresh: () async {
        setState(() => focusedPost = null);
        bloc.add(LoadApp());
      },
      child: ListView(
        key: ValueKey('feed-${focusedPost?['id'] ?? 'all'}'),
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 100),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Tin hôm nay',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _createPost(state.list('pets'), story: true),
                  icon: const Icon(Icons.add_circle_outline_rounded),
                  label: const Text('Đăng tin'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 16),
            child: _petSwitcher(state),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children:
                  {
                        'ALL': 'Tất cả',
                        'LIKED': 'Đã thích',
                        'SAVED': 'Đã lưu',
                        'DOG': '🐶 Chó',
                        'CAT': '🐱 Mèo',
                        'OTHER': 'Bạn nhỏ khác',
                      }.entries
                      .map(
                        (e) => ChoiceChip(
                          label: Text(e.value),
                          selected: species == e.key,
                          onSelected: (_) => setState(() => species = e.key),
                        ),
                      )
                      .expand((chip) => [chip, const SizedBox(width: 8)])
                      .toList(),
            ),
          ),
          const SizedBox(height: 8),
          ...posts.map(_post),
          if (posts.isEmpty)
            _empty(switch (species) {
              'ALL' => 'Chia sẻ khoảnh khắc đầu tiên của bé nhé!',
              'LIKED' => 'Chạm vào trái tim trên một bài trong bảng tin để xem lại ở đây.',
              'SAVED' => 'Chạm biểu tượng lưu trên bài viết để xem lại trên thiết bị này.',
              _ => 'Chưa có bài về nhóm thú cưng này trong bảng tin.',
            }),
          if (loadedPosts.length < totalPosts)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 14),
                child: TextButton.icon(
                  onPressed: state.loadingMorePosts
                      ? null
                      : () => bloc.add(LoadMorePosts()),
                  icon: state.loadingMorePosts
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.expand_more_rounded),
                  label: Text(
                    state.loadingMorePosts
                        ? 'Đang tải bài viết...'
                        : 'Xem thêm bài viết',
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  bool _hasActivePetStory(AppState state, Json pet) {
    final petId = pet['id']?.toString();
    final now = DateTime.now();
    return (pet['highlightPostIds'] as List? ?? const []).isNotEmpty ||
        (petId != null &&
            _storyPosts(state)
                .any((post) => isPetStoryActive(post, petId, now)));
  }

  List<Json> _storyPosts(AppState state) => state.data.containsKey('storyPosts')
      ? state.list('storyPosts')
      : state.list('posts');

  String _storyAge(Object? value) {
    final createdAt = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (createdAt == null) return '';
    final minutes = DateTime.now().difference(createdAt).inMinutes;
    if (minutes < 1) return 'vừa xong';
    if (minutes < 60) return '$minutes phút';
    return '${minutes ~/ 60} giờ';
  }

  Widget _petSwitcher(AppState state) => SizedBox(
    height: 96,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: state.list('pets').map((p) {
        final hasStory = _hasActivePetStory(state, p);
        return GestureDetector(
          onTap: hasStory ? () => _showPetStory(state, p) : null,
          child: Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors:
                          !hasStory ||
                              viewedStories.contains(p['id']?.toString())
                          ? [const Color(0xFFD8D8D8), const Color(0xFFF0F0F0)]
                          : [instaPurple, coral, instaOrange],
                    ),
                  ),
                  child: CircleAvatar(
                    radius: 29,
                    child: ClipOval(child: _photo(p['avatarUrl'], 60)),
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  p['name'],
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    ),
  );

  Future<void> _showPetStory(AppState state, Json pet) async {
    final petId = pet['id']?.toString();
    final petName = pet['name']?.toString() ?? 'Bạn nhỏ';
    final now = DateTime.now();
    final archivedIds = (pet['highlightPostIds'] as List? ?? const [])
        .map((id) => id.toString())
        .toSet();
    final stories = _storyPosts(state).where((post) {
      return petId != null &&
          (isPetStoryActive(post, petId, now) ||
              archivedIds.contains(post['id']?.toString()));
    }).toList();
    final loadedIds = stories.map((post) => post['id']?.toString()).toSet();
    for (final id in archivedIds.difference(loadedIds)) {
      try {
        stories.add(await bloc.repository.postDetail(id));
      } catch (_) {
        // The owner may have deleted an older highlighted post.
      }
    }
    if (!mounted) return;
    final List<Json> frames = [];
    for (final story in stories) {
      final mediaUrls = (story['mediaUrls'] as List? ?? const []).toList();
      if (mediaUrls.isEmpty) {
        frames.add({
          ...story,
          'mediaUrls': [pet['avatarUrl']],
        });
      } else {
        for (final media in mediaUrls) {
          frames.add({
            ...story,
            'mediaUrls': [media],
          });
        }
      }
    }
    if (frames.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$petName chưa có tin trong 24 giờ qua.')),
      );
      return;
    }
    final pageController = PageController();
    var activeStory = 0;
    var elapsedTicks = 0;
    bool frameIsVideo(int index) =>
        isVideoMediaUrl((frames[index]['mediaUrls'] as List).first.toString());
    var frameTicks = frameIsVideo(0) ? 150 : 50;
    final videoTicks = <int, int>{};
    var paused = false;
    var highlightsChanged = false;
    BuildContext? storyContext;
    StateSetter? updateStory;
    final timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final currentContext = storyContext;
      final update = updateStory;
      if (paused ||
          currentContext == null ||
          !currentContext.mounted ||
          update == null) {
        return;
      }
      if (elapsedTicks >= frameTicks - 1) {
        elapsedTicks = 0;
        if (activeStory == frames.length - 1) {
          paused = true;
          Navigator.pop(currentContext);
        } else {
          pageController.nextPage(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          );
        }
      } else {
        update(() => elapsedTicks++);
      }
    });

    if (petId != null) {
      setState(() => viewedStories.add(petId));
    }
    final storyRoute = DialogRoute<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: .9),
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
        child: StatefulBuilder(
          builder: (context, setStoryState) {
            storyContext = context;
            updateStory = setStoryState;
            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 430,
                  maxHeight: MediaQuery.sizeOf(context).height * .9,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      PageView.builder(
                        controller: pageController,
                        itemCount: frames.length,
                        onPageChanged: (index) => setStoryState(() {
                          activeStory = index;
                          elapsedTicks = 0;
                          frameTicks =
                              videoTicks[index] ??
                              (frameIsVideo(index) ? 150 : 50);
                        }),
                        itemBuilder: (_, index) {
                          final media =
                              (frames[index]['mediaUrls'] as List? ?? [])
                                  .firstOrNull;
                          return ColoredBox(
                            color: const Color(0xFF171317),
                            child: Center(
                              child: media is String && isVideoMediaUrl(media)
                                  ? _PostVideo(
                                      key: ValueKey('story-$index-$media'),
                                      url: media,
                                      autoPlay: index == activeStory,
                                      loop: false,
                                      showControls: false,
                                      onDurationReady: (duration) {
                                        videoTicks[index] =
                                            (duration.inMilliseconds / 100)
                                                .ceil()
                                                .clamp(10, 600);
                                        if (index == activeStory &&
                                            storyContext?.mounted == true) {
                                          updateStory?.call(() {
                                            elapsedTicks = 0;
                                            frameTicks = videoTicks[index]!;
                                          });
                                        }
                                      },
                                    )
                                  : _photo(media, double.infinity),
                            ),
                          );
                        },
                      ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0xA8000000),
                              Colors.transparent,
                              Colors.transparent,
                              Color(0xB8000000),
                            ],
                            stops: [0, .22, .65, 1],
                          ),
                        ),
                      ),
                      Positioned(
                        top: 12,
                        left: 12,
                        right: 12,
                        child: Row(
                          children: List.generate(
                            frames.length,
                            (index) => Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    minHeight: 3,
                                    value: index < activeStory
                                        ? 1
                                        : index == activeStory
                                        ? elapsedTicks / frameTicks
                                        : 0,
                                    backgroundColor: Colors.white.withValues(
                                      alpha: .42,
                                    ),
                                    valueColor: const AlwaysStoppedAnimation(
                                      Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 27,
                        left: 14,
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(2),
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                  colors: [instaPurple, coral, instaOrange],
                                ),
                              ),
                              child: CircleAvatar(
                                radius: 17,
                                backgroundColor: Colors.white,
                                child: ClipOval(
                                  child: _photo(pet['avatarUrl'], 34),
                                ),
                              ),
                            ),
                            const SizedBox(width: 9),
                            Text(
                              petName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '· ${_storyAge(frames[activeStory]['createdAt'])}',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: .72),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        top: 25,
                        right: 8,
                        child: Row(
                          children: [
                            if (petId != null)
                              IconButton(
                                tooltip:
                                    (pet['highlightPostIds'] as List? ??
                                            const [])
                                        .contains(frames[activeStory]['id'])
                                    ? 'Gỡ khỏi Tin nổi bật'
                                    : 'Lưu vào Tin nổi bật',
                                onPressed: () async {
                                  final ids =
                                      (pet['highlightPostIds'] as List? ?? [])
                                          .map((id) => id.toString())
                                          .toSet();
                                  final postId = frames[activeStory]['id']
                                      .toString();
                                  if (!ids.remove(postId)) ids.add(postId);
                                  try {
                                    await bloc.repository.updatePet(petId, {
                                      'highlightPostIds': ids.toList(),
                                    });
                                    highlightsChanged = true;
                                    pet['highlightPostIds'] = ids.toList();
                                    updateStory?.call(() {});
                                    if (mounted) setState(() {});
                                  } catch (error) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Không lưu được Tin nổi bật: $error',
                                          ),
                                        ),
                                      );
                                    }
                                  }
                                },
                                icon: Icon(
                                  (pet['highlightPostIds'] as List? ?? const [])
                                          .contains(frames[activeStory]['id'])
                                      ? Icons.star
                                      : Icons.star_border,
                                  color: Colors.white,
                                ),
                              ),
                            IconButton(
                              tooltip: 'Đóng tin',
                              onPressed: () => Navigator.pop(dialogContext),
                              icon: const Icon(
                                Icons.close,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        left: 18,
                        right: 18,
                        bottom: 22,
                        child: Text(
                          frames[activeStory]['caption']?.toString() ?? '',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            height: 1.35,
                          ),
                        ),
                      ),
                      Positioned.fill(
                        top: 64,
                        bottom: 72,
                        child: Row(
                          children: [
                            SizedBox(
                              width: 70,
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onLongPressStart: (_) => paused = true,
                                onLongPressEnd: (_) => paused = false,
                                onTap: () {
                                  if (activeStory > 0) {
                                    pageController.previousPage(
                                      duration: const Duration(
                                        milliseconds: 220,
                                      ),
                                      curve: Curves.easeOut,
                                    );
                                  }
                                },
                              ),
                            ),
                            const Spacer(),
                            SizedBox(
                              width: 70,
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onLongPressStart: (_) => paused = true,
                                onLongPressEnd: (_) => paused = false,
                                onTap: () {
                                  if (activeStory < frames.length - 1) {
                                    pageController.nextPage(
                                      duration: const Duration(
                                        milliseconds: 220,
                                      ),
                                      curve: Curves.easeOut,
                                    );
                                  } else {
                                    Navigator.pop(dialogContext);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await Navigator.of(context, rootNavigator: true).push(storyRoute);
    timer.cancel();
    await storyRoute.completed;
    pageController.dispose();
    if (highlightsChanged && mounted) bloc.add(LoadApp());
  }

  Widget _post(Json p) {
    final original = p['originalPost'] is Map
        ? Json.from(p['originalPost'] as Map)
        : null;
    final content = original == null
        ? p
        : <String, dynamic>{...p, ...original, 'id': original['id']};
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            onTap: () => _openPostAuthor(p),
            leading: Container(
              padding: const EdgeInsets.all(2.5),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [instaPurple, coral, instaOrange],
                ),
              ),
              child: CircleAvatar(
                radius: 19,
                backgroundColor: const Color(0xFFFFF5F8),
                backgroundImage:
                    p['author']?['avatarUrl'] is String &&
                        p['author']['avatarUrl'].toString().isNotEmpty
                    ? NetworkImage(
                        publicMediaUrl(p['author']['avatarUrl'].toString()),
                      )
                    : null,
                child:
                    p['author']?['avatarUrl'] is String &&
                        p['author']['avatarUrl'].toString().isNotEmpty
                    ? null
                    : const Icon(Icons.pets, color: coral),
              ),
            ),
            title: Text(
              p['author']?['fullName'] ?? 'Bạn',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: const Text(
              'Khoảnh khắc cùng bạn nhỏ',
              style: TextStyle(fontSize: 12),
            ),
            trailing: IconButton(
              tooltip: 'Tùy chọn bài viết',
              onPressed: () => _postOptions(p),
              icon: const Icon(Icons.more_horiz_rounded),
            ),
          ),
          if (original != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Đã đăng lại bài của ${original['author']?['fullName'] ?? 'thành viên Petie'}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if ((content['mediaUrls'] as List? ?? []).isNotEmpty)
            GestureDetector(
              onTap: () {
                final urls = (content['mediaUrls'] as List).cast<String>();
                if (urls.any(isVideoMediaUrl)) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => _MediaViewerPage(
                        repository: bloc.repository,
                        firstPost: content,
                        initialVideoUrl: urls.firstWhere(isVideoMediaUrl),
                        onComments: _comments,
                      ),
                    ),
                  );
                }
              },
              child: _LovePhoto(
                photo: _PostCarousel(
                  key: ValueKey('photos-${p['id']}'),
                  urls: (content['mediaUrls'] as List)
                      .map((url) => url.toString())
                      .toList(),
                  photoBuilder: (url) => isVideoMediaUrl(url)
                      ? _PostVideo(
                          url: url,
                          onOpen: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => _MediaViewerPage(
                                repository: bloc.repository,
                                firstPost: content,
                                initialVideoUrl: url,
                                onComments: _comments,
                              ),
                            ),
                          ),
                        )
                      : _photo(url, double.infinity),
                ),
                onLove: () {
                  if (p['liked'] != true) {
                    bloc.add(Mutate((r) => r.like(p['id'])));
                  }
                },
              ),
            ),
          if (p['sosDetails'] is Map)
            _rescuePostCard(
              p,
              Map<String, dynamic>.from(p['sosDetails'] as Map),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              children: [
                IconButton(
                  tooltip: p['liked'] == true
                      ? 'Bỏ thích bài viết'
                      : 'Thích bài viết',
                  onPressed: () => bloc.add(Mutate((r) => r.like(p['id']))),
                  icon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: Icon(
                      p['liked'] == true
                          ? Icons.favorite
                          : Icons.favorite_border,
                      key: ValueKey(p['liked']),
                      color: coral,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Mở bình luận',
                  onPressed: () => _comments(p),
                  icon: const Icon(Icons.chat_bubble_outline),
                ),
                IconButton(
                  tooltip: 'Chia sẻ bài viết qua tin nhắn',
                  onPressed: () => _sharePostToChat(p),
                  icon: const Icon(Icons.send_outlined),
                ),
                const Spacer(),
                IconButton(
                  tooltip: bloc.repository.isSaved(p['id'])
                      ? 'Bỏ lưu bài viết'
                      : 'Lưu bài viết',
                  onPressed: () async {
                    try {
                      await bloc.repository.toggleSaved(p['id']);
                      if (mounted) setState(() {});
                    } catch (error) {
                      if (mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text('$error')));
                      }
                    }
                  },
                  icon: Icon(
                    bloc.repository.isSaved(p['id'])
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_border_rounded,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${p['likeCount'] ?? 0} lượt thích',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                if ((content['caption'] ?? '').toString().isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    content['caption'],
                    style: const TextStyle(height: 1.45),
                  ),
                ],
                if ((p['comments'] as List? ?? const []).isNotEmpty) ...[
                  const SizedBox(height: 6),
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => _comments(p),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text:
                                '${(p['comments'] as List).first['user']?['fullName'] ?? 'Bạn'}  ',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          TextSpan(
                            text:
                                '${(p['comments'] as List).first['content'] ?? ''}',
                          ),
                        ],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _comments(p),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text(
                      (p['commentCount'] as num? ?? 0) > 0
                          ? 'Xem tất cả ${p['commentCount']} bình luận'
                          : 'Chưa có bình luận · Viết bình luận',
                      style: const TextStyle(
                        color: Color(0xFF777777),
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _isOwnPost(Json post) =>
      post['author']?['fullName'] == 'Bạn' ||
      post['authorId'] == bloc.repository.userId;

  void _sharePostToChat(Json post) {
    final rooms = bloc.state.list('rooms');
    if (rooms.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Hãy bắt đầu một cuộc trò chuyện trước khi chia sẻ bài viết.',
          ),
        ),
      );
      return;
    }
    final postId = (post['originalPostId'] ?? post['id']).toString();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Gửi bài viết cho')),
            for (final room in rooms)
              ListTile(
                leading: const CircleAvatar(child: Icon(Icons.person_rounded)),
                title: Text(room['name']?.toString() ?? 'Cuộc trò chuyện'),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  try {
                    await bloc.repository.sendMessage(
                      room['id'].toString(),
                      '',
                      postId: postId,
                    );
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Đã gửi bài viết.')),
                    );
                  } catch (error) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Chưa gửi được bài viết: $error'),
                        ),
                      );
                    }
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  void _postOptions(Json post) => showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!_isOwnPost(post))
              ListTile(
                leading: const Icon(Icons.repeat_rounded),
                title: const Text('Đăng lại bài viết'),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  try {
                    await bloc.repository.repost(post['id'].toString());
                    if (mounted) bloc.add(LoadApp());
                  } catch (error) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Chưa đăng lại được bài: $error'),
                        ),
                      );
                    }
                  }
                },
              ),
            if (!_isOwnPost(post))
              ListTile(
                leading: const Icon(Icons.person_outline_rounded),
                title: const Text('Xem trang cá nhân'),
                onTap: () =>
                    _openPostAuthor(post, overlayContext: sheetContext),
              ),
            if (!_isOwnPost(post))
              ListTile(
                leading: const Icon(Icons.bookmark_add_outlined),
                title: const Text('Lưu bài viết'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  bloc.repository.toggleSaved(post['id'].toString());
                  setState(() {});
                },
              ),
            if (_isOwnPost(post)) ...[
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Chỉnh sửa bài viết'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _form(
                    'Chỉnh sửa khoảnh khắc',
                    {'caption': 'Hôm nay bé có gì vui?'},
                    (value) => bloc.add(
                      Mutate(
                        (repository) => repository.updatePost(post['id'], {
                          'caption': value['caption'] ?? '',
                        }),
                      ),
                    ),
                    initial: {'caption': post['caption'] ?? ''},
                    optional: (post['mediaUrls'] as List? ?? []).isEmpty
                        ? const {}
                        : const {'caption'},
                  );
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: Color(0xFFE63946),
                ),
                title: const Text(
                  'Xóa bài viết',
                  style: TextStyle(color: Color(0xFFE63946)),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _confirmDeletePost(post);
                },
              ),
            ],
          ],
        ),
      ),
    ),
  );

  void _confirmDeletePost(Json post) => showDialog(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Xóa bài viết?'),
      content: const Text('Bài viết và các bình luận sẽ không thể khôi phục.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Hủy'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFE63946),
          ),
          onPressed: () {
            Navigator.pop(dialogContext);
            bloc.add(Mutate((repository) => repository.deletePost(post['id'])));
          },
          child: const Text('Xóa'),
        ),
      ],
    ),
  );
  Widget _photo(dynamic url, double size) =>
      url is String &&
          (url.startsWith('data:video/') ||
              Uri.tryParse(url)?.path.toLowerCase().endsWith('.mp4') == true)
      ? _PostVideo(key: ValueKey(url), url: url)
      : url is String && url.startsWith('data:image/')
      ? Image.memory(
          base64Decode(url.split(',').last),
          width: size,
          height: size,
          fit: BoxFit.cover,
        )
      : url == null || url.toString().isEmpty
      ? SizedBox(
          width: size,
          height: size,
          child: const ColoredBox(
            color: Color(0xFFFFE9DF),
            child: Icon(Icons.pets, size: 42, color: coral),
          ),
        )
      : CachedNetworkImage(
          imageUrl: publicMediaUrl(url.toString()),
          width: size,
          height: size,
          fit: BoxFit.cover,
          placeholder: (_, _) =>
              const Center(child: CircularProgressIndicator()),
          errorWidget: (_, _, _) => const ColoredBox(
            color: Color(0xFFFFE9DF),
            child: Center(child: Icon(Icons.pets, size: 48, color: coral)),
          ),
        );

  dynamic _commentAvatarUrl(Json comment) {
    final user = comment['user'] as Map?;
    final avatarUrl = user?['avatarUrl'];
    if (avatarUrl is String && avatarUrl.trim().isNotEmpty) return avatarUrl;

    final userId = (comment['userId'] ?? user?['id'])?.toString();
    final userName = user?['fullName']?.toString().trim().toLowerCase();
    final profile = bloc.state.data['profile'] as Map?;
    final profileAvatar = profile?['avatarUrl'];
    if ((userId != null && userId == bloc.repository.userId) ||
        (userName != null &&
            userName.isNotEmpty &&
            userName ==
                profile?['fullName']?.toString().trim().toLowerCase())) {
      if (profileAvatar is String && profileAvatar.trim().isNotEmpty) {
        return profileAvatar;
      }
    }
    for (final post in bloc.state.list('posts')) {
      final author = post['author'] as Map?;
      final authorAvatar = author?['avatarUrl'];
      if (authorAvatar is! String || authorAvatar.trim().isEmpty) continue;
      if ((userId != null && author?['id']?.toString() == userId) ||
          (userName != null &&
              userName.isNotEmpty &&
              userName ==
                  author?['fullName']?.toString().trim().toLowerCase())) {
        return authorAvatar;
      }
    }
    return null;
  }

  Widget _pets(AppState s) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
    children: [
      _sectionHeading(
        'Những người bạn nhỏ',
        'Hồ sơ xinh xắn của các thành viên Petie',
        Icons.pets_rounded,
      ),
      const SizedBox(height: 20),
      ...s
          .list('pets')
          .map(
            (p) => Card(
              clipBehavior: Clip.antiAlias,
              margin: const EdgeInsets.only(bottom: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 220,
                    width: double.infinity,
                    child: _photo(p['avatarUrl'], double.infinity),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p['name'],
                                style: const TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${p['breed']} • ${p['weightKg'] ?? '—'} kg',
                                style: const TextStyle(
                                  color: Color(0xFF777777),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: const BoxDecoration(
                            color: Color(0xFFFFEEF6),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.pets, color: coral),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                    child: Text(
                      p['bio'] ?? 'Thành viên của gia đình Petie',
                      style: const TextStyle(height: 1.4),
                    ),
                  ),
                  OverflowBar(
                    alignment: MainAxisAlignment.end,
                    children: [
                      TextButton.icon(
                        onPressed: () => _showStoryArchive(p),
                        icon: const Icon(Icons.auto_awesome_outlined),
                        label: const Text('Kho tin · Tin nổi bật'),
                      ),
                      TextButton(
                        onPressed: () => _editPet(p),
                        child: const Text('Chỉnh sửa hồ sơ bé'),
                      ),
                      TextButton.icon(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => RescueTagOwnerPage(
                              repository: bloc.repository,
                              pet: p,
                              onMessage: (userId, name) =>
                                  _startChat(userId, name: name),
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.qr_code_2_rounded),
                        label: const Text('Thẻ QR tìm chủ'),
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          selectedPet = p['id'];
                          tab = 3;
                        }),
                        child: const Text('Xem sổ y tế'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      if (s.list('pets').isEmpty)
        _empty('Thêm hồ sơ cho người bạn nhỏ đầu tiên.'),
    ],
  );

  Widget _rescuePostCard(Json post, Json rescue) {
    final pet = (post['taggedPets'] as List? ?? const [])
        .map((tag) => tag is Map ? tag['pet'] : null)
        .whereType<Map>()
        .firstOrNull;
    final found = rescue['status'] == 'FOUND';
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: found ? const Color(0xFFE8F5E9) : const Color(0xFFFFF0EC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: found ? const Color(0xFF81C784) : const Color(0xFFFF7A59),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                found ? Icons.check_circle_outline : Icons.pets_rounded,
                color: found
                    ? const Color(0xFF388E3C)
                    : const Color(0xFFC13584),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  found ? 'ĐÃ TÌM THẤY BÉ' : 'ĐANG TÌM ${pet?['name'] ?? 'BÉ'}',
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
              const Icon(Icons.campaign_outlined, color: Color(0xFFC13584)),
            ],
          ),
          const SizedBox(height: 6),
          Text('Khu vực: ${rescue['lastSeenAddress'] ?? 'Chưa cập nhật'}'),
          if ((rescue['rewardAmount'] as num? ?? 0) > 0)
            Text('Hậu tạ: ${rescue['rewardAmount']} đ'),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonalIcon(
              onPressed: () => _sosDetail({
                ...rescue,
                'pet': pet,
                'authorId': post['authorId'] ?? post['author']?['id'],
              }),
              icon: const Icon(Icons.visibility_outlined),
              label: Text(found ? 'Xem cập nhật SOS' : 'Mở tin tìm bé'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _health(AppState s) {
    final pets = s.list('pets');
    final id = selectedPet ?? (pets.isEmpty ? null : pets.first['id']);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
      children: [
        _sectionHeading(
          'Hộ chiếu sức khỏe',
          'Nhật ký chăm sóc luôn ở bên bạn',
          Icons.favorite_rounded,
        ),
        const SizedBox(height: 20),
        if (pets.isNotEmpty)
          DropdownButtonFormField<String>(
            initialValue: pets.any((p) => p['id'] == id) ? id : null,
            items: pets
                .map(
                  (p) => DropdownMenuItem<String>(
                    value: p['id'],
                    child: Text(p['name']),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => selectedPet = v),
          ),
        const SizedBox(height: 20),
        ...s
            .list('medical')
            .where((m) => m['petId'] == id)
            .map(
              (m) => Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const CircleAvatar(
                        backgroundColor: Color(0xFFFFEEF6),
                        child: Icon(Icons.health_and_safety, color: coral),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              m['title'],
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 17,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              m['clinicName'] ?? '',
                              style: const TextStyle(color: Color(0xFF777777)),
                            ),
                            const SizedBox(height: 4),
                            Text('Ngày thực hiện: ${_date(m['performedAt'])}'),
                            if (m['nextDueDate'] != null)
                              Text(
                                'Nhắc lịch: ${_date(m['nextDueDate'])}',
                                style: const TextStyle(
                                  color: coral,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            Text(m['notes'] ?? ''),
                            if ((m['attachmentUrls'] as List? ?? [])
                                .isNotEmpty) ...[
                              const SizedBox(height: 10),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: SizedBox(
                                  height: 96,
                                  width: 96,
                                  child:
                                      (m['attachmentUrls'][0] as String)
                                          .contains('/api/v1/media/private/')
                                      ? _PrivateMedicalImage(
                                          repository: bloc.repository,
                                          url: m['attachmentUrls'][0] as String,
                                        )
                                      : _photo(m['attachmentUrls'][0], 96),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Tùy chọn hồ sơ y tế',
                        onSelected: (action) {
                          if (action == 'edit') _editMedical(m);
                          if (action == 'delete') _deleteMedical(m);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'edit',
                            child: Text('Chỉnh sửa'),
                          ),
                          PopupMenuItem(value: 'delete', child: Text('Xóa')),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
        if (!s.list('medical').any((m) => m['petId'] == id))
          _empty('Chưa có lịch sử y tế cho bé.'),
      ],
    );
  }

  String _date(dynamic v) => v == null ? '—' : v.toString().split('T').first;

  void _editMedical(Json log) => _form(
    'Chỉnh sửa hồ sơ y tế',
    {
      'title': 'Tên dịch vụ',
      'clinicName': 'Phòng khám',
      'performedAt': 'Ngày thực hiện (YYYY-MM-DD)',
      'nextDueDate': 'Ngày nhắc lại (YYYY-MM-DD)',
      'notes': 'Ghi chú',
      'attachmentUrl': 'Ảnh đính kèm',
    },
    (values) {
      final attachment = values.remove('attachmentUrl');
      if (attachment != null && attachment.toString().isNotEmpty) {
        values['attachmentUrls'] = [attachment];
      } else if ((log['attachmentUrls'] as List? ?? []).isNotEmpty) {
        values['attachmentUrls'] = <String>[];
      }
      if (!values.containsKey('nextDueDate') && log['nextDueDate'] != null) {
        values['nextDueDate'] = null;
      }
      values.putIfAbsent('clinicName', () => '');
      values.putIfAbsent('notes', () => '');
      bloc.add(
        Mutate((repository) => repository.updateMedical(log['id'], values)),
      );
    },
    optional: {'clinicName', 'nextDueDate', 'notes', 'attachmentUrl'},
    initial: {
      'title': log['title'],
      'clinicName': log['clinicName'],
      'performedAt': _date(log['performedAt']),
      'nextDueDate': log['nextDueDate'] == null
          ? ''
          : _date(log['nextDueDate']),
      'notes': log['notes'],
      'attachmentUrl': (log['attachmentUrls'] as List? ?? []).firstOrNull,
    },
  );

  Future<void> _deleteMedical(Json log) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa hồ sơ y tế?'),
        content: Text('Hồ sơ “${log['title']}” sẽ bị xóa.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      bloc.add(Mutate((repository) => repository.deleteMedical(log['id'])));
    }
  }

  Widget _sos(AppState s) {
    final allAlerts = s
        .list('sos')
        .where((a) => a['status'] == 'MISSING')
        .toList();
    final query = sosQuery.trim().toLowerCase();
    final alerts = allAlerts.where((a) {
      if (sosSavedOnly && !savedSosIds.contains(a['id']?.toString())) {
        return false;
      }
      if (sosRewardOnly && (_sosNumber(a['rewardAmount']) ?? 0) <= 0) {
        return false;
      }
      if (query.isEmpty) return true;
      final pet = a['pet'] as Map?;
      final searchable = [
        pet?['name'],
        a['lastSeenAddress'],
        a['description'],
      ].whereType<Object>().join(' ').toLowerCase();
      return searchable.contains(query);
    }).toList();
    alerts.sort((a, b) {
      if (sosNearestFirst) {
        final distanceA = _sosDistanceMeters(s, a) ?? double.infinity;
        final distanceB = _sosDistanceMeters(s, b) ?? double.infinity;
        final distanceOrder = distanceA.compareTo(distanceB);
        if (distanceOrder != 0) return distanceOrder;
      }
      return _sosCreatedAt(b).compareTo(_sosCreatedAt(a));
    });
    return RefreshIndicator(
      onRefresh: _refreshSos,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
        children: [
          _sectionHeading(
            'Cùng đưa bé về nhà',
            s.data['hasLocation'] == true
                ? '${alerts.length} tin đang tìm bé · khoảng cách tính từ vị trí thiết bị'
                : '${alerts.length} tin đang tìm bé · cập nhật vị trí để xem khoảng cách',
            Icons.radar_rounded,
            emergency: true,
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: _location,
              icon: const Icon(Icons.my_location_rounded),
              label: const Text('Cập nhật vị trí'),
            ),
          ),
          const Text(
            'Danh sách gồm các tin SOS đang mở. Tìm theo tên hoặc địa chỉ, rồi nhắn chủ để xác nhận thông tin trước khi đi tìm.',
            style: TextStyle(fontSize: 13, color: Colors.grey),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: sosSearchController,
            onChanged: (value) => setState(() => sosQuery = value),
            decoration: InputDecoration(
              hintText: 'Tìm theo tên bé hoặc địa chỉ',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: sosQuery.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Xóa tìm kiếm',
                      onPressed: () {
                        sosSearchController.clear();
                        setState(() => sosQuery = '');
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilterChip(
              avatar: const Icon(Icons.volunteer_activism_rounded, size: 18),
              label: const Text('Có hậu tạ'),
              selected: sosRewardOnly,
              onSelected: (value) => setState(() => sosRewardOnly = value),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilterChip(
                avatar: const Icon(Icons.bookmark_rounded, size: 18),
                label: const Text('Tin đã lưu'),
                selected: sosSavedOnly,
                onSelected: (value) => setState(() => sosSavedOnly = value),
              ),
              ChoiceChip(
                avatar: const Icon(Icons.schedule_rounded, size: 18),
                label: const Text('Mới nhất'),
                selected: !sosNearestFirst,
                onSelected: (_) => setState(() => sosNearestFirst = false),
              ),
              Tooltip(
                message: s.data['hasLocation'] == true
                    ? 'Sắp xếp theo khoảng cách gần đúng'
                    : 'Cập nhật vị trí để sắp xếp theo khoảng cách',
                child: ChoiceChip(
                  avatar: const Icon(Icons.near_me_outlined, size: 18),
                  label: const Text('Gần tôi'),
                  selected: sosNearestFirst,
                  onSelected: s.data['hasLocation'] == true
                      ? (_) => setState(() => sosNearestFirst = true)
                      : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...alerts.map(
            (a) => Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Column(
                children: [
                  ListTile(
                    contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    leading: CircleAvatar(
                      radius: 26,
                      backgroundColor: coral,
                      backgroundImage:
                          (a['pet']?['avatarUrl'] as String?)?.isNotEmpty ==
                              true
                          ? NetworkImage(publicMediaUrl(a['pet']['avatarUrl']))
                          : null,
                      child:
                          (a['pet']?['avatarUrl'] as String?)?.isNotEmpty ==
                              true
                          ? null
                          : const Icon(Icons.pets, color: Colors.white),
                    ),
                    title: Text(
                      '${a['pet']?['name'] ?? 'Bé'} • Đang thất lạc',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Text(
                        [
                          a['lastSeenAddress']?.toString().trim().isNotEmpty ==
                                  true
                              ? a['lastSeenAddress'].toString()
                              : 'Chủ chưa thêm địa chỉ chi tiết',
                          _sosDistanceLabel(s, a) ?? '',
                          _sosAge(a['createdAt']),
                        ].where((part) => part.isNotEmpty).join(' · '),
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _sosDetail(a),
                  ),
                  if (_isStaleSos(a))
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 16,
                            color: coral,
                          ),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Tin đã đăng lâu — hãy nhắn chủ xác nhận trước khi đi tìm.',
                              style: TextStyle(fontSize: 12, color: coral),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 12, 8),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 4,
                      children: [
                        if ((_sosNumber(a['rewardAmount']) ?? 0) > 0)
                          Chip(
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(
                              Icons.volunteer_activism_rounded,
                              size: 16,
                            ),
                            label: Text(
                              'Hậu tạ ${a['rewardAmount']} đ',
                              style: const TextStyle(fontSize: 12),
                            ),
                          )
                        else
                          const Text(
                            'Cần cộng đồng giúp tìm',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        IconButton(
                          tooltip: savedSosIds.contains(a['id'].toString())
                              ? 'Bỏ lưu tin SOS'
                              : 'Lưu tin SOS trên thiết bị này',
                          onPressed: () => _toggleSavedSos(a['id'].toString()),
                          icon: Icon(
                            savedSosIds.contains(a['id'].toString())
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_border_rounded,
                            color: coral,
                          ),
                        ),
                        if (a['authorId'] != bloc.repository.userId)
                          TextButton.icon(
                            onPressed: () => _reportSighting(a),
                            icon: const Icon(
                              Icons.visibility_outlined,
                              size: 18,
                            ),
                            label: const Text('Đã thấy bé'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (alerts.isEmpty)
            Column(
              children: [
                _empty(
                  allAlerts.isEmpty
                      ? 'Hiện chưa có báo cáo thất lạc nào đang mở.'
                      : 'Không có tin nào khớp với tìm kiếm hoặc bộ lọc này.',
                ),
                if (allAlerts.isNotEmpty &&
                    (query.isNotEmpty || sosRewardOnly || sosSavedOnly))
                  TextButton.icon(
                    onPressed: () {
                      sosSearchController.clear();
                      setState(() {
                        sosQuery = '';
                        sosRewardOnly = false;
                        sosSavedOnly = false;
                      });
                    },
                    icon: const Icon(Icons.filter_alt_off_rounded),
                    label: const Text('Xóa bộ lọc'),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _loadSavedSos(String userId) async {
    savedSosUserId = userId;
    if (mounted) setState(savedSosIds.clear);
    try {
      final prefs = await SharedPreferences.getInstance();
      final ids = prefs.getStringList('petie_saved_sos_$userId') ?? const [];
      if (!mounted || savedSosUserId != userId) return;
      setState(() {
        savedSosIds
          ..clear()
          ..addAll(ids);
      });
    } catch (_) {
      // SOS browsing still works if local bookmark storage is unavailable.
    }
  }

  Future<void> _toggleSavedSos(String id) async {
    final userId = bloc.repository.userId;
    if (userId == null) return;
    setState(() {
      if (!savedSosIds.add(id)) savedSosIds.remove(id);
    });
    final savedIds = savedSosIds.toList();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('petie_saved_sos_$userId', savedIds);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              savedIds.contains(id)
                  ? 'Đã lưu tin SOS trên thiết bị này.'
                  : 'Đã bỏ lưu tin SOS.',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không thể lưu tin SOS trên thiết bị.')),
        );
      }
    }
  }

  DateTime _sosCreatedAt(Json alert) =>
      DateTime.tryParse(alert['createdAt']?.toString() ?? '') ??
      DateTime.fromMillisecondsSinceEpoch(0);

  double? _sosNumber(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }

  double? _sosDistanceMeters(AppState state, Json alert) {
    if (state.data['hasLocation'] != true) return null;
    final centerLat = _sosNumber(state.data['centerLat']);
    final centerLng = _sosNumber(state.data['centerLng']);
    final lostLat = _sosNumber(alert['lostLatitude']);
    final lostLng = _sosNumber(alert['lostLongitude']);
    if (centerLat == null ||
        centerLng == null ||
        lostLat == null ||
        lostLng == null) {
      return null;
    }
    if (![
      centerLat,
      centerLng,
      lostLat,
      lostLng,
    ].every((value) => value.isFinite)) {
      return null;
    }
    return Geolocator.distanceBetween(centerLat, centerLng, lostLat, lostLng);
  }

  String? _sosDistanceLabel(AppState state, Json alert) {
    final meters = _sosDistanceMeters(state, alert);
    if (meters == null) return null;
    if (meters < 1000) return '≈ ${meters.round()} m';
    return '≈ ${(meters / 1000).toStringAsFixed(1)} km';
  }

  bool _isStaleSos(Json alert) {
    final createdAt = DateTime.tryParse(alert['createdAt']?.toString() ?? '');
    return createdAt != null &&
        DateTime.now().difference(createdAt.toLocal()).inDays >= 30;
  }

  String _sosAge(dynamic value) {
    final createdAt = DateTime.tryParse(value?.toString() ?? '');
    if (createdAt == null) return '';
    final age = DateTime.now().difference(createdAt.toLocal());
    if (age.isNegative || age.inMinutes < 1) return 'Vừa đăng';
    if (age.inHours < 1) return '${age.inMinutes} phút trước';
    if (age.inDays < 1) return '${age.inHours} giờ trước';
    if (age.inDays < 7) return '${age.inDays} ngày trước';
    return '${createdAt.toLocal().day}/${createdAt.toLocal().month}/${createdAt.toLocal().year}';
  }

  double? _sightingDistanceMeters(Json alert, Json report) {
    final lostLat = _sosNumber(alert['lostLatitude']);
    final lostLng = _sosNumber(alert['lostLongitude']);
    final sightingLat = _sosNumber(report['latitude']);
    final sightingLng = _sosNumber(report['longitude']);
    final coordinates = [lostLat, lostLng, sightingLat, sightingLng];
    if (coordinates.any((value) => value == null || !value.isFinite)) {
      return null;
    }
    return Geolocator.distanceBetween(
      lostLat!,
      lostLng!,
      sightingLat!,
      sightingLng!,
    );
  }

  String _distanceLabel(double meters) => meters < 1000
      ? 'khoảng ${meters.round()} m'
      : 'khoảng ${(meters / 1000).toStringAsFixed(1)} km';

  Future<void> _refreshSos() async {
    final nextState = bloc.stream.first;
    bloc.add(LoadApp());
    try {
      await nextState.timeout(const Duration(seconds: 15));
    } on TimeoutException {
      // Let the global API error state surface without keeping the indicator open.
    }
  }

  Future<void> _location() async {
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Đang cập nhật vị trí cho danh sách SOS…'),
        ),
      );
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Bạn chưa cấp quyền vị trí');
      }
      final p = await _getSosPosition();
      await bloc.repository.updateLocation(p.latitude, p.longitude);
      bloc.add(LoadApp());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã cập nhật vị trí để tìm SOS gần bạn.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  void _sosDetail(Json a) => showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Giúp ${a['pet']?['name'] ?? 'bé'} về nhà',
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Text(a['lastSeenAddress']?.toString() ?? 'Chưa có địa chỉ chi tiết'),
          Text('Hậu tạ: ${a['rewardAmount'] ?? 0} đ'),
          if (_isStaleSos(a)) ...[
            const SizedBox(height: 8),
            const Text(
              'Báo cáo đã đăng từ lâu. Hãy nhắn chủ để xác nhận bé vẫn đang được tìm trước khi di chuyển.',
              style: TextStyle(color: coral),
            ),
          ],
          const SizedBox(height: 12),
          const Text('Liên hệ qua chat để giữ kín thông tin cá nhân.'),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: () async {
              final petName = a['pet']?['name'] ?? 'bé';
              final address = a['lastSeenAddress'] ?? 'Chưa có địa chỉ';
              final reward = _sosNumber(a['rewardAmount']) ?? 0;
              await Clipboard.setData(
                ClipboardData(
                  text: [
                    'Petie • Đang tìm $petName',
                    'Khu vực nhìn thấy: $address',
                    if (reward > 0) 'Hậu tạ: ${a['rewardAmount']} đ',
                    'Mở Petie để liên hệ người đăng và gửi tin báo.',
                  ].join('\n'),
                ),
              );
              if (!ctx.mounted) return;
              ScaffoldMessenger.of(ctx).showSnackBar(
                const SnackBar(content: Text('Đã sao chép tin tìm thú cưng.')),
              );
            },
            icon: const Icon(Icons.copy_rounded),
            label: const Text('Sao chép tin tìm bé'),
          ),
          const SizedBox(height: 8),
          if (a['authorId'] != bloc.repository.userId)
            FilledButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                await _startChat(a['authorId'].toString());
              },
              icon: const Icon(Icons.chat_bubble_outline),
              label: const Text('Nhắn tin cho người báo'),
            ),
          if (a['authorId'] != bloc.repository.userId)
            TextButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _reportSighting(a);
              },
              icon: const Icon(Icons.visibility_outlined),
              label: const Text('Tôi đã nhìn thấy bé'),
            ),
          if (a['authorId'] == bloc.repository.userId)
            TextButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _showSightings(a);
              },
              icon: const Icon(Icons.location_on_outlined),
              label: const Text('Xem tin báo đã thấy'),
            ),
          if (a['authorId'] == bloc.repository.userId)
            TextButton.icon(
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: ctx,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('Đã tìm thấy bé?'),
                    content: Text(
                      'Xác nhận ${a['pet']?['name'] ?? 'bé'} đã về nhà? Báo cáo sẽ được đóng và gỡ khỏi danh sách SOS đang tìm.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Chưa, quay lại'),
                      ),
                      FilledButton.icon(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        icon: const Icon(Icons.check_circle_outline_rounded),
                        label: const Text('Đóng báo cáo'),
                      ),
                    ],
                  ),
                );
                if (confirmed != true || !ctx.mounted) return;
                Navigator.pop(ctx);
                bloc.add(Mutate((r) => r.resolve(a['id'])));
              },
              icon: const Icon(Icons.check_circle_outline_rounded),
              label: const Text('Đã tìm thấy bé'),
            ),
        ],
      ),
    ),
  );

  Future<void> _startChat(String otherId, {String? name}) async {
    try {
      final room = await bloc.repository.startChat(otherId);
      if (!mounted) return;
      room.putIfAbsent('name', () => name ?? 'Trò chuyện');
      bloc.add(LoadApp());
      if (_desktopWeb) {
        setState(() {
          selectedRoom = room;
          tab = 4;
        });
      } else {
        _chat(room);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _composeChat() async {
    final user = await Navigator.push<Json>(
      context,
      MaterialPageRoute(
        builder: (_) => NewChatPage(repository: bloc.repository),
      ),
    );
    if (!mounted || user == null) return;
    final id = user['id']?.toString();
    if (id == null || id.isEmpty) return;
    await _startChat(id, name: user['fullName']?.toString());
  }

  Future<void> _reportSighting(Json alert) async {
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đang xác định vị trí để gửi tin báo…')),
      );
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Cần cấp quyền vị trí để gửi tin báo đã thấy');
      }
      final position = await _getSosPosition();
      if (!mounted) return;
      _form(
        'Báo đã nhìn thấy ${alert['pet']?['name'] ?? 'bé'}',
        {'note': 'Bạn đã nhìn thấy bé ở đâu?', 'photoUrl': 'Ảnh (nếu có)'},
        (values) => bloc.add(
          Mutate(
            (repository) => repository.reportSighting(alert['id'].toString(), {
              'latitude': position.latitude,
              'longitude': position.longitude,
              'note': values['note'],
              if (values['photoUrl'] != null) 'photoUrl': values['photoUrl'],
            }),
          ),
        ),
        optional: {'photoUrl'},
        hints: {
          'note': 'Ghi địa chỉ hoặc mốc dễ nhận ra. Tọa độ GPS sẽ được gửi riêng cho chủ.',
        },
        intro: 'Vị trí GPS này chỉ được gửi cho chủ thú cưng, không hiển thị công khai.',
      );
    } catch (error) {
      if (mounted) {
        final message = error.toString().replaceFirst('Exception: ', '');
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

  Future<Position> _getSosPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw Exception('Hãy bật dịch vụ vị trí của điện thoại rồi thử lại.');
    }
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 15),
        ),
      );
    } on TimeoutException {
      throw Exception(
        'Chưa lấy được GPS sau 15 giây. Hãy bật vị trí và thử lại ở nơi thoáng hơn.',
      );
    }
  }

  void _showSightings(Json alert) {
    final reports = bloc.repository.sightings(alert['id'].toString());
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Tin báo về ${alert['pet']?['name'] ?? 'bé'}'),
        content: SizedBox(
          width: 460,
          height: 360,
          child: FutureBuilder<List<Json>>(
            future: reports,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text('Không tải được tin báo: ${snapshot.error}');
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.data!.isEmpty) {
                return const Center(child: Text('Chưa có tin báo đã thấy.'));
              }
              return ListView.builder(
                itemCount: snapshot.data!.length,
                itemBuilder: (context, index) {
                  final report = snapshot.data![index];
                  final latitude = report['latitude'];
                  final longitude = report['longitude'];
                  final distance = _sightingDistanceMeters(alert, report);
                  return Card(
                    child: Column(
                      children: [
                        ListTile(
                          title: Text(
                            report['reporter']?['fullName'] ?? 'Người báo',
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  report['note']
                                              ?.toString()
                                              .trim()
                                              .isNotEmpty ==
                                          true
                                      ? report['note'].toString()
                                      : 'Người báo chưa thêm ghi chú',
                                ),
                                if (distance != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'Cách vị trí báo lạc ${_distanceLabel(distance)}',
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 4),
                                Text('GPS: $latitude, $longitude'),
                              ],
                            ),
                          ),
                          isThreeLine: true,
                          trailing: report['photoUrl'] == null
                              ? null
                              : SizedBox(
                                  width: 52,
                                  height: 52,
                                  child: _photo(report['photoUrl'], 52),
                                ),
                        ),
                        TextButton.icon(
                          onPressed: () {
                            Navigator.pop(dialogContext);
                            _startChat(
                              report['reporterId'].toString(),
                              name: report['reporter']?['fullName']?.toString(),
                            );
                          },
                          icon: const Icon(Icons.chat_bubble_outline),
                          label: const Text('Nhắn người báo đã thấy'),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: '$latitude, $longitude'),
                              );
                              if (!dialogContext.mounted) return;
                              ScaffoldMessenger.of(dialogContext).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Đã sao chép tọa độ nơi nhìn thấy.',
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.copy_outlined),
                            label: const Text('Sao chép tọa độ'),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  Widget _rooms(AppState s) {
    final query = roomQuery.trim().toLowerCase();
    final rooms = s.list('rooms').where((room) {
      if (query.isEmpty) return true;
      return '${room['name'] ?? ''} ${room['lastMessage'] ?? ''}'
          .toLowerCase()
          .contains(query);
    }).toList();
    if (kIsWeb && MediaQuery.sizeOf(context).width >= 900) {
      final active = selectedRoom == null
          ? s.list('rooms').firstOrNull
          : (s
                    .list('rooms')
                    .where((room) => room['id'] == selectedRoom!['id'])
                    .firstOrNull ??
                selectedRoom);
      return Row(
        children: [
          SizedBox(
            width: 320,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 18, 16, 12),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Tin nhắn',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Tin nhắn mới',
                        onPressed: _composeChat,
                        icon: const Icon(Icons.edit_square),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: _roomSearchField(),
                ),
                const Divider(height: 1),
                Expanded(
                  child: rooms.isEmpty
                      ? const Center(child: Text('Không tìm thấy hội thoại'))
                      : ListView.builder(
                          itemCount: rooms.length,
                          itemBuilder: (context, index) {
                            final room = rooms[index];
                            return ListTile(
                              selected: active?['id'] == room['id'],
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 7,
                              ),
                              leading: _roomAvatar(room),
                              title: Text(
                                room['name'] ?? 'Người bạn Petie',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                _roomPreview(room, s),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: _unreadBadge(room),
                              onTap: () => setState(() => selectedRoom = room),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          VerticalDivider(width: 1, color: Theme.of(context).dividerColor),
          Expanded(
            child: active == null
                ? const Center(
                    child: Text('Chọn một cuộc trò chuyện để bắt đầu'),
                  )
                : ChatPage(
                    key: ValueKey(active['id']),
                    repository: bloc.repository,
                    room: active,
                    onOpenPost: (id) => _openPostNotification(id, inline: true),
                  ),
          ),
        ],
      );
    }
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Tin nhắn',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: 'Tin nhắn mới',
                onPressed: _composeChat,
                icon: const Icon(Icons.edit_square),
              ),
              IconButton(
                tooltip: 'Làm mới tin nhắn',
                onPressed: () => bloc.add(LoadApp()),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _roomSearchField(),
          const SizedBox(height: 8),
          ...rooms.map(
            (r) => ListTile(
              contentPadding: const EdgeInsets.symmetric(vertical: 7),
              leading: _roomAvatar(r),
              title: Text(
                r['name']?.toString() ?? 'Người bạn Petie',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: (r['unreadCount'] as num? ?? 0) > 0
                      ? FontWeight.w800
                      : FontWeight.w500,
                ),
              ),
              subtitle: Text(
                _roomPreview(r, s),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_roomTime(r['lastMessageAt'])),
                  ?_unreadBadge(r),
                ],
              ),
              onTap: () => _chat(r),
            ),
          ),
          if (rooms.isEmpty)
            _empty(
              query.isEmpty
                  ? 'Mở một báo cáo SOS để liên hệ chủ thú cưng.'
                  : 'Không tìm thấy hội thoại phù hợp.',
            ),
        ],
      ),
    );
  }

  Widget _roomAvatar(Json room) {
    final avatar = room['avatarUrl']?.toString();
    return CircleAvatar(
      radius: 26,
      backgroundColor: coral.withValues(alpha: .18),
      backgroundImage: avatar != null && avatar.isNotEmpty
          ? NetworkImage(publicMediaUrl(avatar))
          : null,
      child: avatar == null || avatar.isEmpty
          ? const Icon(Icons.pets_rounded, color: coral)
          : null,
    );
  }

  String _roomPreview(Json room, AppState state) {
    final message = room['lastMessage']?.toString() ?? '';
    if (message.isEmpty) return 'Bắt đầu trò chuyện';
    final myId = (state.data['profile'] as Map?)?['id']?.toString();
    return myId != null && room['lastMessageSenderId']?.toString() == myId
        ? 'Bạn: $message'
        : message;
  }

  String _roomTime(Object? value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (date == null) return '';
    final now = DateTime.now();
    if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day) {
      return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    }
    return '${date.day}/${date.month}';
  }

  Widget? _unreadBadge(Json room) {
    final count = (room['unreadCount'] as num?)?.toInt() ?? 0;
    if (count <= 0) return null;
    return CircleAvatar(
      radius: 11,
      backgroundColor: coral,
      child: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(color: Colors.white, fontSize: 10),
      ),
    );
  }

  int _unreadTotal(AppState state) => state
      .list('rooms')
      .fold<int>(
        0,
        (total, room) => total + ((room['unreadCount'] as num?)?.toInt() ?? 0),
      );

  int _unreadNotifications(AppState state) =>
      (state.data['unreadNotificationCount'] as num?)?.toInt() ??
      state
          .list('notifications')
          .where((item) => item['readAt'] == null)
          .length;

  Widget _roomSearchField() => TextField(
    controller: roomSearchController,
    onChanged: (value) => setState(() => roomQuery = value),
    decoration: InputDecoration(
      hintText: 'Tìm cuộc trò chuyện',
      prefixIcon: const Icon(Icons.search_rounded),
      suffixIcon: roomQuery.isEmpty
          ? null
          : IconButton(
              tooltip: 'Xóa tìm kiếm',
              icon: const Icon(Icons.close_rounded),
              onPressed: () {
                roomSearchController.clear();
                setState(() => roomQuery = '');
              },
            ),
    ),
  );

  void _chat(Json room) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => ChatPage(
        repository: bloc.repository,
        room: room,
        onOpenPost: (id) => _openPostNotification(id, inline: false),
      ),
    ),
  );
  Widget _empty(String text) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 40),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1D1A1D) : const Color(0xFFFFF7FA),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: isDark ? const Color(0xFF41363E) : const Color(0xFFF4DCE8),
          ),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [instaPurple, coral, instaOrange],
                ),
              ),
              child: const Icon(
                Icons.pets_rounded,
                size: 36,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Chưa có gì ở đây',
              style: TextStyle(
                color: isDark ? Colors.white : const Color(0xFF2A2026),
                fontWeight: FontWeight.w900,
                fontSize: 19,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF8A7B83), height: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeading(
    String title,
    String subtitle,
    IconData icon, {
    bool emergency = false,
  }) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(18),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: emergency
            ? const [Color(0xFFFF416C), Color(0xFFFF7A59)]
            : const [Color(0xFFFFF1F7), Color(0xFFFFF7F0)],
      ),
    ),
    child: Row(
      children: [
        Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: emergency
                ? Colors.white.withValues(alpha: .2)
                : Colors.white,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: emergency ? Colors.white : coral),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: emergency ? Colors.white : Colors.black87,
                  fontSize: 23,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: TextStyle(
                  color: emergency
                      ? Colors.white.withValues(alpha: .9)
                      : const Color(0xFF777777),
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  void _comments(Json post) {
    final comments = List<Json>.from(post['comments'] as List? ?? []);
    final controller = TextEditingController();
    final commentFocus = FocusNode();
    final commentsScrollController = ScrollController();
    final isWide = MediaQuery.sizeOf(context).width >= 760;
    var isSendingComment = false;
    var loadingComments = false;
    var loadedComments = false;
    var requestedComments = false;
    String? commentsCursor;
    String? commentsError;
    String? replyingTo;
    String? replyingMention;
    String? replyingId;
    final pendingLikes = <String>{};

    Future<void> loadComments(
      BuildContext overlayContext,
      StateSetter setPanelState, {
      bool more = false,
    }) async {
      if (loadingComments) return;
      setPanelState(() {
        loadingComments = true;
        commentsError = null;
      });
      try {
        final page = await bloc.repository.comments(
          post['id'].toString(),
          cursor: more ? commentsCursor : null,
        );
        if (!overlayContext.mounted) return;
        setPanelState(() {
          final items = List<Json>.from(page['items'] as List);
          if (!more) comments.clear();
          final knownIds = comments.map((item) => item['id']).toSet();
          comments.addAll(items.where((item) => knownIds.add(item['id'])));
          commentsCursor = page['nextCursor']?.toString();
          loadedComments = true;
        });
      } catch (_) {
        if (!overlayContext.mounted) return;
        setPanelState(() => commentsError = 'Không tải được bình luận.');
      } finally {
        if (overlayContext.mounted) {
          setPanelState(() => loadingComments = false);
        }
      }
    }

    Widget requestComments(
      BuildContext overlayContext,
      StateSetter setPanelState,
    ) {
      if (!requestedComments) {
        requestedComments = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (overlayContext.mounted) {
            loadComments(overlayContext, setPanelState);
          }
        });
      }
      return const SizedBox.shrink();
    }

    String commentAge(dynamic value) {
      final createdAt = DateTime.tryParse(value?.toString() ?? '');
      if (createdAt == null) return '1 ngày trước';
      final age = DateTime.now().difference(createdAt.toLocal());
      if (age.isNegative || age.inMinutes < 1) return 'Vừa xong';
      if (age.inHours < 1) return '${age.inMinutes} phút trước';
      if (age.inDays < 1) return '${age.inHours} giờ trước';
      return '${age.inDays} ngày trước';
    }

    Future<void> send(
      BuildContext overlayContext,
      StateSetter setPanelState,
    ) async {
      final content = controller.text.trim();
      if (content.isEmpty ||
          isSendingComment ||
          (loadingComments && !loadedComments)) {
        return;
      }
      setPanelState(() => isSendingComment = true);
      try {
        final added = await bloc.repository.addComment(
          post['id'].toString(),
          content,
          parentId: replyingId,
        );
        bloc.add(LoadApp());
        if (!overlayContext.mounted) return;
        comments.add({
          ...added,
          'likedByMe': false,
          'likeCount': 0,
          'user':
              added['user'] ??
              {
                'id': bloc.repository.userId,
                'fullName': bloc.state.data['profile']?['fullName'] ?? 'Bạn',
                'avatarUrl': bloc.state.data['profile']?['avatarUrl'],
              },
        });
        controller.clear();
        setPanelState(() {
          isSendingComment = false;
          replyingTo = null;
          replyingMention = null;
          replyingId = null;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (commentsScrollController.hasClients) {
            commentsScrollController.animateTo(
              commentsScrollController.position.maxScrollExtent,
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOut,
            );
          }
        });
      } catch (error) {
        if (overlayContext.mounted) {
          setPanelState(() => isSendingComment = false);
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Không thể đăng bình luận. Hãy thử lại.'),
            ),
          );
        }
      }
    }

    Future<void> toggleCommentLike(
      Json item,
      BuildContext overlayContext,
      StateSetter setPanelState,
    ) async {
      final id = item['id']?.toString();
      if (id == null || !pendingLikes.add(id)) return;
      setPanelState(() {});
      try {
        final result = await bloc.repository.toggleCommentLike(
          post['id'].toString(),
          id,
        );
        if (!overlayContext.mounted) return;
        setPanelState(() {
          item['likedByMe'] = result['liked'] == true;
          item['likeCount'] = result['likeCount'];
        });
        bloc.add(LoadApp());
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Không thể thích bình luận. Hãy thử lại.'),
            ),
          );
        }
      } finally {
        pendingLikes.remove(id);
        if (overlayContext.mounted) setPanelState(() {});
      }
    }

    void insertEmoji(String emoji, StateSetter setPanelState) {
      final value = controller.value;
      final start = value.selection.isValid
          ? value.selection.start
          : value.text.length;
      final end = value.selection.isValid
          ? value.selection.end
          : value.text.length;
      final text = value.text.replaceRange(start, end, emoji);
      controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: start + emoji.length),
      );
      setPanelState(() {});
    }

    void replyTo(Json item, StateSetter setPanelState) {
      final name = item['user']?['fullName']?.toString().trim() ?? 'Bạn';
      final mention = '@${name.toLowerCase().replaceAll(RegExp(r'\s+'), '.')} ';
      final remaining =
          replyingMention != null &&
              controller.text.startsWith(replyingMention!)
          ? controller.text.substring(replyingMention!.length)
          : controller.text;
      setPanelState(() {
        replyingTo = name;
        replyingMention = mention;
        replyingId = item['id']?.toString();
      });
      controller.value = TextEditingValue(
        text: '$mention$remaining',
        selection: TextSelection.collapsed(offset: mention.length),
      );
      commentFocus.requestFocus();
    }

    List<Json> threadedComments() {
      final ids = comments.map((item) => item['id']?.toString()).toSet();
      final children = <String, List<Json>>{};
      final roots = <Json>[];
      for (final item in comments) {
        final parentId = item['parentId']?.toString();
        if (parentId == null || !ids.contains(parentId)) {
          roots.add(item);
        } else {
          children.putIfAbsent(parentId, () => []).add(item);
        }
      }
      final ordered = <Json>[];
      final visited = <String>{};
      void addBranch(Json item) {
        final id = item['id']?.toString();
        if (id == null || !visited.add(id)) return;
        ordered.add(item);
        for (final reply in children[id] ?? <Json>[]) {
          addBranch(reply);
        }
      }

      for (final root in roots) {
        addBranch(root);
      }
      for (final item in comments) {
        addBranch(item);
      }
      return ordered;
    }

    Widget panel(BuildContext overlayContext) => Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.viewInsetsOf(overlayContext).bottom + 16,
      ),
      child: StatefulBuilder(
        builder: (context, setPanelState) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            requestComments(overlayContext, setPanelState),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Bình luận',
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w900),
                ),
                IconButton(
                  tooltip: 'Đóng bình luận',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.of(overlayContext).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () =>
                      _openPostAuthor(post, overlayContext: overlayContext),
                  child: CircleAvatar(
                    radius: 17,
                    backgroundColor: coral.withValues(alpha: .14),
                    child: ClipOval(
                      child: _photo(post['author']?['avatarUrl'], 34),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    onTap: () =>
                        _openPostAuthor(post, overlayContext: overlayContext),
                    child: Text(
                      post['author']?['fullName'] ?? 'Bạn',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                Text(
                  '${post['likeCount'] ?? 0} lượt thích',
                  style: TextStyle(
                    color: Theme.of(context).hintColor,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            if ((post['caption'] ?? '').toString().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${post['author']?['fullName'] ?? 'Bạn'}  ',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      TextSpan(
                        text: post['caption'],
                        style: TextStyle(color: Theme.of(context).hintColor),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 10),
            if (commentsError != null)
              TextButton.icon(
                onPressed: loadingComments
                    ? null
                    : () => loadComments(
                        overlayContext,
                        setPanelState,
                        more: loadedComments,
                      ),
                icon: const Icon(Icons.refresh_rounded),
                label: Text('$commentsError Thử lại'),
              ),
            Expanded(
              child: loadingComments && !loadedComments
                  ? const Center(child: CircularProgressIndicator())
                  : comments.isEmpty
                  ? const Center(
                      child: Text('Chưa có bình luận. Hãy mở lời đầu tiên 🐾'),
                    )
                  : ListView.builder(
                      controller: commentsScrollController,
                      itemCount:
                          threadedComments().length +
                          (commentsCursor == null ? 0 : 1),
                      itemBuilder: (_, index) {
                        final ordered = threadedComments();
                        if (index == ordered.length) {
                          return Center(
                            child: TextButton(
                              onPressed: loadingComments
                                  ? null
                                  : () => loadComments(
                                      overlayContext,
                                      setPanelState,
                                      more: true,
                                    ),
                              child: loadingComments
                                  ? const CircularProgressIndicator()
                                  : const Text('Xem thêm bình luận'),
                            ),
                          );
                        }
                        final item = ordered[index];
                        return Padding(
                          padding: EdgeInsets.fromLTRB(
                            item['parentId'] == null ? 0 : 30,
                            10,
                            0,
                            10,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => _openPostAuthor({
                                  'authorId':
                                      item['userId'] ?? item['user']?['id'],
                                  'author': item['user'],
                                }, overlayContext: overlayContext),
                                child: CircleAvatar(
                                  radius: 17,
                                  backgroundColor: coral.withValues(alpha: .14),
                                  child: ClipOval(
                                    child: _photo(_commentAvatarUrl(item), 34),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 11),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(
                                            text:
                                                '${item['user']?['fullName'] ?? 'Bạn'}  ',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                            ),
                                            recognizer: TapGestureRecognizer()
                                              ..onTap = () => _openPostAuthor(
                                                {
                                                  'authorId':
                                                      item['userId'] ??
                                                      item['user']?['id'],
                                                  'author': item['user'],
                                                },
                                                overlayContext: overlayContext,
                                              ),
                                          ),
                                          TextSpan(text: item['content'] ?? ''),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Row(
                                      children: [
                                        Text(
                                          commentAge(item['createdAt']),
                                          style: TextStyle(
                                            color: Theme.of(context).hintColor,
                                            fontSize: 11,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        InkWell(
                                          onTap: () =>
                                              replyTo(item, setPanelState),
                                          child: const Text(
                                            'Trả lời',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                children: [
                                  IconButton(
                                    onPressed:
                                        pendingLikes.contains(
                                          item['id']?.toString(),
                                        )
                                        ? null
                                        : () => toggleCommentLike(
                                            item,
                                            overlayContext,
                                            setPanelState,
                                          ),
                                    icon: Icon(
                                      item['likedByMe'] == true
                                          ? Icons.favorite
                                          : Icons.favorite_border,
                                      size: 17,
                                      color: item['likedByMe'] == true
                                          ? coral
                                          : Theme.of(context).hintColor,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    tooltip: item['likedByMe'] == true
                                        ? 'Bỏ thích bình luận'
                                        : 'Thích bình luận',
                                  ),
                                  if ((item['likeCount'] as num? ?? 0) > 0)
                                    Text(
                                      '${item['likeCount']}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Theme.of(context).hintColor,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            if (replyingTo != null)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Đang trả lời $replyingTo',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).hintColor,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Hủy trả lời',
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      if (replyingMention != null &&
                          controller.text.startsWith(replyingMention!)) {
                        controller.text = controller.text.substring(
                          replyingMention!.length,
                        );
                      }
                      setPanelState(() {
                        replyingTo = null;
                        replyingMention = null;
                        replyingId = null;
                      });
                    },
                    icon: const Icon(Icons.close_rounded, size: 17),
                  ),
                ],
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: ['❤️', '😂', '😍', '🥹', '👏', '🐾']
                  .map(
                    (emoji) => Tooltip(
                      message: 'Thêm $emoji',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => insertEmoji(emoji, setPanelState),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          child: Text(
                            emoji,
                            style: const TextStyle(fontSize: 20),
                          ),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: controller,
                    focusNode: commentFocus,
                    minLines: 1,
                    maxLines: 3,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => send(overlayContext, setPanelState),
                    decoration: const InputDecoration(
                      hintText: 'Bình luận…',
                      prefixIcon: Icon(Icons.sentiment_satisfied_alt_outlined),
                    ),
                  ),
                ),
                TextButton(
                  onPressed:
                      isSendingComment || (loadingComments && !loadedComments)
                      ? null
                      : () => send(overlayContext, setPanelState),
                  child: isSendingComment
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Đăng'),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    if (isWide) {
      showDialog<void>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: .72),
        builder: (overlayContext) => Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 40,
            vertical: 28,
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: 1040,
            height: MediaQuery.sizeOf(context).height * .84,
            child: Row(
              children: [
                Expanded(
                  flex: 11,
                  child: (post['mediaUrls'] as List? ?? []).isEmpty
                      ? const ColoredBox(
                          color: Color(0xFF171717),
                          child: Center(
                            child: Icon(Icons.pets, size: 52, color: coral),
                          ),
                        )
                      : _PostCarousel(
                          key: ValueKey('comment-photos-${post['id']}'),
                          urls: (post['mediaUrls'] as List)
                              .map((url) => url.toString())
                              .toList(),
                          photoBuilder: (url) => _photo(url, double.infinity),
                        ),
                ),
                Expanded(flex: 8, child: panel(overlayContext)),
              ],
            ),
          ),
        ),
      ).whenComplete(() {
        controller.dispose();
        commentFocus.dispose();
        commentsScrollController.dispose();
      });
    } else {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (overlayContext) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .78,
            child: panel(overlayContext),
          ),
        ),
      ).whenComplete(() {
        controller.dispose();
        commentFocus.dispose();
        commentsScrollController.dispose();
      });
    }
  }

  void _showStoryArchive(Json pet) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * .7,
          child: FutureBuilder<List<Json>>(
            future: bloc.repository.storyArchive(pet['id'].toString()),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(child: Text('Không tải được kho tin.'));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final stories = snapshot.data!;
              return StatefulBuilder(
                builder: (context, updateSheet) => ListView(
                  children: [
                    const ListTile(title: Text('Kho tin · Tin nổi bật')),
                    if (stories.isEmpty)
                      const ListTile(title: Text('Chưa có tin gắn với bé.')),
                    for (final story in stories)
                      ListTile(
                        leading: CircleAvatar(
                          child: ClipOval(
                            child: _photo(
                              (story['mediaUrls'] as List).first,
                              44,
                            ),
                          ),
                        ),
                        title: Text(
                          story['caption']?.toString().isNotEmpty == true
                              ? story['caption'].toString()
                              : 'Khoảnh khắc của ${pet['name']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(story['createdAt']?.toString() ?? ''),
                        trailing: Icon(
                          (pet['highlightPostIds'] as List? ?? const [])
                                  .contains(story['id'])
                              ? Icons.star
                              : Icons.star_border,
                        ),
                        onTap: () async {
                          final ids =
                              (pet['highlightPostIds'] as List? ?? const [])
                                  .map((id) => id.toString())
                                  .toSet();
                          final id = story['id'].toString();
                          if (!ids.remove(id)) ids.add(id);
                          try {
                            await bloc.repository.updatePet(
                              pet['id'].toString(),
                              {'highlightPostIds': ids.toList()},
                            );
                            pet['highlightPostIds'] = ids.toList();
                            if (context.mounted) updateSheet(() {});
                            if (mounted) setState(() {});
                          } catch (error) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Không lưu được Tin nổi bật: $error',
                                  ),
                                ),
                              );
                            }
                          }
                        },
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  void _editPet(Json p) => _form(
    'Chỉnh sửa ${p['name']}',
    {
      'name': 'Tên thú cưng',
      'breed': 'Giống',
      'avatarUrl': 'Ảnh đại diện (https://)',
      'bio': 'Giới thiệu',
      'birthday': 'Ngày sinh (YYYY-MM-DD)',
      'weightKg': 'Cân nặng (kg)',
    },
    (v) => bloc.add(
      Mutate(
        (r) => r.updatePet(p['id'], {
          ...v,
          if ((v['weightKg'] as String?)?.isNotEmpty ?? false)
            'weightKg': double.parse(v['weightKg']),
        }),
      ),
    ),
    optional: {'breed', 'avatarUrl', 'bio', 'birthday', 'weightKg'},
    numeric: {'weightKg'},
    initial: {
      'name': p['name'] ?? '',
      'breed': p['breed'] ?? '',
      'avatarUrl': p['avatarUrl'] ?? '',
      'bio': p['bio'] ?? '',
      'birthday': p['birthday'] ?? '',
      'weightKg': p['weightKg']?.toString() ?? '',
    },
  );

  void _create(AppState s) {
    final pets = s.list('pets');
    if (tab == 0) {
      _createPost(pets);
    }
    if (tab == 1) {
      _form(
        'Thêm bạn nhỏ',
        {
          'name': 'Tên thú cưng',
          'breed': 'Giống',
          'avatarUrl': 'Đường dẫn ảnh (https://)',
          'bio': 'Giới thiệu',
          'birthday': 'Ngày sinh (YYYY-MM-DD)',
        },
        (v) => bloc.add(
          Mutate(
            (r) => r.create('pets', {
              ...v,
              'species': v['species'],
              'gender': v['gender'],
            }),
          ),
        ),
        optional: {'avatarUrl', 'bio', 'birthday'},
        choices: {
          'species': ['DOG', 'CAT', 'BIRD', 'REPTILE', 'OTHER'],
          'gender': ['MALE', 'FEMALE', 'NEUTERED'],
        },
      );
    }
    if ((tab == 2 || tab == 3) && pets.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Hãy thêm thú cưng trước.')));
      return;
    }
    if (tab == 2) {
      _createSos(pets);
    }
    if (tab == 3) {
      _form(
        'Thêm lịch sử y tế',
        {
          'title': 'Tên dịch vụ',
          'clinicName': 'Phòng khám',
          'performedAt': 'Ngày thực hiện (YYYY-MM-DD)',
          'nextDueDate': 'Ngày nhắc lại (YYYY-MM-DD)',
          'notes': 'Ghi chú',
          'attachmentUrl': 'Ảnh đính kèm',
        },
        (v) {
          final id = v.remove('petId');
          final attachment = v.remove('attachmentUrl');
          bloc.add(
            Mutate(
              (r) => r.create('pets/$id/medical', {
                ...v,
                'attachmentUrls': attachment == null || attachment.isEmpty
                    ? <String>[]
                    : [attachment],
              }),
            ),
          );
        },
        optional: {'clinicName', 'nextDueDate', 'notes', 'attachmentUrl'},
        choices: {
          'petId': pets.map((p) => p['id'].toString()).toList(),
          'logType': ['VACCINATION', 'DEWORMING', 'CHECKUP', 'SURGERY'],
        },
        labels: {for (final p in pets) p['id']: p['name']},
      );
    }
  }

  Future<void> _createPost(List<Json> pets, {bool story = false}) async {
    if (story && pets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Thêm thú cưng vào hồ sơ trước khi đăng tin.'),
        ),
      );
      return;
    }
    final captionController = TextEditingController();
    final pickedImages = <XFile>[];
    final previewBytes = <Uint8List>[];
    XFile? pickedVideo;
    Uint8List? videoBytes;
    final formKey = GlobalKey<FormState>();
    var saving = false;
    var selectedPetId = selectedPet ?? pets.firstOrNull?['id']?.toString();
    String? errorMessage;

    Future<void> pickImages(StateSetter updateDialog) async {
      try {
        final remaining = 10 - pickedImages.length;
        if (remaining <= 0) return;
        final images = await ImagePicker().pickMultiImage(
          limit: remaining,
          maxWidth: 1600,
          imageQuality: 85,
        );
        if (images.isEmpty) return;
        final accepted = images.take(remaining).toList();
        final bytes = await Future.wait(
          accepted.map((image) => image.readAsBytes()),
        );
        updateDialog(() {
          pickedVideo = null;
          videoBytes = null;
          pickedImages.addAll(accepted);
          previewBytes.addAll(bytes);
          errorMessage = null;
        });
      } catch (error) {
        updateDialog(() => errorMessage = 'Không đọc được ảnh: $error');
      }
    }

    Future<void> pickVideo(StateSetter updateDialog) async {
      try {
        final video = await ImagePicker().pickVideo(
          source: ImageSource.gallery,
          maxDuration: const Duration(seconds: 60),
        );
        if (video == null) return;
        if (video.name.split('.').last.toLowerCase() != 'mp4') {
          updateDialog(() => errorMessage = 'Chỉ hỗ trợ video MP4.');
          return;
        }
        final bytes = await video.readAsBytes();
        if (bytes.length > 25 * 1024 * 1024) {
          updateDialog(() => errorMessage = 'Video MP4 cần nhỏ hơn 25 MB.');
          return;
        }
        updateDialog(() {
          pickedImages.clear();
          previewBytes.clear();
          pickedVideo = video;
          videoBytes = bytes;
          errorMessage = null;
        });
      } catch (error) {
        updateDialog(() => errorMessage = 'Không đọc được video: $error');
      }
    }

    final composerRoute = DialogRoute<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, updateDialog) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 24,
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [instaPurple, coral, instaOrange],
                  ),
                ),
                child: const Icon(
                  Icons.pets_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(story ? 'Đăng tin 24 giờ' : 'Chia sẻ khoảnh khắc'),
              ),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: captionController,
                      maxLines: 3,
                      maxLength: 2200,
                      decoration: const InputDecoration(
                        hintText: 'Hôm nay bé có gì vui?',
                        alignLabelWithHint: true,
                      ),
                    ),
                    if (pets.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: selectedPetId,
                        decoration: const InputDecoration(
                          labelText: 'Gắn với thú cưng',
                          prefixIcon: Icon(Icons.pets_rounded),
                        ),
                        items: pets
                            .map(
                              (pet) => DropdownMenuItem<String>(
                                value: pet['id'].toString(),
                                child: Text(
                                  pet['name']?.toString() ?? 'Thú cưng',
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (value) => selectedPetId = value,
                      ),
                    ],
                    const SizedBox(height: 14),
                    if (previewBytes.isNotEmpty) ...[
                      SizedBox(
                        height: 190,
                        child: PageView.builder(
                          itemCount: previewBytes.length,
                          itemBuilder: (context, index) => ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Image.memory(
                                  previewBytes[index],
                                  fit: BoxFit.cover,
                                ),
                                Positioned(
                                  top: 8,
                                  right: 8,
                                  child: IconButton.filledTonal(
                                    tooltip: 'Bỏ ảnh này',
                                    onPressed: saving
                                        ? null
                                        : () => updateDialog(() {
                                            pickedImages.removeAt(index);
                                            previewBytes.removeAt(index);
                                          }),
                                    icon: const Icon(Icons.close_rounded),
                                  ),
                                ),
                                if (previewBytes.length > 1)
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 10,
                                    child: Center(
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: Colors.black54,
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 5,
                                          ),
                                          child: Text(
                                            '${index + 1} / ${previewBytes.length}',
                                            style: const TextStyle(
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (pickedVideo != null) ...[
                      ListTile(
                        leading: const Icon(
                          Icons.play_circle_fill_rounded,
                          color: coral,
                        ),
                        title: Text(
                          pickedVideo!.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: const Text('Video MP4 đã chọn'),
                        trailing: IconButton(
                          tooltip: 'Bỏ video',
                          onPressed: saving
                              ? null
                              : () => updateDialog(() {
                                  pickedVideo = null;
                                  videoBytes = null;
                                }),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ),
                    ],
                    OutlinedButton.icon(
                      onPressed:
                          saving ||
                              pickedVideo != null ||
                              pickedImages.length >= 10
                          ? null
                          : () => pickImages(updateDialog),
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: Text(
                        pickedImages.isEmpty
                            ? 'Thêm ảnh'
                            : 'Thêm ảnh (${pickedImages.length}/10)',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: saving ? null : () => pickVideo(updateDialog),
                      icon: const Icon(Icons.video_library_outlined),
                      label: const Text('Thêm video MP4 (tối đa 25 MB)'),
                    ),
                    if (errorMessage != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        errorMessage!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                    if (saving) ...[
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(),
                      const SizedBox(height: 6),
                      const Text(
                        'Đang tải ảnh và đăng bài…',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('Hủy'),
            ),
            FilledButton.icon(
              onPressed: saving
                  ? null
                  : () async {
                      if (story &&
                          pickedImages.isEmpty &&
                          pickedVideo == null) {
                        updateDialog(
                          () => errorMessage =
                              'Tin cần ít nhất một ảnh hoặc video.',
                        );
                        return;
                      }
                      if (!story &&
                          captionController.text.trim().isEmpty &&
                          pickedImages.isEmpty &&
                          pickedVideo == null) {
                        updateDialog(
                          () =>
                              errorMessage = 'Thêm chú thích, ảnh hoặc video.',
                        );
                        return;
                      }
                      updateDialog(() {
                        saving = true;
                        errorMessage = null;
                      });
                      try {
                        final caption = captionController.text.trim();
                        final mediaUrls = <String>[];
                        for (var i = 0; i < pickedImages.length; i++) {
                          final file = pickedImages[i];
                          final extension = file.name
                              .split('.')
                              .last
                              .toLowerCase();
                          final allowed = {'jpeg', 'jpg', 'png', 'webp'};
                          mediaUrls.add(
                            await bloc.repository.uploadImage(
                              previewBytes[i],
                              allowed.contains(extension) ? extension : 'jpeg',
                            ),
                          );
                        }
                        if (videoBytes != null) {
                          mediaUrls.add(
                            await bloc.repository.uploadVideo(videoBytes!),
                          );
                        }
                        if (!mounted || !dialogContext.mounted) return;
                        await bloc.repository.create('posts', {
                          'caption': caption,
                          'mediaUrls': mediaUrls,
                          'petIds': [?selectedPetId],
                          'isStory': story,
                        });
                        if (!mounted || !dialogContext.mounted) return;
                        Navigator.pop(dialogContext, true);
                      } catch (error) {
                        if (!dialogContext.mounted) return;
                        updateDialog(() {
                          saving = false;
                          errorMessage = story
                              ? 'Chưa đăng được tin: $error'
                              : 'Chưa đăng được bài: $error';
                        });
                      }
                    },
              icon: const Icon(Icons.send_rounded),
              label: Text(story ? 'Đăng tin' : 'Chia sẻ'),
            ),
          ],
        ),
      ),
    );
    final didPost = await Navigator.of(
      context,
      rootNavigator: true,
    ).push(composerRoute);
    // A pop completes before the exit animation. Wait until the dialog's
    // overlay is gone before disposing its controller or refreshing the feed.
    await composerRoute.completed;
    captionController.dispose();
    if (didPost == true && mounted) bloc.add(LoadApp());
  }

  Widget _exploreView(AppState state) => ExplorePage(
    state: state,
    onPostSelected: _openExplorePost,
    repository: bloc.repository,
    onMessage: (user) => _startChat(
      user['id']?.toString() ?? '',
      name: user['fullName']?.toString(),
    ),
  );

  void _openExplore(AppState state) {
    if (_desktopWeb) {
      setState(() => tab = 5);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _exploreView(state)),
    );
  }

  void _openExplorePost(Json post) {
    if (!_desktopWeb) Navigator.pop(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openSelectedPost(post);
    });
  }

  Future<void> _createSos(List<Json> pets) async {
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đang lấy vị trí hiện tại của bạn…')),
      );
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Cần cấp quyền vị trí để tạo báo cáo SOS');
      }
      final position = await _getSosPosition();
      if (!mounted) return;
      _form(
        'Báo thú cưng thất lạc',
        {
          'lastSeenAddress': 'Khu vực nhìn thấy lần cuối',
          'contactPhone': 'Số liên hệ (giữ riêng tư)',
          'rewardAmount': 'Hậu tạ (đ)',
        },
        (value) => bloc.add(
          Mutate(
            (repository) => repository.create('sos', {
              ...value,
              'lostLatitude': position.latitude,
              'lostLongitude': position.longitude,
              'rewardAmount': double.parse(value['rewardAmount']),
            }),
          ),
        ),
        choices: {'petId': pets.map((pet) => pet['id'].toString()).toList()},
        labels: {for (final pet in pets) pet['id']: pet['name']},
        numeric: {'rewardAmount'},
        intro: 'Tin SOS sẽ đồng thời xuất hiện trên bảng tin để cộng đồng dễ thấy. Nhập địa chỉ hoặc mốc dễ nhận biết; vị trí GPS chính xác và số điện thoại không hiển thị công khai.',
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  void _form(
    String title,
    Map<String, String> fields,
    void Function(Json) save, {
    Set<String> optional = const {},
    Set<String> numeric = const {},
    Map<String, List<String>> choices = const {},
    Map<String, String> labels = const {},
    Map<String, dynamic> initial = const {},
    Map<String, String> hints = const {},
    String? intro,
  }) {
    final key = GlobalKey<FormState>();
    final controllers = {
      for (final name in fields.keys)
        name: TextEditingController(text: initial[name]?.toString() ?? ''),
    };
    final values = <String, dynamic>{
      for (final e in choices.entries) e.key: e.value.first,
    };
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [instaPurple, coral, instaOrange],
                ),
              ),
              child: const Icon(
                Icons.pets_rounded,
                size: 20,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(title)),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Form(
              key: key,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (intro != null && intro.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(intro),
                    ),
                  ...choices.entries.map(
                    (e) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: DropdownButtonFormField<String>(
                        initialValue: e.value.first,
                        decoration: InputDecoration(
                          labelText: {
                            'petId': 'Thú cưng',
                            'species': 'Loài',
                            'gender': 'Giới tính',
                            'logType': 'Loại hồ sơ',
                          }[e.key],
                        ),
                        items: e.value
                            .map(
                              (v) => DropdownMenuItem(
                                value: v,
                                child: Text(labels[v] ?? v),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => values[e.key] = v,
                      ),
                    ),
                  ),
                  ...fields.entries.map(
                    (e) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: TextFormField(
                        controller: controllers[e.key],
                        readOnly: e.key == 'attachmentUrl',
                        decoration: InputDecoration(
                          labelText: e.value,
                          helperText: e.key == 'attachmentUrl'
                              ? 'Chọn ảnh giấy khám hoặc hóa đơn từ thiết bị'
                              : hints[e.key] ??
                                    (e.key == 'lastSeenAddress'
                                        ? 'Ghi phường/xã, đường hoặc mốc dễ nhận ra; không nhập số nhà nếu muốn giữ riêng tư.'
                                        : null),
                          suffixIcon:
                              (e.key == 'mediaUrl' ||
                                  e.key == 'avatarUrl' ||
                                  e.key == 'attachmentUrl' ||
                                  e.key == 'photoUrl')
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (e.key == 'attachmentUrl')
                                      IconButton(
                                        tooltip: 'Xóa ảnh đính kèm',
                                        icon: const Icon(Icons.close),
                                        onPressed: () =>
                                            controllers[e.key]!.clear(),
                                      ),
                                    IconButton(
                                      tooltip: 'Chọn ảnh từ thư viện',
                                      icon: const Icon(
                                        Icons.photo_library_outlined,
                                      ),
                                      onPressed: () async {
                                        try {
                                          final image = await ImagePicker()
                                              .pickImage(
                                                source: ImageSource.gallery,
                                                maxWidth: 1600,
                                                imageQuality: 85,
                                              );
                                          if (image == null) return;
                                          final bytes = await image
                                              .readAsBytes();
                                          final url = e.key == 'attachmentUrl'
                                              ? await bloc.repository
                                                    .uploadMedicalAttachment(
                                                      bytes,
                                                      'jpeg',
                                                    )
                                              : await bloc.repository
                                                    .uploadImage(bytes, 'jpeg');
                                          controllers[e.key]!.text = url;
                                        } catch (error) {
                                          if (mounted) {
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  'Không tải được ảnh: $error',
                                                ),
                                              ),
                                            );
                                          }
                                        }
                                      },
                                    ),
                                  ],
                                )
                              : null,
                        ),
                        obscureText: e.key == 'password',
                        minLines: e.key == 'lastSeenAddress' ? 2 : 1,
                        maxLines:
                            e.key == 'caption' || e.key == 'lastSeenAddress'
                            ? 3
                            : 1,
                        textCapitalization: e.key == 'lastSeenAddress'
                            ? TextCapitalization.sentences
                            : TextCapitalization.none,
                        keyboardType: numeric.contains(e.key)
                            ? const TextInputType.numberWithOptions(
                                decimal: true,
                                signed: true,
                              )
                            : TextInputType.text,
                        validator: (v) {
                          if ((v ?? '').trim().isEmpty) {
                            return optional.contains(e.key)
                                ? null
                                : 'Vui lòng nhập thông tin';
                          }
                          if (numeric.contains(e.key)) {
                            final n = double.tryParse(v!);
                            if (n == null ||
                                !n.isFinite ||
                                (e.key == 'lostLatitude'
                                    ? n.abs() > 90
                                    : e.key == 'lostLongitude'
                                    ? n.abs() > 180
                                    : n < 0)) {
                              return 'Giá trị không hợp lệ';
                            }
                          }
                          if (e.key.endsWith('Date') ||
                              e.key == 'performedAt' ||
                              e.key == 'birthday') {
                            if (DateTime.tryParse(v!) == null) {
                              return 'Dùng định dạng YYYY-MM-DD';
                            }
                          }
                          if ((e.key == 'mediaUrl' ||
                                  e.key == 'avatarUrl' ||
                                  e.key == 'attachmentUrl' ||
                                  e.key == 'photoUrl') &&
                              !v!.startsWith('https://') &&
                              !v.startsWith('data:image/') &&
                              !v.startsWith('http://')) {
                            return 'Ảnh cần đường dẫn HTTPS';
                          }
                          return null;
                        },
                        onSaved: (v) {
                          if ((v ?? '').trim().isNotEmpty ||
                              !optional.contains(e.key)) {
                            values[e.key] = v!.trim();
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) {
                key.currentState!.save();
                Navigator.pop(ctx);
                save(values);
              }
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
  }

  Widget _login() => Scaffold(
    body: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFF0F6), Color(0xFFFFF8F1), Color(0xFFF6EFFF)],
        ),
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(30),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [instaPurple, coral, instaOrange],
                        ),
                      ),
                      child: const Icon(
                        Icons.pets_rounded,
                        size: 52,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 22),
                    const Text(
                      'Chào mừng đến Petie',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Nơi những người yêu thú cưng gặp nhau.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF777777)),
                    ),
                    const SizedBox(height: 28),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          backgroundColor: coral,
                        ),
                        onPressed: () => _auth(false),
                        child: const Text('Đăng nhập'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => _auth(true),
                      child: const Text('Tạo tài khoản mới'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  void _auth(bool register) => _form(
    register ? 'Đăng ký' : 'Đăng nhập',
    {
      if (register) 'fullName': 'Họ và tên',
      'email': 'Email',
      'password': 'Mật khẩu (ít nhất 8 ký tự)',
    },
    (v) => bloc.add(
      Mutate((r) => r.authenticate(v['email'], v['password'], v['fullName'])),
    ),
  );
}

class ChatPage extends StatefulWidget {
  final PetRepository repository;
  final Json room;
  final ValueChanged<String>? onOpenPost;
  const ChatPage({
    super.key,
    required this.repository,
    required this.room,
    this.onOpenPost,
  });
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final controller = TextEditingController();
  final messagesController = ScrollController();
  List<Json> messages = [];
  String? olderCursor;
  bool loadedMessages = false;
  bool loadingOlder = false;
  String? error;
  String? pendingImageUrl;
  bool sending = false;
  bool uploadingImage = false;
  dynamic subscription;
  @override
  void initState() {
    super.initState();
    _load(forceScroll: true);
    subscription = widget.repository.events.listen((_) => _load());
  }

  Future<void> _load({bool forceScroll = false}) async {
    try {
      final page = await widget.repository.messagePage(widget.room['id']);
      final data = List<Json>.from(page['items'] as List).reversed.toList();
      if (!mounted) return;
      await widget.repository.markRoomRead(widget.room['id']);
      if (!mounted) return;
      context.read<AppBloc>().add(LoadApp());
      if (mounted) {
        final shouldScroll =
            forceScroll ||
            !messagesController.hasClients ||
            messagesController.position.maxScrollExtent -
                    messagesController.position.pixels <
                120;
        setState(() {
          if (!loadedMessages) {
            messages = data;
            olderCursor = page['nextCursor']?.toString();
            loadedMessages = true;
          } else {
            final latestIds = data.map((message) => message['id']).toSet();
            messages = [
              ...messages.where(
                (message) => !latestIds.contains(message['id']),
              ),
              ...data,
            ];
          }
          error = null;
        });
        if (shouldScroll) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (messagesController.hasClients) {
              messagesController.animateTo(
                messagesController.position.maxScrollExtent,
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOut,
              );
            }
          });
        }
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> _loadOlder() async {
    if (loadingOlder || olderCursor == null) return;
    setState(() => loadingOlder = true);
    try {
      final page = await widget.repository.messagePage(
        widget.room['id'],
        cursor: olderCursor,
      );
      if (!mounted) return;
      final beforeHeight = messagesController.hasClients
          ? messagesController.position.maxScrollExtent
          : 0.0;
      final beforeOffset = messagesController.hasClients
          ? messagesController.offset
          : 0.0;
      final knownIds = messages.map((message) => message['id']).toSet();
      final older = List<Json>.from(page['items'] as List).reversed
          .where((message) => knownIds.add(message['id']))
          .toList();
      setState(() {
        messages = [...older, ...messages];
        olderCursor = page['nextCursor']?.toString();
        error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (messagesController.hasClients) {
          messagesController.jumpTo(
            beforeOffset +
                messagesController.position.maxScrollExtent -
                beforeHeight,
          );
        }
      });
    } catch (_) {
      if (mounted) setState(() => error = 'Không tải được tin nhắn cũ.');
    } finally {
      if (mounted) setState(() => loadingOlder = false);
    }
  }

  Future<void> _sendMessage() async {
    final text = controller.text.trim();
    if ((text.isEmpty && pendingImageUrl == null) || sending) return;
    setState(() => sending = true);
    try {
      await widget.repository.sendMessage(
        widget.room['id'],
        text,
        mediaUrl: pendingImageUrl,
      );
      if (!mounted) return;
      controller.clear();
      setState(() => pendingImageUrl = null);
      await _load(forceScroll: true);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  void dispose() {
    subscription?.cancel();
    controller.dispose();
    messagesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: [instaPurple, coral]),
            ),
            child: const Icon(Icons.pets, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.room['name'] ?? 'Trò chuyện',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const Text(
                  'Cuộc trò chuyện của bạn',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: Color(0xFF777777)),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    body: Column(
      children: [
        if (error != null) Text(error!),
        Expanded(
          child: ListView.builder(
            controller: messagesController,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            itemCount: messages.length + (olderCursor == null ? 0 : 1),
            itemBuilder: (context, index) {
              if (olderCursor != null && index == 0) {
                return Center(
                  child: TextButton(
                    onPressed: loadingOlder ? null : _loadOlder,
                    child: loadingOlder
                        ? const CircularProgressIndicator()
                        : const Text('Xem tin nhắn cũ'),
                  ),
                );
              }
              final messageIndex = index - (olderCursor == null ? 0 : 1);
              final m = messages[messageIndex];
              final day = DateTime.tryParse(m['createdAt']?.toString() ?? '')
                  ?.toLocal();
              final previousDay = messageIndex == 0
                  ? null
                  : DateTime.tryParse(
                      messages[messageIndex - 1]['createdAt']?.toString() ?? '',
                    )?.toLocal();
              final showDay =
                  day != null &&
                  (previousDay == null ||
                      day.year != previousDay.year ||
                      day.month != previousDay.month ||
                      day.day != previousDay.day);
              return Column(
                children: [
                  if (showDay)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Text(
                        _messageDay(day),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  Align(
                    alignment: m['senderId'] == widget.repository.userId
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(16),
                      constraints: const BoxConstraints(maxWidth: 300),
                      decoration: BoxDecoration(
                        gradient: m['senderId'] == widget.repository.userId
                            ? const LinearGradient(colors: [coral, instaOrange])
                            : null,
                        color: m['senderId'] == widget.repository.userId
                            ? null
                            : Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (m['postId'] != null)
                            InkWell(
                              onTap: widget.onOpenPost == null
                                  ? null
                                  : () => widget.onOpenPost!(
                                      m['postId'].toString(),
                                    ),
                              child: Builder(
                                builder: (context) {
                                  final post = m['post'] as Map?;
                                  final media =
                                      (post?['mediaUrls'] as List? ?? const [])
                                          .firstOrNull
                                          ?.toString();
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (media != null)
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          child: SizedBox(
                                            width: 250,
                                            height: 130,
                                            child: isVideoMediaUrl(media)
                                                ? const ColoredBox(
                                                    color: Colors.black,
                                                    child: Icon(
                                                      Icons
                                                          .play_circle_fill_rounded,
                                                      color: Colors.white,
                                                      size: 40,
                                                    ),
                                                  )
                                                : _chatPhoto(media, size: 250),
                                          ),
                                        ),
                                      const SizedBox(height: 6),
                                      Text(
                                        post?['author']?['fullName']
                                                ?.toString() ??
                                            'Bài viết đã chia sẻ',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      Text(
                                        post?['caption']?.toString() ??
                                            'Chạm để xem bài viết',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const Text('Xem bài viết →'),
                                    ],
                                  );
                                },
                              ),
                            ),
                          if (m['mediaUrl'] != null) ...[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(13),
                              child: _chatPhoto(m['mediaUrl']),
                            ),
                            if ((m['content'] ?? '').toString().isNotEmpty)
                              const SizedBox(height: 8),
                          ],
                          if ((m['content'] ?? '').toString().isNotEmpty)
                            Text(
                              m['content'],
                              style: TextStyle(
                                color: m['senderId'] == widget.repository.userId
                                    ? Colors.white
                                    : Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          const SizedBox(height: 5),
                          Text(
                            _messageTime(m['createdAt']),
                            style: TextStyle(
                              color: m['senderId'] == widget.repository.userId
                                  ? Colors.white.withValues(alpha: .75)
                                  : const Color(0xFF777777),
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (pendingImageUrl != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: _chatPhoto(pendingImageUrl, size: 52),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Ảnh đã chọn',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Bỏ ảnh',
                          onPressed: sending
                              ? null
                              : () => setState(() => pendingImageUrl = null),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Gửi ảnh',
                      onPressed: sending || uploadingImage
                          ? null
                          : _pickChatImage,
                      icon: uploadingImage
                          ? const SizedBox.square(
                              dimension: 19,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              pendingImageUrl == null
                                  ? Icons.image_outlined
                                  : Icons.image_rounded,
                              color: pendingImageUrl == null
                                  ? coral
                                  : instaOrange,
                            ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: controller,
                        enabled: !sending,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _sendMessage(),
                        decoration: const InputDecoration(
                          hintText: 'Nhắn một lời yêu thương…',
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: sending ? null : _sendMessage,
                      style: IconButton.styleFrom(
                        backgroundColor: coral,
                        foregroundColor: Colors.white,
                      ),
                      icon: sending
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Future<void> _pickChatImage() async {
    if (uploadingImage || sending) return;
    setState(() => uploadingImage = true);
    try {
      final image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (image == null) return;
      final url = await widget.repository.uploadImage(
        await image.readAsBytes(),
        'jpeg',
      );
      if (mounted) setState(() => pendingImageUrl = url);
    } catch (exception) {
      if (mounted) setState(() => error = 'Không tải được ảnh: $exception');
    } finally {
      if (mounted) setState(() => uploadingImage = false);
    }
  }

  String _messageTime(dynamic value) {
    final time = DateTime.tryParse(value?.toString() ?? '');
    if (time == null) return 'Vừa xong';
    final local = time.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  String _messageDay(DateTime date) {
    final now = DateTime.now();
    if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day) {
      return 'Hôm nay';
    }
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  Widget _chatPhoto(dynamic url, {double size = 220}) =>
      url is String && url.startsWith('data:image/')
      ? Image.memory(
          base64Decode(url.split(',').last),
          width: size,
          height: size,
          fit: BoxFit.cover,
        )
      : CachedNetworkImage(
          imageUrl: publicMediaUrl(url.toString()),
          width: size,
          height: size,
          fit: BoxFit.cover,
          placeholder: (_, _) => SizedBox.square(
            dimension: size,
            child: const ColoredBox(
              color: Color(0xFF302B30),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          ),
          errorWidget: (_, _, _) => SizedBox.square(
            dimension: size,
            child: const ColoredBox(
              color: Color(0xFF302B30),
              child: Icon(Icons.broken_image_outlined, color: Colors.white70),
            ),
          ),
        );
}

class _LovePhoto extends StatefulWidget {
  final Widget photo;
  final VoidCallback onLove;
  const _LovePhoto({required this.photo, required this.onLove});
  @override
  State<_LovePhoto> createState() => _LovePhotoState();
}

class _LovePhotoState extends State<_LovePhoto> {
  bool animate = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onDoubleTap: () async {
      widget.onLove();
      HapticFeedback.lightImpact();
      setState(() => animate = true);
      await Future<void>.delayed(const Duration(seconds: 1));
      if (mounted) setState(() => animate = false);
    },
    child: AspectRatio(
      aspectRatio: 1,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.photo,
          if (animate)
            Center(
              child: Lottie.asset(
                'assets/animations/heart.json',
                width: 180,
                repeat: false,
              ),
            ),
        ],
      ),
    ),
  );
}

class _PostVideo extends StatefulWidget {
  final String url;
  final bool autoPlay;
  final VoidCallback? onOpen;
  final bool loop;
  final bool showControls;
  final ValueChanged<Duration>? onDurationReady;
  const _PostVideo({
    super.key,
    required this.url,
    this.autoPlay = false,
    this.onOpen,
    this.loop = true,
    this.showControls = true,
    this.onDurationReady,
  });

  @override
  State<_PostVideo> createState() => _PostVideoState();
}

class _PostVideoState extends State<_PostVideo> {
  late final VideoPlayerController controller;
  String? error;

  @override
  void initState() {
    super.initState();
    controller = VideoPlayerController.networkUrl(
      Uri.parse(publicMediaUrl(widget.url)),
    );
    controller
        .initialize()
        .then((_) async {
          await controller.setLooping(widget.loop);
          widget.onDurationReady?.call(controller.value.duration);
          if (widget.autoPlay) await controller.play();
          if (mounted) setState(() {});
        })
        .catchError((Object failure) {
          if (mounted) setState(() => error = 'Không phát được video');
        });
  }

  @override
  void didUpdateWidget(covariant _PostVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!controller.value.isInitialized ||
        oldWidget.autoPlay == widget.autoPlay) {
      return;
    }
    widget.autoPlay ? controller.play() : controller.pause();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: Stack(
      fit: StackFit.expand,
      children: [
        if (error != null)
          Center(
            child: Text(error!, style: const TextStyle(color: Colors.white)),
          )
        else if (!controller.value.isInitialized)
          const Center(child: CircularProgressIndicator())
        else ...[
          Center(
            child: AspectRatio(
              aspectRatio: controller.value.aspectRatio,
              child: VideoPlayer(controller),
            ),
          ),
          if (widget.onOpen != null)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onOpen,
              ),
            ),
          if (widget.onOpen == null && widget.showControls)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () async {
                  if (controller.value.isPlaying) {
                    await controller.pause();
                  } else {
                    await controller.play();
                  }
                  if (mounted) setState(() {});
                },
              ),
            ),
          if (widget.showControls && !controller.value.isPlaying)
            Center(
              child: IconButton.filledTonal(
                tooltip: controller.value.isPlaying
                    ? 'Tạm dừng video'
                    : 'Phát video',
                iconSize: 38,
                onPressed: () async {
                  if (widget.onOpen != null) {
                    widget.onOpen!();
                    return;
                  }
                  if (controller.value.isPlaying) {
                    await controller.pause();
                  } else {
                    await controller.play();
                  }
                  if (mounted) setState(() {});
                },
                icon: Icon(
                  controller.value.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                ),
              ),
            ),
        ],
        if (widget.onOpen != null)
          Positioned(
            top: 12,
            right: 12,
            child: IconButton.filledTonal(
              tooltip: 'Xem toàn màn hình',
              onPressed: widget.onOpen,
              icon: const Icon(Icons.open_in_full_rounded),
            ),
          ),
      ],
    ),
  );
}

class _MediaViewerPage extends StatefulWidget {
  const _MediaViewerPage({
    required this.repository,
    required this.firstPost,
    this.initialVideoUrl,
    required this.onComments,
  });

  final PetRepository repository;
  final Json? firstPost;
  final String? initialVideoUrl;
  final ValueChanged<Json> onComments;

  @override
  State<_MediaViewerPage> createState() => _MediaViewerPageState();
}

class _MediaViewerPageState extends State<_MediaViewerPage> {
  late final List<Json> posts = [
    if (widget.firstPost != null) widget.firstPost!,
  ];
  int page = 0;
  int nextPage = 1;
  bool loading = false;
  bool hasMore = true;

  @override
  void initState() {
    super.initState();
    _loadMore();
  }

  Future<void> _loadMore() async {
    if (loading || !hasMore) return;
    setState(() => loading = true);
    try {
      final result = await widget.repository.mediaFeedPage(nextPage);
      final incoming = List<Json>.from(result['items'] ?? [])
          .where((post) => videoUrlsForPost(post).isNotEmpty)
          .toList();
      if (!mounted) return;
      final known = posts.map((post) => post['id']).toSet();
      setState(() {
        posts.addAll(incoming.where((post) => known.add(post['id'])));
        nextPage++;
        hasMore =
            nextPage <= (((result['total'] as num?)?.toInt() ?? 0) / 20).ceil();
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Chưa tải được bài tiếp theo. Hãy thử lại.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: SafeArea(
      child: Stack(
        children: [
          PageView.builder(
            scrollDirection: Axis.vertical,
            itemCount: posts.length,
            onPageChanged: (index) {
              setState(() => page = index);
              if (index >= posts.length - 2) _loadMore();
            },
            itemBuilder: (context, index) {
              final post = posts[index];
              final videos = videoUrlsForPost(post);
              final initialVideo = index == 0 ? widget.initialVideoUrl : null;
              final urls = [
                if (initialVideo != null && videos.contains(initialVideo))
                  initialVideo
                else if (videos.isNotEmpty)
                  videos.first,
              ];
              return Stack(
                fit: StackFit.expand,
                children: [
                  _PostCarousel(
                    key: ValueKey('viewer-${post['id']}'),
                    urls: urls,
                    photoBuilder: (url) => isVideoMediaUrl(url)
                        ? _PostVideo(
                            key: ValueKey(url),
                            url: url,
                            autoPlay: page == index,
                          )
                        : CachedNetworkImage(
                            imageUrl: publicMediaUrl(url),
                            fit: BoxFit.contain,
                          ),
                  ),
                  Positioned(
                    right: 12,
                    bottom: 104,
                    child: Column(
                      children: [
                        IconButton(
                          tooltip: 'Thích bài viết',
                          onPressed: () async {
                            await widget.repository.like(post['id'].toString());
                            if (!mounted) return;
                            setState(() {
                              final liked = post['liked'] == true;
                              post['liked'] = !liked;
                              post['likeCount'] =
                                  ((post['likeCount'] as num?)?.toInt() ?? 0) +
                                  (liked ? -1 : 1);
                            });
                          },
                          icon: Icon(
                            post['liked'] == true
                                ? Icons.favorite
                                : Icons.favorite_border,
                            color: Colors.white,
                            size: 30,
                          ),
                        ),
                        Text(
                          '${post['likeCount'] ?? 0}',
                          style: const TextStyle(color: Colors.white),
                        ),
                        IconButton(
                          tooltip: 'Bình luận',
                          onPressed: () => widget.onComments(post),
                          icon: const Icon(
                            Icons.chat_bubble_outline,
                            color: Colors.white,
                            size: 28,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 16,
                    right: 76,
                    bottom: 20,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .55),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              post['author']?['fullName']?.toString() ??
                                  'Thành viên Petie',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if ((post['caption'] ?? '').toString().isNotEmpty)
                              Text(
                                post['caption'].toString(),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          if (posts.isEmpty)
            Center(
              child: loading
                  ? const CircularProgressIndicator()
                  : const Text(
                      'Chưa có ảnh hoặc video để xem.',
                      style: TextStyle(color: Colors.white),
                    ),
            ),
          if (widget.firstPost != null)
            Positioned(
              left: 8,
              top: 8,
              child: IconButton(
                tooltip: 'Đóng',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close, color: Colors.white),
              ),
            )
          else
            const Positioned(
              left: 16,
              top: 12,
              child: Text(
                'Video',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _PostCarousel extends StatefulWidget {
  final List<String> urls;
  final Widget Function(String url) photoBuilder;

  const _PostCarousel({
    super.key,
    required this.urls,
    required this.photoBuilder,
  });

  @override
  State<_PostCarousel> createState() => _PostCarouselState();
}

class _PostCarouselState extends State<_PostCarousel> {
  final pageController = PageController();
  int currentPage = 0;

  @override
  void dispose() {
    pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ScrollConfiguration(
        behavior: const _PostCarouselScrollBehavior(),
        child: PageView.builder(
          controller: pageController,
          itemCount: widget.urls.length,
          onPageChanged: (page) => setState(() => currentPage = page),
          itemBuilder: (context, index) =>
              widget.photoBuilder(widget.urls[index]),
        ),
      ),
      if (widget.urls.length > 1) ...[
        if (kIsWeb) ...[
          Positioned(
            left: 10,
            top: 0,
            bottom: 0,
            child: Center(
              child: IconButton.filledTonal(
                tooltip: 'Ảnh trước',
                onPressed: currentPage == 0
                    ? null
                    : () => pageController.previousPage(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut,
                      ),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
            ),
          ),
          Positioned(
            right: 10,
            top: 0,
            bottom: 0,
            child: Center(
              child: IconButton.filledTonal(
                tooltip: 'Ảnh tiếp theo',
                onPressed: currentPage == widget.urls.length - 1
                    ? null
                    : () => pageController.nextPage(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut,
                      ),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ),
          ),
        ],
        Positioned(
          top: 12,
          right: 12,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: .62),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Text(
                '${currentPage + 1}/${widget.urls.length}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 10,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var index = 0; index < widget.urls.length; index++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: currentPage == index ? 7 : 5,
                  height: currentPage == index ? 7 : 5,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: currentPage == index
                        ? Colors.white
                        : Colors.white.withValues(alpha: .48),
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ],
    ],
  );
}

class _PostCarouselScrollBehavior extends MaterialScrollBehavior {
  const _PostCarouselScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    ...super.dragDevices,
    PointerDeviceKind.mouse,
  };
}
