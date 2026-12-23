import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import 'app_bloc.dart';
import '../core/media_url.dart';

const _coral = Color(0xFFC13584);
const _orange = Color(0xFFFF7A59);
const _purple = Color(0xFF833AB4);

class ProfilePage extends StatelessWidget {
  final AppState state;
  final VoidCallback onCreatePost;
  final VoidCallback onEditProfile;
  final VoidCallback onChangeAvatar;
  final VoidCallback onRefresh;
  final VoidCallback? onLogout;
  final ValueChanged<Map<String, dynamic>> onPostSelected;
  final VoidCallback onAddPet;
  final VoidCallback onOpenPets;
  final VoidCallback onOpenSos;
  final VoidCallback onOpenHealth;
  final ValueChanged<Map<String, dynamic>> onOpenPetHighlights;

  const ProfilePage({
    super.key,
    required this.state,
    required this.onCreatePost,
    required this.onEditProfile,
    required this.onChangeAvatar,
    required this.onRefresh,
    this.onLogout,
    required this.onPostSelected,
    required this.onAddPet,
    required this.onOpenPets,
    required this.onOpenSos,
    required this.onOpenHealth,
    required this.onOpenPetHighlights,
  });

  @override
  Widget build(BuildContext context) {
    final pets = state.list('pets');
    final profile = state.data['profile'] as Map? ?? const {};
    final configuredName = profile['fullName']?.toString().trim() ?? '';
    final name = configuredName.isEmpty ? 'Bạn' : configuredName;
    final profileId = profile['id']?.toString();
    final avatar = profile['avatarUrl'];
    final petNames = pets
        .map((pet) => pet['name']?.toString())
        .whereType<String>()
        .where((petName) => petName.isNotEmpty)
        .toList();
    final introduction = petNames.isEmpty
        ? 'Chia sẻ những khoảnh khắc nhỏ, tình yêu lớn. 🐾'
        : 'Người đồng hành của ${petNames.join(' & ')} 🐾';
    final ownPosts = state.list('posts').where((post) {
      final author = post['author'] as Map?;
      final authorId = author?['id']?.toString();
      final authorName =
          author?['fullName']?.toString().trim().toLowerCase() ?? '';
      final normalizedName = name.toLowerCase();
      return (profileId != null && authorId == profileId) ||
          authorName == 'bạn' ||
          authorName == normalizedName ||
          authorName.startsWith('$normalizedName &');
    }).toList();
    final gallery = profile['posts'] is List
        ? List<Map<String, dynamic>>.from(profile['posts'] as List)
        : ownPosts;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '.')}.petie',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Tùy chọn hồ sơ',
            icon: const Icon(Icons.menu_rounded),
            onSelected: (value) {
              if (value == 'refresh') onRefresh();
              if (value == 'logout') onLogout?.call();
              if (value == 'pets') onOpenPets();
              if (value == 'sos') onOpenSos();
              if (value == 'health') onOpenHealth();
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'pets',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.pets_outlined),
                  title: Text('Thú cưng'),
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
              const PopupMenuItem(
                value: 'health',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.favorite_outline),
                  title: Text('Sổ y tế'),
                ),
              ),
              const PopupMenuItem(
                value: 'refresh',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.refresh_rounded),
                  title: Text('Làm mới hồ sơ'),
                ),
              ),
              if (onLogout != null)
                const PopupMenuItem(
                  value: 'logout',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.logout_rounded),
                    title: Text('Đăng xuất'),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
            children: [
              Row(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [_purple, _coral, _orange],
                          ),
                        ),
                        child: ClipOval(child: _photo(avatar, 88)),
                      ),
                      Positioned(
                        right: -4,
                        bottom: -4,
                        child: IconButton.filled(
                          tooltip: 'Đổi ảnh đại diện',
                          onPressed: onChangeAvatar,
                          iconSize: 16,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          style: IconButton.styleFrom(
                            backgroundColor: _coral,
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.camera_alt_rounded),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          child: _stat(
                            '${profile['postCount'] ?? gallery.length}',
                            'Bài viết',
                          ),
                        ),
                        Expanded(
                          child: _stat(
                            '${profile['followerCount'] ?? 0}',
                            'Người theo dõi',
                          ),
                        ),
                        Expanded(
                          child: _stat(
                            '${profile['followingCount'] ?? 0}',
                            'Đang theo dõi',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(name, style: const TextStyle(fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text(introduction, style: const TextStyle(height: 1.42)),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onEditProfile,
                      child: const Text('Chỉnh sửa hồ sơ'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.outlined(
                    onPressed: onCreatePost,
                    tooltip: 'Đăng bài viết',
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Container(
                    width: 3,
                    height: 22,
                    decoration: BoxDecoration(
                      color: _coral,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Text(
                    'Bạn nhỏ của $name',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (pets.isEmpty)
                _emptyPets(context)
              else
                SizedBox(
                  height: 112,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: pets.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (_, index) {
                      final pet = pets[index];
                      return SizedBox(
                        width: 82,
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(2.5),
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                  colors: [_purple, _coral, _orange],
                                ),
                              ),
                              child: ClipOval(
                                child: _photo(pet['avatarUrl'], 66),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              pet['name'] ?? 'Petie',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              if (pets.any(
                (pet) =>
                    (pet['highlightPostIds'] as List? ?? const []).isNotEmpty,
              )) ...[
                const SizedBox(height: 8),
                const Text(
                  'Tin nổi bật',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 94,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: pets
                        .where(
                          (pet) =>
                              (pet['highlightPostIds'] as List? ?? const [])
                                  .isNotEmpty,
                        )
                        .length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (_, index) {
                      final pet = pets
                          .where(
                            (pet) =>
                                (pet['highlightPostIds'] as List? ?? const [])
                                    .isNotEmpty,
                          )
                          .elementAt(index);
                      return InkWell(
                        onTap: () => onOpenPetHighlights(pet),
                        child: SizedBox(
                          width: 78,
                          child: Column(
                            children: [
                              CircleAvatar(
                                radius: 30,
                                child: ClipOval(
                                  child: _photo(pet['avatarUrl'], 60),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                pet['name']?.toString() ?? 'Petie',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Divider(
                color: isDark
                    ? const Color(0xFF393339)
                    : const Color(0xFFEFE6EB),
              ),
              const SizedBox(height: 12),
              if (gallery.isEmpty)
                _emptyGallery(context)
              else
                _ProfileGallery(
                  posts: gallery,
                  onPostSelected: onPostSelected,
                  photoBuilder: _photo,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stat(String value, String label) => Column(
    children: [
      Text(
        value,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
      ),
      const SizedBox(height: 2),
      Text(
        label,
        maxLines: 2,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 11, height: 1.1),
      ),
    ],
  );

  Widget _emptyGallery(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 30),
    child: Column(
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(colors: [_purple, _coral, _orange]),
          ),
          child: const Icon(Icons.grid_on_rounded, color: Colors.white),
        ),
        const SizedBox(height: 12),
        const Text(
          'Chưa có bài viết',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        TextButton.icon(
          onPressed: onCreatePost,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Chia sẻ khoảnh khắc đầu tiên'),
        ),
      ],
    ),
  );

  Widget _emptyPets(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest
          .withValues(alpha: .42),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      children: [
        const Icon(Icons.pets_rounded, color: _coral, size: 25),
        const SizedBox(width: 12),
        const Expanded(
          child: Text(
            'Thêm hồ sơ cho người bạn nhỏ đầu tiên.',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        TextButton.icon(
          onPressed: onAddPet,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Thêm'),
        ),
      ],
    ),
  );

  Widget _photo(dynamic url, double size) =>
      url is String && url.startsWith('data:image/')
      ? Image.memory(
          base64Decode(url.split(',').last),
          width: size,
          height: size,
          fit: BoxFit.cover,
        )
      : url is String &&
            (url.startsWith('data:video/') ||
                Uri.tryParse(url)?.path.toLowerCase().endsWith('.mp4') == true)
      ? SizedBox(
          width: size,
          height: size,
          child: const ColoredBox(
            color: Color(0xFF282428),
            child: Icon(
              Icons.play_circle_fill_rounded,
              color: Colors.white,
              size: 38,
            ),
          ),
        )
      : url == null || url.toString().isEmpty
      ? SizedBox(
          width: size,
          height: size,
          child: const ColoredBox(
            color: Color(0xFFFFE9DF),
            child: Icon(Icons.pets, color: _coral),
          ),
        )
      : CachedNetworkImage(
          imageUrl: publicMediaUrl(url.toString()),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorWidget: (_, _, _) => const ColoredBox(
            color: Color(0xFFFFE9DF),
            child: Icon(Icons.pets, color: _coral),
          ),
        );
}

class _ProfileGallery extends StatefulWidget {
  const _ProfileGallery({
    required this.posts,
    required this.onPostSelected,
    required this.photoBuilder,
  });

  final List<Map<String, dynamic>> posts;
  final ValueChanged<Map<String, dynamic>> onPostSelected;
  final Widget Function(dynamic url, double size) photoBuilder;

  @override
  State<_ProfileGallery> createState() => _ProfileGalleryState();
}

class _ProfileGalleryState extends State<_ProfileGallery> {
  int selectedTab = 0;

  bool _hasVideo(Map<String, dynamic> post) =>
      (_displayPost(post)['mediaUrls'] as List? ?? []).any(
        (url) =>
            url.toString().startsWith('data:video/') ||
            Uri.tryParse(url.toString())?.path.toLowerCase().endsWith('.mp4') ==
                true,
      );

  Map<String, dynamic> _displayPost(Map<String, dynamic> post) =>
      post['originalPost'] is Map
      ? Map<String, dynamic>.from(post['originalPost'] as Map)
      : post;

  @override
  Widget build(BuildContext context) {
    final posts = switch (selectedTab) {
      0 =>
        widget.posts.where((post) => post['originalPostId'] == null).toList(),
      1 =>
        widget.posts
            .where((post) => post['originalPostId'] == null && _hasVideo(post))
            .toList(),
      _ =>
        widget.posts.where((post) => post['originalPostId'] != null).toList(),
    };
    final color = Theme.of(context).colorScheme.primary;
    return Column(
      children: [
        Row(
          children: [
            for (final (index, icon, label) in [
              (0, Icons.grid_on_rounded, 'Bài viết'),
              (1, Icons.play_circle_outline_rounded, 'Video'),
              (2, Icons.repeat_rounded, 'Đăng lại'),
            ])
              Expanded(
                child: InkWell(
                  onTap: () => setState(() => selectedTab = index),
                  child: Column(
                    children: [
                      Icon(
                        icon,
                        color: selectedTab == index ? color : Colors.grey,
                      ),
                      const SizedBox(height: 8),
                      Container(
                        height: 2,
                        color: selectedTab == index
                            ? color
                            : Colors.transparent,
                      ),
                      Semantics(label: label),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (posts.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 36),
            child: Text(
              selectedTab == 2
                  ? 'Chưa có bài đăng lại.'
                  : selectedTab == 1
                  ? 'Bạn chưa đăng video.'
                  : 'Chưa có bài viết.',
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 3,
              mainAxisSpacing: 3,
            ),
            itemCount: posts.length,
            itemBuilder: (_, index) {
              final post = posts[index];
              final media =
                  (_displayPost(post)['mediaUrls'] as List? ?? []).firstOrNull;
              return GestureDetector(
                onTap: () => widget.onPostSelected(post),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    widget.photoBuilder(media, double.infinity),
                    if (post['originalPostId'] != null)
                      const Positioned(
                        left: 7,
                        top: 7,
                        child: Icon(Icons.repeat_rounded, color: Colors.white),
                      ),
                    if (_hasVideo(post))
                      const Positioned(
                        right: 7,
                        top: 7,
                        child: Icon(
                          Icons.play_circle_fill_rounded,
                          color: Colors.white,
                        ),
                      )
                    else if ((post['mediaUrls'] as List? ?? []).length > 1)
                      const Positioned(
                        right: 7,
                        top: 7,
                        child: Icon(
                          Icons.collections_outlined,
                          color: Colors.white,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}
