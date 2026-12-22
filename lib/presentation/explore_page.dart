import 'dart:convert';
import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../domain/pet_repository.dart';
import '../core/media_url.dart';
import 'app_bloc.dart';
import 'public_profile_page.dart';

const _coral = Color(0xFFC13584);

class ExplorePage extends StatefulWidget {
  final AppState state;
  final ValueChanged<Json>? onPostSelected;
  final ValueChanged<Json>? onMessage;
  final PetRepository? repository;

  const ExplorePage({
    super.key,
    required this.state,
    this.onPostSelected,
    this.onMessage,
    this.repository,
  });

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  final searchController = TextEditingController();
  String query = '';
  String species = 'ALL';
  Timer? _searchDebounce;
  Json? _remoteResults;
  String? _searchError;
  bool _searchLoading = false;
  int _requestSerial = 0;
  int _searchPage = 1;
  List<Json> _suggestedAccounts = [];
  bool _suggestionsLoading = true;
  final Set<String> _followingAccountIds = {};
  final Set<String> _followedAccountIds = {};

  @override
  void initState() {
    super.initState();
    _loadSuggestions();
  }

  @override
  void didUpdateWidget(covariant ExplorePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_suggestedAccounts.isEmpty &&
        oldWidget.state.list('posts').length !=
            widget.state.list('posts').length) {
      _loadSuggestions();
    }
  }

  Future<void> _loadSuggestions() async {
    try {
      final users = await widget.repository?.suggestedUsers();
      if (mounted) {
        setState(() {
          _suggestedAccounts = users != null && users.isNotEmpty
              ? users
              : _feedAuthorSuggestions();
          _suggestionsLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _suggestedAccounts = _feedAuthorSuggestions();
          _suggestionsLoading = false;
        });
      }
    }
  }

  List<Json> _feedAuthorSuggestions() {
    final currentUserId = widget.repository?.userId;
    final authors = <String, Json>{};
    for (final post in widget.state.list('posts')) {
      final author = post['author'] as Map?;
      final id = author?['id']?.toString();
      final name = author?['fullName']?.toString().trim() ?? '';
      if (author == null || id == null || id == currentUserId || name.isEmpty) {
        continue;
      }
      final account = authors.putIfAbsent(
        id,
        () => {...Json.from(author), 'postCount': 0},
      );
      account['postCount'] = (account['postCount'] as int) + 1;
    }
    return authors.values.take(8).toList();
  }

  Future<void> _followAccount(Json account) async {
    final id = account['id']?.toString();
    final repository = widget.repository;
    if (id == null || repository == null || !_followingAccountIds.add(id)) {
      return;
    }
    setState(() {});
    try {
      await repository.setFollowing(id, true);
      if (!mounted) return;
      setState(() {
        _followingAccountIds.remove(id);
        _followedAccountIds.add(id);
        _suggestedAccounts.removeWhere((item) => item['id']?.toString() == id);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _followingAccountIds.remove(id));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chưa theo dõi được tài khoản này.')),
      );
    }
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _requestSerial++;
    setState(() {
      query = value;
      _remoteResults = null;
      _searchError = null;
      _searchLoading = false;
      _searchPage = 1;
    });
    if (widget.repository?.demo != false || value.trim().length < 2) return;
    _searchDebounce = Timer(
      const Duration(milliseconds: 300),
      () => _searchRemote(value.trim()),
    );
  }

  Future<void> _searchRemote(String value, {int page = 1}) async {
    final serial = ++_requestSerial;
    setState(() {
      _searchLoading = true;
      _searchError = null;
    });
    try {
      final result = await widget.repository!.search(value, page: page);
      if (!mounted || serial != _requestSerial) return;
      setState(() {
        if (page > 1 && _remoteResults != null) {
          result['users'] = [
            ...List<Json>.from(_remoteResults!['users']),
            ...List<Json>.from(result['users']),
          ];
          result['posts'] = [
            ...List<Json>.from(_remoteResults!['posts']),
            ...List<Json>.from(result['posts']),
          ];
        }
        _remoteResults = result;
        _searchPage = page;
        _searchLoading = false;
      });
    } catch (_) {
      if (!mounted || serial != _requestSerial) return;
      setState(() {
        _searchError = 'Không tìm kiếm được. Vui lòng thử lại.';
        _searchLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final normalized = query.trim().toLowerCase();
    final sourcePosts = _remoteResults == null
        ? widget.state.list('posts')
        : List<Json>.from(_remoteResults!['posts']);
    final posts = sourcePosts.where((post) {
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
        ? _suggestedAccounts
        : _remoteResults == null
        ? authorPosts.values
              .take(5)
              .map(
                (authored) => {
                  ...Json.from(authored.first['author'] as Map),
                  'postCount': authored.length,
                },
              )
              .toList()
        : List<Json>.from(_remoteResults!['users']);
    final suggestionsWhileSearching = normalized.isEmpty
        ? <Json>[]
        : _suggestedAccounts;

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
                autofocus: false,
                textInputAction: TextInputAction.search,
                onChanged: _onSearchChanged,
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
                            _onSearchChanged('');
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
              if (_searchLoading) const LinearProgressIndicator(),
              if (_searchError != null)
                Text(
                  _searchError!,
                  style: const TextStyle(color: Colors.redAccent),
                ),
              if (suggestionsWhileSearching.isNotEmpty) ...[
                const Text(
                  'Gợi ý theo dõi',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 8),
                for (final account in suggestionsWhileSearching)
                  _accountTile(account, showFollowButton: true),
                const SizedBox(height: 18),
              ],
              if (accounts.isNotEmpty) ...[
                Text(
                  normalized.isEmpty ? 'Gợi ý theo dõi' : 'Tài khoản',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 8),
                for (final account in accounts)
                  _accountTile(account, showFollowButton: true),
                const SizedBox(height: 18),
              ],
              if (normalized.isEmpty && accounts.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 4, 0, 20),
                  child: Row(
                    children: [
                      if (_suggestionsLoading)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        const Icon(Icons.people_outline_rounded, color: _coral),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _suggestionsLoading ? 'Đang tìm người để kết nối…' : 'Chưa có gợi ý lúc này. Hãy tìm theo tên người dùng hoặc tên thú cưng.',
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ),
                    ],
                  ),
                ),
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
              if (_remoteResults != null &&
                  (_remoteResults!['hasMoreUsers'] == true ||
                      _remoteResults!['hasMorePosts'] == true))
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: OutlinedButton(
                    onPressed: _searchLoading
                        ? null
                        : () => _searchRemote(
                            query.trim(),
                            page: _searchPage + 1,
                          ),
                    child: const Text('Xem thêm kết quả'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _accountTile(Json account, {required bool showFollowButton}) {
    final id = account['id']?.toString();
    final repository = widget.repository;
    final canFollow =
        showFollowButton &&
        id != null &&
        repository != null &&
        id != repository.userId;
    final following = id != null && _followingAccountIds.contains(id);
    final followed = id != null && _followedAccountIds.contains(id);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        radius: 22,
        child: ClipOval(child: _photo(account['avatarUrl'])),
      ),
      title: Text(
        account['fullName']?.toString() ?? 'Bạn',
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      subtitle: account['postCount'] == null
          ? null
          : Text('${account['postCount']} bài viết'),
      trailing: canFollow
          ? followed
                ? const Icon(Icons.check_circle_outline_rounded)
                : FilledButton.tonal(
                    onPressed: following ? null : () => _followAccount(account),
                    child: Text(following ? 'Đang theo dõi…' : 'Theo dõi'),
                  )
          : const Icon(Icons.chevron_right_rounded),
      onTap: () => _showAccount(
        account,
        widget.state.list('posts').where((post) {
          final author = post['author'] as Map?;
          if (id == null) return author?['fullName'] == account['fullName'];
          return author?['id'] == id;
        }).toList(),
      ),
    );
  }

  Future<void> _showAccount(Json author, List<Json> posts) async {
    final repository = widget.repository;
    final accountId = author['id']?.toString();
    if (repository?.demo == false && accountId != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PublicProfilePage(
            repository: repository!,
            userId: accountId,
            onPostSelected: widget.onPostSelected,
            onMessage: widget.onMessage,
          ),
        ),
      );
      return;
    }
    if (!mounted) return;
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
                          Text(
                            '${author['postCount'] ?? posts.length} bài viết',
                          ),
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
          imageUrl: publicMediaUrl(url.toString()),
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
