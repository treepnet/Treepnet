import 'package:database_client/database_client.dart';
import 'package:posts_repository/src/post_stats_hub.dart';
import 'package:shared/shared.dart';
import 'package:user_repository/user_repository.dart';

/// {@template posts_repository}
/// A package that manages posts flow.
/// {@endtemplate}
class PostsRepository implements PostsBaseRepository {
  /// {@macro posts_repository}
  PostsRepository({required DatabaseClient databaseClient})
    : _databaseClient = databaseClient,
      _statsHub = PostStatsHub(databaseClient),
      _commentStatsHub = CommentStatsHub(databaseClient);

  final DatabaseClient _databaseClient;
  final PostStatsHub _statsHub;
  final CommentStatsHub _commentStatsHub;

  /// Keeps a post by [ownerId], its counts and its comments on the phone
  /// while a screen shows them. Close it when the screen goes.
  SyncScope postScope({required String postId, required String ownerId}) =>
      _databaseClient.postScope(postId: postId, ownerId: ownerId);

  /// Posts the user just deleted, hid or archived, and authors they blocked:
  /// screens with their own list of posts drop them (see [PostRemoval]).
  Stream<PostRemoval> get postRemovals => _databaseClient.postRemovals;

  /// The live counts and viewer state a post card shows for [postId]. All
  /// cards share one query (see [PostStatsHub]).
  Stream<PostStats> statsOf({required String postId}) =>
      _statsHub.statsOf(postId);

  /// A comment's likes and liked-by state. Every comment on screen shares
  /// one query (see [CommentStatsHub]).
  Stream<CommentStats> commentStatsOfComment({required String commentId}) =>
      _commentStatsHub.statsOf(commentId);

  @override
  Stream<Map<String, PostStats>> postStatsOf({
    required List<String> postIds,
  }) => _databaseClient.postStatsOf(postIds: postIds);

  @override
  Stream<Map<String, CommentStats>> commentStatsOf({
    required List<String> commentIds,
  }) => _databaseClient.commentStatsOf(commentIds: commentIds);

  @override
  Future<List<Post>> getPage({
    required int offset,
    required int limit,
    PostOrder order = PostOrder.newest,
  }) => _databaseClient.getPage(
    offset: offset,
    limit: limit,
    order: order,
  );

  @override
  Future<int?> feedPositionOf({
    required String postId,
    PostOrder order = PostOrder.newest,
  }) => _databaseClient.feedPositionOf(postId: postId, order: order);

  @override
  Future<void> like({
    required String id,
    bool post = true,
    bool? liked,
  }) => _databaseClient.like(id: id, post: post, liked: liked);

  @override
  Future<void> wishlist({required String id, bool? wished}) =>
      _databaseClient.wishlist(id: id, wished: wished);

  @override
  Future<Post?> createPost({
    required String id,
    required String caption,
    required String media,
    String? location,
    String? locationCountry,
    String? locationRegion,
    String? locationName,
    double? locationLat,
    double? locationLng,
    bool isWish = false,
  }) => _databaseClient.createPost(
    id: id,
    caption: caption,
    media: media,
    location: location,
    locationCountry: locationCountry,
    locationRegion: locationRegion,
    locationName: locationName,
    locationLat: locationLat,
    locationLng: locationLng,
    isWish: isWish,
  );

  /// Broadcasts the exact `(lat, lng)` of every post by [userId] that has a
  /// picked location — one map marker per post.
  Stream<List<({double lat, double lng, String? name})>> visitedPointsOf({
    required String userId,
  }) => _databaseClient.visitedPointsOf(userId: userId);

  /// Every post by [userId] that has a picked location, as its pin with its
  /// small picture, newest first (the travel globe's photos on their pins).
  @override
  Stream<List<TravelPin>> postPinsOf({required String userId}) =>
      _databaseClient.postPinsOf(userId: userId);

  @override
  Stream<List<({double lat, double lng, String? name})>> storyPointsOf({
    required String userId,
  }) => _databaseClient.storyPointsOf(userId: userId);

  /// Broadcasts a map of ISO 3166-2 region code to the number of posts [userId]
  /// has placed there, used to shade the travel map by density; story pins
  /// too, [withStories].
  Stream<Map<String, int>> visitedRegionCountsOf({
    required String userId,
    bool withStories = true,
  }) => _databaseClient.visitedRegionCountsOf(
    userId: userId,
    withStories: withStories,
  );

  @override
  Future<TravelMap?> travelMapOf({
    required String userId,
    bool fresh = false,
  }) => _databaseClient.travelMapOf(userId: userId, fresh: fresh);

  @override
  Stream<TravelMap> wishlistGlobeOf({required String userId}) =>
      _databaseClient.wishlistGlobeOf(userId: userId);

