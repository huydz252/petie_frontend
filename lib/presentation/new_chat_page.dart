import 'dart:async';

import 'package:flutter/material.dart';

import '../core/media_url.dart';
import '../domain/pet_repository.dart';

class NewChatPage extends StatefulWidget {
  const NewChatPage({super.key, required this.repository});

  final PetRepository repository;

  @override
  State<NewChatPage> createState() => _NewChatPageState();
}

class _NewChatPageState extends State<NewChatPage> {
  final searchController = TextEditingController();
  Timer? debounce;
  List<Json> users = [];
  bool loading = true;
  String? error;
  int requestId = 0;

  @override
  void initState() {
    super.initState();
    _loadSuggestions();
  }

  @override
  void dispose() {
    requestId++;
    debounce?.cancel();
    searchController.dispose();
    super.dispose();
  }

  Future<void> _loadSuggestions() async {
    final currentRequest = ++requestId;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await widget.repository.suggestedUsers();
      if (!mounted || currentRequest != requestId) return;
      setState(() => users = result.where(_isOtherUser).toList());
    } catch (_) {
      if (!mounted || currentRequest != requestId) return;
      setState(() => error = 'Không tải được người dùng gợi ý.');
    } finally {
      if (mounted && currentRequest == requestId) {
        setState(() => loading = false);
      }
    }
  }

  void _queryChanged(String value) {
    debounce?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      _loadSuggestions();
      return;
    }
    final currentRequest = ++requestId;
    setState(() {
      loading = true;
      error = null;
    });
    debounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final result = await widget.repository.search(query);
        if (!mounted || currentRequest != requestId) return;
        setState(
          () =>
              users = List<Json>.from(result['users'] ?? [])
                  .where(_isOtherUser)
                  .toList(),
        );
      } catch (_) {
        if (!mounted || currentRequest != requestId) return;
        setState(() => error = 'Không tìm được người dùng. Hãy thử lại.');
      } finally {
        if (mounted && currentRequest == requestId) {
          setState(() => loading = false);
        }
      }
    });
  }

  bool _isOtherUser(Json user) {
    final id = user['id']?.toString();
    return id != null && id.isNotEmpty && id != widget.repository.userId;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        'Tin nhắn mới',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
    ),
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: TextField(
              controller: searchController,
              autofocus: true,
              onChanged: _queryChanged,
              decoration: InputDecoration(
                hintText: 'Tìm người nhận',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Xóa tìm kiếm',
                        onPressed: () {
                          searchController.clear();
                          _queryChanged('');
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              searchController.text.trim().isEmpty
                  ? 'Gợi ý cho bạn'
                  : 'Tài khoản',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          if (loading) const LinearProgressIndicator(minHeight: 2),
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                error!,
                style: const TextStyle(color: Colors.redAccent),
              ),
            ),
          Expanded(
            child: users.isEmpty && !loading
                ? Center(
                    child: Text(
                      searchController.text.trim().isEmpty
                          ? 'Chưa có người dùng gợi ý'
                          : 'Không tìm thấy tài khoản',
                    ),
                  )
                : ListView.builder(
                    itemCount: users.length,
                    itemBuilder: (context, index) {
                      final user = users[index];
                      final avatar = user['avatarUrl']?.toString();
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 5,
                        ),
                        leading: CircleAvatar(
                          radius: 25,
                          backgroundImage: avatar == null || avatar.isEmpty
                              ? null
                              : NetworkImage(publicMediaUrl(avatar)),
                          child: avatar == null || avatar.isEmpty
                              ? const Icon(Icons.pets_rounded)
                              : null,
                        ),
                        title: Text(
                          user['fullName']?.toString() ?? 'Người bạn Petie',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.pop(context, user),
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
  );
}
