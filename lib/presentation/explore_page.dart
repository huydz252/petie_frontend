import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../domain/pet_repository.dart';
import 'app_bloc.dart';

const _coral = Color(0xFFC13584);

class ExplorePage extends StatefulWidget {
  final AppState state;
  final ValueChanged<Json>? onPostSelected;
  final PetRepository? repository;

  const ExplorePage({
    super.key,
    required this.state,
    this.onPostSelected,
    this.repository,
  });

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  final searchController = TextEditingController();
  String query = '';
  String species = 'ALL';

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final normalized = query.trim().toLowerCase();
    final posts = widget.state.list('posts').where((post) {
      final taggedPets = post['taggedPets'] as List? ?? [];
      final tags = taggedPets.map((tag) => tag['pet']?['species']).toList();
      final matchesSpecies =
          species == 'ALL' ||
          post['species'] == species ||
          tags.contains(species);
      final author = post['author']?['fullName']?.toString() ?? '';
      final relatedPets = widget.state.list('pets').where((pet) {
        final name = pet['name']?.toString() ?? '';
        return taggedPets.any(
              (tag) =>
                  tag['petId'] == pet['id'] || tag['pet']?['id'] == pet['id'],
            ) ||
            (name.isNotEmpty &&
                author.toLowerCase().contains(name.toLowerCase()));
      });
      final haystack = [
        post['caption'],
        author,
        ...tags,
        for (final tag in taggedPets) ...[
          tag['pet']?['name'],
          tag['pet']?['breed'],
        ],
        for (final pet in relatedPets) ...[pet['name'], pet['breed']],
      ].join(' ').toLowerCase();
      return matchesSpecies &&
          (normalized.isEmpty || haystack.contains(normalized));
    }).toList();
    final authorPosts = <String, List<Json>>{};
    for (final post in widget.state.list('posts')) {
      final author = post['author'] as Map?;
      final name = author?['fullName']?.toString().trim() ?? '';
      if (name.isEmpty || !name.toLowerCase().contains(normalized)) continue;
      final key = author?['id']?.toString() ?? name.toLowerCase();
      authorPosts.putIfAbsent(key, () => []).add(post);
    }
    final accounts = normalized.isEmpty
        ? <List<Json>>[]
        : authorPosts.values.take(5).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Khám phá',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            children: [
              TextField(
                controller: searchController,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: (value) => setState(() => query = value),
                onSubmitted: (_) => FocusScope.of(context).unfocus(),
                decoration: InputDecoration(
                  hintText: 'Tìm thú cưng, bài viết hoặc người dùng',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Xóa tìm kiếm',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            searchController.clear();
                            setState(() => query = '');
                          },
                        ),
                ),
              ),
              const SizedBox(height: 18),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children:
                      {
                            'ALL': 'Tất cả',
                            'DOG': '🐶 Chó',
                            'CAT': '🐱 Mèo',
                            'BIRD': '🦜 Chim',
                          }.entries
                          .map(
                            (entry) => Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(entry.value),
                                selected: species == entry.key,
                                onSelected: (_) =>
                                    setState(() => species = entry.key),
                              ),
                            ),
                          )
                          .toList(),
                ),
              ),
              const SizedBox(height: 22),
              if (accounts.isNotEmpty) ...[
                const Text(
                  'Tài khoản',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 8),
                for (final authored in accounts)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 22,
                      child: ClipOval(
                        child: _photo(authored.first['author']?['avatarUrl']),
                      ),
                    ),
                    title: Text(
                      authored.first['author']?['fullName']?.toString() ??
                          'Bạn',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text('${authored.length} bài viết'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _showAuthor(authored),
                  ),
                const SizedBox(height: 18),
              ],
              Text(
                normalized.isEmpty
                    ? 'Khám phá cộng đồng'
                    : 'Kết quả cho “$query”',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 12),
              if (posts.isEmpty)
                const _EmptyResults()
              else
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 3,
                    crossAxisSpacing: 3,
                  ),
                  itemCount: posts.length,
                  itemBuilder: (_, index) {
                    final post = posts[index];
                    final mediaUrls = post['mediaUrls'] as List? ?? [];
                    final media = mediaUrls.firstOrNull;
                    return GestureDetector(
                      onTap: widget.onPostSelected == null
                          ? null
                          : () => widget.onPostSelected!(post),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _photo(media),
                          Positioned(
                            left: 7,
                            bottom: 7,
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.favorite,
                                  color: Colors.white,
                                  size: 15,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  '${post['likeCount'] ?? 0}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                    shadows: [
                                      Shadow(
                                        blurRadius: 4,
                                        color: Colors.black,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (mediaUrls.length > 1)
                            Positioned(
                              top: 6,
                              right: 6,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: .58),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 4,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.collections_rounded,
                                        size: 12,
                                        color: Colors.white,
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        '${mediaUrls.length}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showAuthor(List<Json> posts) {
    final author = posts.first['author'] as Map? ?? const {};
    final repository = widget.repository;
    final authorId =
        author['id']?.toString() ??
        (repository?.demo == true ? 'demo:${author['fullName']}' : null);
    final followFuture =
        repository == null || authorId == null || authorId == repository.userId
        ? null
        : repository.followState(authorId);
    Json? followState;
    var busy = false;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 680),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * .78,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 34,
                      child: ClipOval(child: _photo(author['avatarUrl'])),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            author['fullName']?.toString() ?? 'Bạn',
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text('${posts.length} bài viết'),
                        ],
                      ),
                    ),
                  ],
                ),
                if (followFuture != null) ...[
                  const SizedBox(height: 14),
                  FutureBuilder<Json>(
                    future: followFuture,
                    builder: (context, snapshot) {
                      final current = followState ?? snapshot.data;
                      if (current == null) {
                        return snapshot.hasError
                            ? const Text('Không tải được trạng thái theo dõi')
                            : const LinearProgressIndicator();
                      }
                      final isFollowing = current['isFollowing'] == true;
                      return Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${current['followerCount'] ?? 0} người theo dõi',
                            ),
                          ),
                          FilledButton.tonal(
                            onPressed: busy
                                ? null
                                : () async {
                                    setSheetState(() => busy = true);
                                    try {
                                      final updated = await repository!
                                          .setFollowing(
                                            authorId!,
                                            !isFollowing,
                                          );
                                      if (!sheetContext.mounted) return;
                                      setSheetState(() {
                                        followState = updated;
                                        busy = false;
                                      });
                                    } catch (_) {
                                      if (!sheetContext.mounted) return;
                                      setSheetState(() => busy = false);
                                      ScaffoldMessenger.of(sheetContext)
                                          .showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                'Không cập nhật được theo dõi.',
                                              ),
                                            ),
                                          );
                                    }
                                  },
                            child: Text(
                              isFollowing ? 'Đang theo dõi' : 'Theo dõi',
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
                const SizedBox(height: 22),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 3,
                    crossAxisSpacing: 3,
                  ),
                  itemCount: posts.length,
                  itemBuilder: (_, index) => InkWell(
                    onTap: () {
                      Navigator.pop(sheetContext);
                      widget.onPostSelected?.call(posts[index]);
                    },
                    child: _photo(
                      (posts[index]['mediaUrls'] as List? ?? []).firstOrNull,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _photo(dynamic url) => url is String && url.startsWith('data:image/')
      ? Image.memory(base64Decode(url.split(',').last), fit: BoxFit.cover)
      : url is String &&
            (url.startsWith('data:video/') ||
                Uri.tryParse(url)?.path.toLowerCase().endsWith('.mp4') == true)
      ? const ColoredBox(
          color: Color(0xFF282428),
          child: Icon(
            Icons.play_circle_fill_rounded,
            color: Colors.white,
            size: 38,
          ),
        )
      : url == null || url.toString().isEmpty
      ? const ColoredBox(
          color: Color(0xFFFFE9DF),
          child: Icon(Icons.pets, color: _coral),
        )
      : CachedNetworkImage(
          imageUrl: url.toString(),
          fit: BoxFit.cover,
          placeholder: (_, _) => const ColoredBox(
            color: Color(0xFF282428),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
          errorWidget: (_, _, _) => const ColoredBox(
            color: Color(0xFFFFE9DF),
            child: Icon(Icons.pets, color: _coral),
          ),
        );
}

class _EmptyResults extends StatelessWidget {
  const _EmptyResults();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 44),
    child: Column(
      children: [
        Icon(Icons.search_off_rounded, size: 42, color: _coral),
        SizedBox(height: 12),
        Text(
          'Chưa tìm thấy kết quả',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        SizedBox(height: 5),
        Text('Thử một từ khóa hoặc bộ lọc khác.', textAlign: TextAlign.center),
      ],
    ),
  );
}
