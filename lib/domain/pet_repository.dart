import 'dart:typed_data';

typedef Json = Map<String, dynamic>;

abstract class PetRepository {
  Future<Json> load();
  Future<Json> feedPage(int page, {int limit = 50});
  Future<Json> mediaFeedPage(int page, {int limit = 20});
  Future<Json> postDetail(String id);
  Future<void> authenticate(String email, String password, String? name);
  Future<void> logout();
  Future<void> create(String resource, Json data);
  Future<void> like(String id);
  Future<Json> addComment(String postId, String content, {String? parentId});
  Future<Json> comments(String postId, {String? cursor, int limit = 30});
  Future<Json> toggleCommentLike(String postId, String commentId);
  bool isSaved(String id);
  Future<void> toggleSaved(String id);
  Future<void> repost(String id);
  Future<void> updatePet(String id, Json data);
  Future<List<Json>> storyArchive(String petId);
  Future<Json> rescueTag(String petId);
  Future<Json> setRescueTag(String petId, bool enabled);
  Future<Json> rotateRescueTag(String petId);
  Future<List<Json>> rescueTagReports(String petId);
  Future<Json> publicRescueTag(String code);
  Future<void> reportRescueTag(String code, Json data);
  Future<void> updateMedical(String id, Json data);
  Future<void> deleteMedical(String id);
  Future<void> updateProfile(Json data);
  Future<void> updatePost(String id, Json data);
  Future<void> deletePost(String id);
  Future<String> uploadImage(List<int> bytes, String extension);
  Future<String> uploadMedicalAttachment(List<int> bytes, String extension);
  Future<Uint8List> readMedicalAttachment(String url);
  Future<String> uploadVideo(List<int> bytes);
  Future<void> updateLocation(double latitude, double longitude);
  Future<void> resolve(String id);
  Future<void> reportSighting(String sosId, Json data);
  Future<List<Json>> sightings(String sosId);
  Future<Json?> sosDetail(String sosId);
  Future<Json> followState(String userId);
  Future<Json> setFollowing(String userId, bool following);
  Future<Json> search(String query, {int page = 1});
  Future<List<Json>> suggestedUsers();
  Future<Json> publicProfile(String userId);
  Future<List<Json>> messages(String roomId);
  Future<Json> messagePage(String roomId, {String? cursor, int limit = 50});
  Future<Json> startChat(String userId);
  Future<void> markRoomRead(String roomId);
  Future<void> markNotificationRead(String id);
  Future<Json> notificationPage({String? cursor, int limit = 50});
  Future<void> sendMessage(
    String roomId,
    String content, {
    String? mediaUrl,
    String? postId,
  });
  Stream<Json> get events;
  bool get demo;
  String? get userId;
}
