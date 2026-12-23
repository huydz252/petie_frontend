import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../domain/pet_repository.dart';
import '../core/media_url.dart';

class PublicProfilePage extends StatefulWidget {
  const PublicProfilePage({
    super.key,
    required this.repository,
    required this.userId,
    this.onPostSelected,
    this.onMessage,
  });

  final PetRepository repository;
  final String userId;
  final ValueChanged<Json>? onPostSelected;
  final ValueChanged<Json>? onMessage;

  @override
  State<PublicProfilePage> createState() => _PublicProfilePageState();
}

class _PublicProfilePageState extends State<PublicProfilePage> {
  late Future<Json> profile;
  late Future<Json> following;
  Json? followState;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    profile = widget.repository.publicProfile(widget.userId);
    following = widget.repository.followState(widget.userId);
  }

  Future<void> _toggleFollow(bool isFollowing) async {
    setState(() => saving = true);
    try {
      final result = await widget.repository.setFollowing(
        widget.userId,
        !isFollowing,
      );
      if (mounted) setState(() => followState = result);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không cập nhật được theo dõi.')),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Trang cá nhân')),
    body: FutureBuilder<Json>(
      future: profile,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Không tải được trang cá nhân.'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final user = snapshot.data!;
        final posts = List<Json>.from(user['posts'] ?? []);
        final pets = List<Json>.from(user['pets'] ?? []);
        final avatar = user['avatarUrl']?.toString() ?? '';
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 40,
                      backgroundImage: avatar.isEmpty
                          ? null
                          : NetworkImage(publicMediaUrl(avatar)),
                      child: avatar.isEmpty
                          ? const Icon(Icons.pets, size: 38)
                          : null,
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user['fullName']?.toString() ?? 'Thành viên Petie',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 14,
                            children: [
                              Text(
                                '${user['postCount'] ?? posts.length} bài viết',
                              ),
                              Text(
                                '${user['petCount'] ?? pets.length} bạn nhỏ',
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (widget.userId != widget.repository.userId)
                  FutureBuilder<Json>(
                    future: following,
                    builder: (context, snapshot) {
                      final state = followState ?? snapshot.data;
                      if (state == null) {
                        return snapshot.hasError
                            ? const Text('Không tải được trạng thái theo dõi')
                            : const LinearProgressIndicator();
                      }
                      final isFollowing = state['isFollowing'] == true;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${state['followerCount'] ?? 0} người theo dõi',
                                ),
                              ),
                              FilledButton.tonal(
                                onPressed: saving
                                    ? null
                                    : () => _toggleFollow(isFollowing),
                                child: Text(
                                  isFollowing ? 'Đang theo dõi' : 'Theo dõi',
                                ),
                              ),
                            ],
                          ),
                          if (widget.onMessage != null) ...[
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: () => widget.onMessage!(user),
                                icon: const Icon(Icons.send_outlined),
                                label: const Text('Nhắn tin'),
                              ),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                if (pets.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  const Text(
                    'Bạn nhỏ',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  ...pets.map((pet) {
                    final photo = pet['avatarUrl']?.toString() ?? '';
                    final bio = pet['bio']?.toString() ?? '';
                    final breed = pet['breed']?.toString() ?? '';
                    final highlights = List<Json>.from(pet['highlights'] ?? []);
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CircleAvatar(
                              radius: 32,
                              backgroundImage: photo.isEmpty
                                  ? null
                                  : NetworkImage(publicMediaUrl(photo)),
                              child: photo.isEmpty
                                  ? const Icon(Icons.pets_rounded, size: 28)
                                  : null,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          pet['name']?.toString() ?? 'Thú cưng',
                                          style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      if (pet['isMissing'] == true)
                                        const Chip(
                                          avatar: Icon(Icons.search, size: 16),
                                          label: Text('Đang tìm'),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                    ],
                                  ),
                                  Text(
                                    [
                                          pet['species']?.toString() ?? '',
                                          if (breed.isNotEmpty) breed,
                                        ]
                                        .where((value) => value.isNotEmpty)
                                        .join(' · '),
                                  ),
                                  if (bio.isNotEmpty) ...[
                                    const SizedBox(height: 5),
                                    Text(bio),
                                  ],
                                  if (highlights.isNotEmpty) ...[
                                    const SizedBox(height: 10),
                                    const Text(
                                      'Tin nổi bật',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    SizedBox(
                                      height: 70,
                                      child: ListView.separated(
                                        scrollDirection: Axis.horizontal,
                                        itemCount: highlights.length,
                                        separatorBuilder: (_, _) =>
                                            const SizedBox(width: 8),
                                        itemBuilder: (context, index) {
                                          final post = highlights[index];
                                          final media =
                                              (post['mediaUrls'] as List? ??
                                                      const [])
                                                  .firstOrNull
                                                  ?.toString() ??
                                              '';
                                          return InkWell(
                                            onTap: widget.onPostSelected == null
                                                ? null
                                                : () {
                                                    Navigator.pop(context);
                                                    widget.onPostSelected!(
                                                      post,
                                                    );
                                                  },
                                            child: CircleAvatar(
                                              radius: 32,
                                              backgroundImage: media.isEmpty
                                                  ? null
                                                  : NetworkImage(
                                                      publicMediaUrl(media),
                                                    ),
                                              child: media.isEmpty
                                                  ? const Icon(Icons.pets)
                                                  : null,
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
                const SizedBox(height: 26),
                const Text(
                  'Bài viết',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                if (posts.isEmpty)
                  const Text('Chưa có bài viết.')
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 3,
                          crossAxisSpacing: 3,
                        ),
                    itemCount: posts.length,
                    itemBuilder: (context, index) {
                      final post = posts[index];
                      final media = (post['mediaUrls'] as List? ?? [])
                          .firstOrNull
                          ?.toString();
                      return InkWell(
                        onTap: widget.onPostSelected == null
                            ? null
                            : () {
                                Navigator.pop(context);
                                widget.onPostSelected!({
                                  ...post,
                                  'author': user,
                                  'authorId': widget.userId,
                                });
                              },
                        child: media == null || media.isEmpty
                            ? const ColoredBox(
                                color: Color(0xFFFFE9DF),
                                child: Icon(Icons.pets),
                              )
                            : CachedNetworkImage(
                                imageUrl: publicMediaUrl(media),
                                fit: BoxFit.cover,
                                errorWidget: (_, _, _) => const ColoredBox(
                                  color: Color(0xFFFFE9DF),
                                  child: Icon(Icons.broken_image_outlined),
                                ),
                              ),
                      );
                    },
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