  @override
  Future<TravelMap> wishlistGlobeOnce({required String userId}) =>
      _databaseClient.wishlistGlobeOnce(userId: userId);

  @override
  TravelMap? wishlistGlobeKept({required String userId}) =>
      _databaseClient.wishlistGlobeKept(userId: userId);

  @override
  void refreshWishlistGlobes() => _databaseClient.refreshWishlistGlobes();

  @override
  Stream<int> wishlistCountOf({required String userId}) =>
      _databaseClient.wishlistCountOf(userId: userId);

  @override
  Future<TravelPin?> wishPinOf({required String postId}) =>
      _databaseClient.wishPinOf(postId: postId);

  @override
  Future<TrendsGlobe> trendsGlobe() => _databaseClient.trendsGlobe();

  /// Replaces the user's marked regions.
  Future<void> setVisitedRegions({
    required String userId,
    required Set<String> regionIsos,
  }) => _databaseClient.setVisitedRegions(
    userId: userId,
    regionIsos: regionIsos,
  );

  @override
  Future<String?> deletePost({required String id}) =>
      _databaseClient.deletePost(id: id);

  @override
  Stream<bool> isLiked({
    required String id,
    String? userId,
    bool post = true,
  }) => _databaseClient.isLiked(id: id, userId: userId, post: post);

  @override
  Future<void> bookmarkPost({required String postId}) =>
      _databaseClient.bookmarkPost(postId: postId);

  @override
  Future<void> hidePost({required String postId}) =>
      _databaseClient.hidePost(postId: postId);

  @override
  Stream<bool> isBookmarked({required String postId, String? userId}) =>
      _databaseClient.isBookmarked(postId: postId, userId: userId);

  @override
  Stream<Set<String>> savedPostIds() => _databaseClient.savedPostIds();

  @override
  Future<List<Post>> getSavedPosts({required int offset, required int limit}) =>
      _databaseClient.getSavedPosts(offset: offset, limit: limit);

  @override
  Future<void> archivePost({required String postId}) =>
      _databaseClient.archivePost(postId: postId);

  @override
  Stream<bool> isArchived({required String postId, String? userId}) =>
      _databaseClient.isArchived(postId: postId, userId: userId);

  @override
  Future<List<Post>> getArchivedPosts({
    required int offset,
    required int limit,
  }) => _databaseClient.getArchivedPosts(offset: offset, limit: limit);

  @override
  Stream<int> postsAmountOf({required String userId}) =>
      _databaseClient.postsAmountOf(userId: userId);

  @override
  Stream<List<Post>> postsOf({String? userId, int? limit}) =>
      _databaseClient.postsOf(userId: userId, limit: limit);

  @override
  Stream<List<Post>> postsInRegion({
    required String userId,
    required String iso,
  }) => _databaseClient.postsInRegion(userId: userId, iso: iso);

  @override
  Stream<List<Post>> postsAtPoint({
    required String userId,
    required double lat,
    required double lng,
    // Tight (~22 m): distinct pins in the same region must stay separate,
    // while hand-drops aimed at one spot still group. Matches story pins.
    double radiusDegrees = 0.0002,
  }) => _databaseClient.postsAtPoint(
    userId: userId,
    lat: lat,
    lng: lng,
    radiusDegrees: radiusDegrees,
  );

  @override
  Future<Post?> updatePost({
    required String id,
    String? caption,
  }) => _databaseClient.updatePost(id: id, caption: caption);

  @override
  Stream<List<Comment>> commentsOf({required String postId}) =>
      _databaseClient.commentsOf(postId: postId);

  @override
  Future<void> createComment({
    required String content,
    required String postId,
    required String userId,
    String? repliedToCommentId,
  }) => _databaseClient.createComment(
    content: content,
    postId: postId,
    userId: userId,
    repliedToCommentId: repliedToCommentId,
  );

  @override
  Future<void> deleteComment({required String id}) =>
      _databaseClient.deleteComment(id: id);

  @override
  Stream<List<Comment>> repliedCommentsOf({required String commentId}) =>
      _databaseClient.repliedCommentsOf(commentId: commentId);

  @override
  Future<Post?> getPostBy({required String id}) =>
      _databaseClient.getPostBy(id: id);

  @override
  Future<List<User>> getPostLikers({
    required String postId,
    int limit = 30,
    int offset = 0,
  }) => _databaseClient.getPostLikers(
    postId: postId,
    limit: limit,
    offset: offset,
  );

  @override
  Future<List<User>> getPostWishlisters({
    required String postId,
    int limit = 30,
    int offset = 0,
  }) => _databaseClient.getPostWishlisters(
    postId: postId,
    limit: limit,
    offset: offset,
  );
}
