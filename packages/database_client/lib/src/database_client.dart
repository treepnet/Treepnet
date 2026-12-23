import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:database_client/src/invite_badge.dart';
import 'package:database_client/src/comment_stats.dart';
import 'package:database_client/src/post_removal.dart';
import 'package:database_client/src/post_stats.dart';
import 'package:database_client/src/server_snapshots.dart';
import 'package:database_client/src/travel_map.dart';
import 'package:database_client/src/trends_globe.dart';
import 'package:powersync_repository/powersync_repository.dart';
import 'package:shared/shared.dart';
import 'package:user_repository/user_repository.dart';

/// User base repository.
abstract class UserBaseRepository {
  /// The id of the currently authenticated user.
  String? get currentUserId;

  /// Broadcasts the user profile identified by [id].
  Stream<User> profile({required String id});

  /// The public profile (name, username, avatar) of each of [ids], live, from
  /// one query — keyed by id; ids not on this device are left out.
  Stream<Map<String, User>> profilesOf({required List<String> ids});

  /// Clears the signed-in user's push token on the server right away, not
  /// through the local upload queue (which signing out wipes).
  Future<void> clearPushTokenOnServer();

  /// Saves the signed-in user's push token and/or app language on the
  /// server right away. They went through the phone's profile row, which
  /// right after a sign-in isn't there yet (the database starts empty): the
  /// write changed nothing, and likes, comments and follows sent no push.
  Future<void> savePushSettingsOnServer({String? pushToken, String? lang});

  /// Updates currently authenticated database user's metadata.
  Future<void> updateUser({
    String? fullName,
    String? email,
    String? username,
    String? avatarUrl,
    String? pushToken,
    String? bio,
    String? birthday,
    String? telegram,
    String? website,
    String? instagram,
    String? gender,
    String? lang,
    bool clearAvatar = false,
    bool clearWebsite = false,
  });

  /// Updates the [bio] ("About") text of the profile identified by [userId],
  /// writing straight to the `profiles` table (PowerSync uploads the change).
  Future<void> updateUserBio({required String userId, required String bio});

  /// Marks the intro as seen for the current user.
  Future<void> completeOnboarding();

  /// Blocks [blockedId] on behalf of [userId].
  Future<void> blockUser({required String userId, required String blockedId});

  /// Unblocks [blockedId] on behalf of [userId].
  Future<void> unblockUser({required String userId, required String blockedId});

  /// Whether [userId] has blocked [otherUserId].
  Stream<bool> isBlocked({
    required String userId,
    required String otherUserId,
  });

  /// Streams the profiles [userId] has blocked, newest first.
  Stream<List<User>> blockedUsers({required String userId});

  /// Streams the ids of everyone [userId] blocked or was blocked by.
  Stream<Set<String>> blockedPeersOf({required String userId});

  /// Sets whether the profile identified by [userId] is [isPrivate].
  Future<void> updatePrivacy({
    required String userId,
    required bool isPrivate,
  });

  /// Follows the user [followToId] ([followerId] is the signed-in user): a
  /// request (pending) for a private account. Already following or asked:
  /// nothing. It never unfollows — that is [unfollow].
  Future<void> follow({
    required String followToId,
    String? followerId,
  });

  /// Unfollow from user profile, identified by [unfollowId].
  Future<void> unfollow({required String unfollowId, String? unfollowerId});

  /// Removes follower from followers of current users.
  Future<void> removeFollower({required String id});

  /// Check if the user identified by [followerId] is followed to
  /// the user identified by [userId].
  Future<bool> isFollowed({
    required String userId,
    String? followerId,
  });

  /// Returns realtime stream of followings status of the user identified by
  /// [followerId] to the user identified by [userId]. Only an *accepted*
  /// follow counts — a pending request is not "following" for gating purposes.
  Stream<bool> followingStatus({
    required String userId,
    String? followerId,
  });

  /// Realtime relationship of [followerId] to [userId], one of `none`,
  /// `pending` (a follow request awaiting approval) or `accepted`.
  Stream<String> followState({required String userId, String? followerId});

  /// Approves the pending follow request from [requesterId] to the current
  /// user, turning it into an accepted follow.
  Future<void> acceptFollowRequest({required String requesterId});

  /// Rejects and removes the pending follow request from [requesterId].
  Future<void> declineFollowRequest({required String requesterId});

  /// Returns followings count of the user identified by [userId].
  Stream<int> followersCountOf({required String userId});

  /// Returns count of followings of the user identified by [userId].
  Stream<int> followingsCountOf({required String userId});

  /// Returns a list of followers of the user identified by [userId]:
  /// [limit] of them (null: the first 200) from [offset], newest first.
  Future<List<User>> getFollowers({String? userId, int? limit, int offset = 0});

  /// Returns a list of followings of the user identified by [userId]:
  /// [limit] of them (null: the first 200) from [offset], newest first.
  Future<List<User>> getFollowings({
    String? userId,
    int? limit,
    int offset = 0,
  });

  /// Emits when [userId]'s followers may have changed (and once at the
  /// start): someone followed them, or was removed.
  Stream<void> followersChanged({required String userId});

  /// Looks up into a database a returns users associated with the provided
  /// [query].
  Future<List<User>> searchUsers({
    required int limit,
    required int offset,
    required String? query,
    String? userId,
  });

  /// People the current user does not follow yet — the "Discover people"
  /// suggestions. Excludes the current user and everyone they already follow.
  Future<List<User>> suggestedUsers({int limit = 50});

  /// The user's verification badge tier, 0-6 — earned purely by inviting
  /// people, per [kInviteBadgeRungs]. See [inviteBadgeStatusOf] for the full
  /// picture (expiry, progress).
  Stream<int> travelTierOf({required String userId});

  /// Live badge state for the invite screen: invites, tier, expiry, next rung.
  Stream<InviteBadgeStatus> inviteBadgeStatusOf({required String userId});

  /// The user's story highlights, newest first.
  Stream<List<StoryHighlight>> storyHighlightsOf({required String userId});

  /// Stories inside a highlight, oldest first (playback order).
  Stream<List<Story>> highlightStoriesOf({required String highlightId});

  /// Creates a highlight from [storyIds]; the first story becomes the cover.
  Future<void> createStoryHighlight({
    required String userId,
    required String name,
    required List<String> storyIds,
    String? coverUrl,
  });

  /// Removes a highlight and its items.
  Future<void> deleteStoryHighlight({required String highlightId});

  /// Whether [storyId] is pinned anywhere — to a place or inside a highlight.
  Future<bool> isStoryPinned({required String storyId});

  /// Removes [storyId] from every place and highlight, and clears its own map
  /// location — but keeps the story row itself.
  Future<void> unpinStoryEverywhere({required String storyId});

  /// Profiles [userId] has saved (bookmarked), newest first.
  Stream<List<User>> savedProfilesOf({required String userId});

  /// Whether [userId] has saved [profileId].
  Stream<bool> isProfileSaved({
    required String userId,
    required String profileId,
  });

  /// Saves [profileId] to [userId]'s saved profiles.
  Future<void> saveProfile({
    required String userId,
    required String profileId,
  });

  /// Removes [profileId] from [userId]'s saved profiles.
  Future<void> unsaveProfile({
    required String userId,
    required String profileId,
  });

  /// Replaces the user's marked regions with [regionIsos].
  Future<void> setVisitedRegions({
    required String userId,
    required Set<String> regionIsos,
  });

  /// Realtime activity feed for [userId]: likes and comments on their posts and
  /// new followers, newest first.
  Stream<List<NotificationItem>> notificationsOf({required String userId});

  /// How many of those arrived since [markNotificationsSeen] was last called.
  ///
  /// Notifications are synthesised from other tables and have no read flag, so
  /// this is a timestamp comparison against `profiles.notifications_seen_at`.
  Stream<int> unreadNotificationsCount({required String userId});

  /// Moves the watermark to now, clearing the notification badge.
  Future<void> markNotificationsSeen({required String userId});

  /// Records that the current user was invited via [handle] (a username or
  /// user id from an invite link). Returns a status: `ok` (recorded),
  /// `already` (you were already invited), `self` (your own code), or
  /// `unknown` (no such user).
  Future<String> redeemReferral({required String handle});

  /// The signed-in user is here now (the app's foreground beat): one call to
  /// the server, nothing on the phone. Quiet when it can't get through.
  Future<void> touchPresence();

  /// Tells the server which phone, app version and OS this install is
  /// (report_device, migrations 036-037: the admin's Devices page), with the
  /// signed-in user, or before anyone has signed in. [deviceId] is the
  /// install's own random id. Throws when it can't get through.
  Future<void> reportDevice({
    required String deviceId,
    required String platform,
    required String appVersion,
    required int build,
    String? osVersion,
    String? model,
  });
}

/// The order of a list of posts ([PostsBaseRepository.getPage]).
enum PostOrder {
  /// Newest first.
  newest,

  /// The home feed: posts by the people you follow and your own first, then
  /// everyone else's; each part newest first. A new account still sees posts.
  feed,

  /// Trends: the last 14 days first, then everything older; each part by
  /// score — likes plus twice the comments, plus one, divided by the age in
  /// days plus two, so a post fades as it ages.
  trending,
}

/// A page of posts the server couldn't send (offline, a timeout, an error).
///
/// It used to come back as a short page, which every list read as its end:
/// the feed stopped for good after one network blip. [posts] is what the
/// phone could add on its own (possibly nothing): show it, and ask for the
/// same page again rather than the next one.
class PostsPageIncomplete implements Exception {
  /// A page whose server part failed with [cause]; [posts] came from the
  /// phone.
  const PostsPageIncomplete(this.posts, this.cause);

  /// The page's posts that came from the phone.
  final List<Post> posts;

  /// Why the server part failed.
  final Object cause;

  @override
  String toString() => 'PostsPageIncomplete(${posts.length} local): $cause';
}

/// A post that couldn't be read (offline, a server error) — not the same as
/// one that doesn't exist or can't be seen, for which [PostsBaseRepository
/// .getPostBy] returns null. It used to return null for both, so a post that
/// failed to load read "No post found", with no way to try again.
class PostLoadFailed implements Exception {
  /// A post whose read failed with [cause].
  const PostLoadFailed(this.cause);

  /// Why it failed.
  final Object cause;

  @override
  String toString() => 'PostLoadFailed: $cause';
}

/// Abstract base class for a posts repository.
abstract class PostsBaseRepository {
  /// Reads the associated post from the database by the [id].
  /// Null when it doesn't exist or the user may not see it; throws
  /// [PostLoadFailed] when it couldn't be read.
  Future<Post?> getPostBy({required String id});

  /// Fetches the profiles of users who liked post, found by [postId].
  Future<List<User>> getPostLikers({
    required String postId,
    int limit = 30,
    int offset = 0,
  });

  /// Likes or unlikes the post (or, with `post: false`, the comment) [id].
  /// [liked] sets the outcome (a double tap only ever likes); null flips it.
  Future<void> like({
    required String id,
    bool post = true,
    bool? liked,
  });

  /// Puts the post [id] on the user's wishlist or takes it off; [wished]
  /// sets the outcome, null flips it. The server takes only someone else's
  /// post with a place.
  Future<void> wishlist({required String id, bool? wished});

  /// The people who have the post [postId] on their wishlist, newest first.
  Future<List<User>> getPostWishlisters({
    required String postId,
    int limit = 30,
    int offset = 0,
  });

  /// [userId]'s wishlist as their globe shows it, from the server
  /// (`wishlist_globe`): a pin per post the viewer may see, newest first, and
  /// how many of them are in each region. Asked again whenever the user's
  /// own wishlist changes on this phone, so their own globe follows it.
  Stream<TravelMap> wishlistGlobeOf({required String userId});

  /// [userId]'s wishlist globe once, as [wishlistGlobeOf] first gives it,
  /// for Home's globes: kept half a minute, so a feed scrolled through one
  /// person's posts asks once, not for every card. The user's own is never
  /// kept (it changes on this phone). An answer no different from the one
  /// kept is the one kept (a globe given it draws nothing anew). When the
  /// server can't be reached: the one kept before, or, with none, the error.
  Future<TravelMap> wishlistGlobeOnce({required String userId});

  /// [userId]'s wishlist globe kept from an earlier [wishlistGlobeOnce],
  /// however old: shown at once while it is asked for again. Null: none
  /// kept (the user's own never is).
  TravelMap? wishlistGlobeKept({required String userId});

  /// The wishlist globes kept are asked for again the next time
  /// ([wishlistGlobeOnce]), however new (the user asked for a fresh feed);
  /// they still show meanwhile ([wishlistGlobeKept]).
  void refreshWishlistGlobes();

  /// How many posts are on [userId]'s wishlist (those its globe shows: only
  /// a post with a place goes on one): at once as [wishlistGlobeOnce] has
  /// it, then again each time their wishlist globe is asked for anew (their
  /// profile refreshed, the user's own wishlist changed). Nothing when it
  /// can't be had.
  Stream<int> wishlistCountOf({required String userId});

  /// The spot of the wish [postId] (a wish of its author's own, see
  /// `Post.isWish`), with its small photo, if the phone has it: the user's
  /// own and those of the people they follow (Home's).
  Future<TravelPin?> wishPinOf({required String postId});

  /// The counts and the viewer's state for every post in [postIds], in one
  /// live query, keyed by post id. A post that isn't on this device is left
  /// out.
  Stream<Map<String, PostStats>> postStatsOf({required List<String> postIds});

  /// Likes and liked-by state for each of [commentIds], in one live query,
  /// keyed by comment id — see [CommentStats].
  Stream<Map<String, CommentStats>> commentStatsOf({
    required List<String> commentIds,
  });

  /// Returns a real-time stream of whether the post by [id] is liked by user
  /// identified by [userId].
  Stream<bool> isLiked({
    required String id,
    String? userId,
    bool post = true,
  });

  /// Toggles the saved (bookmarked) state of the post identified by [postId]
  /// for the currently authenticated user.
  Future<void> bookmarkPost({required String postId});

  /// Returns a real-time stream of whether the post identified by [postId] is
  /// saved (bookmarked) by the user identified by [userId].
  Stream<bool> isBookmarked({required String postId, String? userId});

  /// The ids of the posts the current user has saved, live — so a list of
  /// them can drop one the moment it is unsaved.
  Stream<Set<String>> savedPostIds();

  /// Returns the page of posts saved (bookmarked) by the currently
  /// authenticated user with provided [offset] and [limit].
  Future<List<Post>> getSavedPosts({
    required int offset,
    required int limit,
  });

  /// Toggles the archived state of the post identified by [postId] for the
  /// currently authenticated user.
  Future<void> archivePost({required String postId});

  /// Keeps the post identified by [postId] out of the current user's feed
  /// ("Don't show again"). Stored on this device only.
  Future<void> hidePost({required String postId});

  /// Returns a real-time stream of whether the post identified by [postId] is
  /// archived by the user identified by [userId].
  Stream<bool> isArchived({required String postId, String? userId});

  /// Returns the page of posts archived by the currently authenticated user
  /// with provided [offset] and [limit].
  Future<List<Post>> getArchivedPosts({
    required int offset,
    required int limit,
  });

  /// Returns the page of posts with provided [offset] and [limit], in
  /// [order].
  Future<List<Post>> getPage({
    required int offset,
    required int limit,
    PostOrder order = PostOrder.newest,
  });

  /// How many posts come before [postId] in [getPage]'s [order] (its offset
  /// there), or null when it isn't in that list (deleted, hidden, not
  /// visible).
  Future<int?> feedPositionOf({
    required String postId,
    PostOrder order = PostOrder.newest,
  });

  /// Create a new post with provided details; a wish of the user's own
  /// instead, [isWish] (a post marked so on the server, kept on the phone as
  /// `wish_posts`: no list of posts shows it).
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
  });

  /// Returns a real-time stream mapping each ISO 3166-2 region code to the
  /// number of posts and story pins [userId] has placed there (plus regions
  /// marked visited without either) — used to shade each region on the
  /// travel map by density. Without [withStories], the posts and marked
  /// regions alone (stories switched off in the app).
  Stream<Map<String, int>> visitedRegionCountsOf({
    required String userId,
    bool withStories = true,
  });

  /// [userId]'s travel globe from the server (regions and pins, each post's
  /// pin with its id and photo), for the new feed and Trends: they show
  /// anyone's, followed or not, and the phone keeps only followed people's
  /// posts. Kept a few minutes; [fresh] asks the server again (a post newer
  /// than the one kept). Null when the server shows none (a private profile
  /// not followed). When the server can't be reached: the one fetched
  /// before — or, with none, the error, for the caller to try again later.
  Future<TravelMap?> travelMapOf({
    required String userId,
    bool fresh = false,
  });

  /// Trends' globe from the server: every post the user may see that has
  /// a spot, the most popular first (as Trends ranks them), with its photo
  /// and whose it is; and the regions, by how many of those posts are
  /// there. Not kept: each call asks the server.
  Future<TrendsGlobe> trendsGlobe();

  /// Returns a real-time stream of the exact `(lat, lng)` of every post by
  /// [userId] that has a picked location — one marker per post on the map.
  Stream<List<({double lat, double lng, String? name})>> visitedPointsOf({
    required String userId,
  });

  /// Every post by [userId] that has a picked location, as its pin on the
  /// travel globe, newest first: the same posts in the same order as
  /// [visitedPointsOf], each with its id and the small copy of its first
  /// picture (a video's first frame, else the photo's thumbnail, else the
  /// photo). No picture: null — also for someone else's post whose upload
  /// hasn't finished (its files are only on their phone).
  Stream<List<TravelPin>> postPinsOf({required String userId});

  /// Returns a real-time stream of the `(lat, lng, name)` of every story by
  /// [userId] that is pinned to a place — one per pin, read from the pins
  /// themselves, so removing one removes its marker. Ignores `expires_at`, so
  /// a pin stays on the map even after the 24h story itself has expired.
  Stream<List<({double lat, double lng, String? name})>> storyPointsOf({
    required String userId,
  });

  /// Deletes the post with provided [id].
  /// Returns the optional `id` of the deleted post.
  Future<String?> deletePost({required String id});

  /// Updates the post with provided [id] and optional parameters to update.
  Future<Post?> updatePost({required String id, String? caption});

  /// Returns the stream of real-time posts of the current user.
  ///
  /// [limit] caps the reactive window (for scroll pagination); null = all posts.
  Stream<List<Post>> postsOf({String? userId, int? limit});

  /// Posts by [userId] placed in the ISO 3166-2 region [iso].
  Stream<List<Post>> postsInRegion({
    required String userId,
    required String iso,
  });

  /// Posts by [userId] placed within [radiusDegrees] of ([lat], [lng]).
  ///
  /// A radius rather than an exact match: each post's pin is dropped by hand,
  /// so two posts from the same spot never carry identical coordinates. Kept
  /// tight (~22 m) so distinct pins in one region don't bleed together, while
  /// hand-drops aimed at the same place still group.
  Stream<List<Post>> postsAtPoint({
    required String userId,
    required double lat,
    required double lng,
    double radiusDegrees = 0.0002,
  });

  /// Returns a stream of amount of posts of the user identified by [userId].
  Stream<int> postsAmountOf({required String userId});

  /// Returns a stream of comments of the post identified by [postId].
  Stream<List<Comment>> commentsOf({required String postId});

  /// Returns a stream of replied comments of the comment identified by
  /// [commentId].
  Stream<List<Comment>> repliedCommentsOf({required String commentId});

  /// Created a comment with provided details.
  Future<void> createComment({
    required String content,
    required String postId,
    required String userId,
    String? repliedToCommentId,
  });

  /// Delete the comment by associated [id].
  Future<void> deleteComment({required String id});
}

/// The abstract base class for a stories repository.
abstract class StoriesBaseRepository {
  /// {@macro stories_base_repository}
  const StoriesBaseRepository();

  /// Broadcasts the stream of the stories from the database.
  Stream<List<Story>> getStories({
    required String userId,
    bool includeAuthor = true,
  });

  /// Every active story the signed-in user may see, from everyone, oldest
  /// first — one live query that every story ring reads from (see
  /// `ActiveStories` in stories_repository). Without author profiles.
  Stream<List<Story>> activeStories();

  /// The single story identified by [id] (with its author), or `null` if it no
  /// longer exists. Not filtered by expiry, so a shared story still resolves.
  Future<Story?> getStoryBy({required String id});

  /// The user's expired stories — everything past its 24h window, newest
  /// first. Only ever shown to the author.
  Stream<List<Story>> archivedStoriesOf({required String userId});

  /// Stories the owner of [userId]'s map hand-pinned to one place.
  ///
  /// Nothing lands here on its own: unlike the location a story was shot at,
  /// these are chosen out of the archive. [lat]/[lng] narrow it to a single pin;
  /// leave them null for every story pinned anywhere in [regionIso].
  Stream<List<Story>> locationStoriesOf({
    required String userId,
    required String regionIso,
    double? lat,
    double? lng,
    double radiusDegrees = 0.0002,
  });

  /// Pins [storyId] to a place. Doing it twice is a no-op.
  Future<void> pinStoryToLocation({
    required String userId,
    required String storyId,
    required String regionIso,
    double? lat,
    double? lng,
  });

  /// Pins [storyId] to a place (and marks it there on the map) and adds it to
  /// a highlight — the existing [highlightId] or a new one named
  /// [newHighlightName] — in one transaction: either all of it is saved or
  /// none. The pin sheet used to save step by step and could stop half-way.
  Future<void> pinStory({
    required String userId,
    required String storyId,
    required String regionIso,
    required double lat,
    required double lng,
    String? placeName,
    String? highlightId,
    String? newHighlightName,
    String? coverUrl,
  });

  /// The region saved with [userId]'s pin or post near ([lat], [lng]), or
  /// null when they have none there.
  Future<String?> savedRegionNear({
    required String userId,
    required double lat,
    required double lng,
  });

  /// Removes a pin made by [pinStoryToLocation].
  Future<void> unpinStoryFromLocation({
    required String userId,
    required String storyId,
    required String regionIso,
    double? lat,
    double? lng,
  });

  /// Creates the [Story] with the provided data.
  Future<void> createStory({
    required User author,
    required StoryContentType contentType,
    required String contentUrl,
    String? id,
    int? duration,
    String? locationName,
    double? locationLat,
    double? locationLng,
  });

  /// Deletes the [Story] identified by [id].
  Future<void> deleteStory({required String id});

  /// Records that [viewerId] has seen the story [storyId]. Idempotent — a
  /// second view by the same person changes nothing.
  Future<void> recordStoryView({
    required String storyId,
    required String viewerId,
  });

  /// Live count of distinct viewers of [storyId].
  Stream<int> storyViewsCountOf({required String storyId});

  /// The people who have viewed [storyId], most recent first. Only the story's
  /// author receives these rows (enforced by the sync rules).
  ///
  /// [limit] caps the reactive window for scroll pagination; null = all.
  Stream<List<User>> storyViewersOf({required String storyId, int? limit});
}

/// {@template client}
/// Represents a client that interacts with various repositories.
///
/// ### Example usage:
/// ```dart
/// final powerSyncRepository = PowerSyncRepository();
/// final client = PowerSyncDatabaseClient(powerSyncRepository);
///
/// client.createPost(
///   id: 'post123',
///   userId: 'user123',
///   caption: 'Hello, world!',
///   media: 'https://example.com/image.jpg',
/// );
/// ```
/// {@endtemplate}
abstract class DatabaseClient
    implements UserBaseRepository, PostsBaseRepository, StoriesBaseRepository {
  /// {@macro database_client}
  const DatabaseClient();

  /// Permanently deletes the current account and every row it owns from the
  /// database. Identifies the caller from the signed-in JWT, so it takes no
  /// arguments. Irreversible.
  Future<void> deleteAccount();

  /// The ids of the current user's followings who CURRENTLY have a non-expired
  /// story. Reactive — re-emits when a story is posted or expires. Lets the
  /// stories tray subscribe only to authors who actually have a story instead
  /// of opening a live feed (and fetching a profile) for every followed user.
  Stream<List<String>> followingsWithActiveStories({String? userId});

  /// Fetches the profiles for [ids] in one query. Empty [ids] → empty list.
  Future<List<User>> profilesByIds(List<String> ids);

  /// Keeps [userId]'s profile on the phone while a screen shows it (see
  /// `SyncScope`): the phone only syncs the user's own things and those of
  /// the people they follow.
  SyncScope profileScope(String userId);

  /// What a chat thread's header needs of [userId] (their card and stories,
  /// [withStories]), while the thread is open.
  SyncScope chatPeerScope(String userId, {bool withStories = true});

  /// Keeps a post (by [ownerId]), its counts and comments on the phone while
  /// a screen shows them.
  SyncScope postScope({required String postId, required String ownerId});

  /// Forgets what the server lists said (counts, likes) — signing out.
  void forgetServerSnapshots();

  /// Posts the user just deleted, hid or archived, and authors they blocked
  /// (see [PostRemoval]), for screens that keep their own copy of posts.
  Stream<PostRemoval> get postRemovals;
}

/// {@template power_sync_database_client}
/// A class representing a PowerSyncDatabaseClient.
///
/// It allows users to perform various operations such as creating posts,
/// retrieving posts, liking posts, following users, and more.
/// {@endtemplate}
class PowerSyncDatabaseClient extends DatabaseClient {
  /// {@macro power_sync_database_client}
  PowerSyncDatabaseClient({required PowerSyncRepository powerSyncRepository})
    : _powerSyncRepository = powerSyncRepository;

  final PowerSyncRepository _powerSyncRepository;

  /// Counts and likes of posts the server lists brought (see [RemotePosts]).
  final _remotePosts = RemotePosts();

  /// Likes the server's counts may not include yet (see [PendingLikes]).
  final _pendingLikes = PendingLikes();

  /// Wishlist adds and removals the server's count may not have yet.
  final _pendingWishlists = PendingLikes();

  /// The story views sent this session ([recordStoryView]).
  final _viewsSent = <String>{};

  final _postRemovals = StreamController<PostRemoval>.broadcast();

  @override
  Stream<PostRemoval> get postRemovals => _postRemovals.stream;

  @override
  String? get currentUserId => AuthSession.instance.current?.userId;

  @override
  SyncScope profileScope(String userId) =>
      userId.isEmpty || userId == currentUserId
      ? SyncScope.none()
      : _powerSyncRepository.profileScope(userId);

  @override
  SyncScope chatPeerScope(String userId, {bool withStories = true}) =>
      userId.isEmpty || userId == currentUserId
      ? SyncScope.none()
      : _powerSyncRepository.chatPeerScope(userId, withStories: withStories);

  @override
  SyncScope postScope({required String postId, required String ownerId}) =>
      _powerSyncRepository.postScope(postId: postId, ownerId: ownerId);

  @override
  void forgetServerSnapshots() {
    _remotePosts.clear();
    // Another account sees other globes (privacy, blocks); one on its way
    // for the last account isn't kept either.
    _travelCache.clear();
    _travelFetching.clear();
    _wishlistCache.clear();
    _wishlistFetching.clear();
    _travelEpoch++;
    _pendingLikes.clear();
    _pendingWishlists.clear();
    _cardCache.clear();
    _viewsSent.clear();
  }

  // --- Privacy and blocking -------------------------------------------------
  //
  // The server only syncs what the user may see (sync-config.yaml) and checks
  // its own lists (sql/sync_scoping.sql); these rules hold the same line on
  // the phone — for rows synced before a follow ended or a block began, and
  // because the server's sync doesn't know about blocks. Both directions of a
  // block sync (`blocked_users` rows where I'm the blocker or the blocked), so
  // "they blocked me" hides them as well. Live (`watch`) queries refresh on
  // their own when a block, follow or privacy row changes, since the rule's
  // tables are part of the query.

  /// The signed-in user's id as a SQL literal, or `NULL` when signed out.
  /// Inlined rather than bound so the rule fits queries that already use
  /// positional (`?` / `?1`) parameters. Only an id shaped like a UUID is
  /// ever inlined.
  String get _viewerSql {
    final id = currentUserId;
    if (id == null || !_uuidShape.hasMatch(id)) return 'NULL';
    return "'$id'";
  }

  static final _uuidShape = RegExp(r'^[0-9a-fA-F-]{36}$');

  /// Refuses a save or block between ids that aren't people (an empty one:
  /// a profile not loaded yet). Written anyway, the server refused it after
  /// the app had already said "Saved" or "Blocked" — a block the user
  /// believed in that never happened; an undo matched nothing, same message.
  static void _checkIds(String userId, String otherId) {
    if (!_uuidShape.hasMatch(userId) || !_uuidShape.hasMatch(otherId)) {
      throw ArgumentError('Not a user id: "$userId" / "$otherId"');
    }
  }

  /// SQL that is true when neither the signed-in user nor [userColumn] has
  /// blocked the other — for showing a person at all (search, suggestions,
  /// followers, likers, commenters, notifications).
  String _notBlockedSql(String userColumn) {
    final me = _viewerSql;
    return '''
NOT EXISTS (
  SELECT 1 FROM blocked_users vis_b
  WHERE (vis_b.blocker_id = $me AND vis_b.blocked_id = $userColumn)
     OR (vis_b.blocker_id = $userColumn AND vis_b.blocked_id = $me)
)''';
  }

  /// SQL that is true when content by [authorColumn] may be shown to the
  /// signed-in user: it is their own, or nobody blocked anybody and the author
  /// is public or followed by them (an accepted follow; legacy NULL status
  /// counts as accepted).
  String _visibleAuthorSql(String authorColumn) {
    final me = _viewerSql;
    return '''
($authorColumn = $me OR (
  ${_notBlockedSql(authorColumn)}
  AND (
    COALESCE((SELECT vis_p.is_private FROM profiles vis_p
              WHERE vis_p.id = $authorColumn), 0) = 0
    OR EXISTS (
      SELECT 1 FROM subscriptions vis_s
      WHERE vis_s.subscriber_id = $me
        AND vis_s.subscribed_to_id = $authorColumn
        AND COALESCE(vis_s.status, 'accepted') = 'accepted'
    )
  )
))''';
  }

  /// SQL that is true when [postsTable]'s media are all uploaded, or the post
  /// is the signed-in user's own. Older app versions created a post before its
  /// upload finished, with `file://` URLs that only work on the author's phone;
  /// everyone else would see broken images, so such a post stays hidden until
  /// the author's phone replaces them.
  String _postReadySql(String postsTable) =>
      "($postsTable.user_id = $_viewerSql "
      "OR $postsTable.media NOT LIKE '%file://%')";

  /// Everyone the signed-in user blocked or was blocked by — for filtering
  /// results that come from the server rather than the local database.
  Future<Set<String>> _blockedPeerIds() async {
    final me = currentUserId;
    if (me == null) return const {};
    final rows = await _powerSyncRepository.db().getAll(
      '''
SELECT blocked_id AS peer FROM blocked_users WHERE blocker_id = ?1
UNION
SELECT blocker_id FROM blocked_users WHERE blocked_id = ?1''',
      [me],
    );
    return {for (final row in rows) row['peer'] as String};
  }

  @override
  Stream<User> profile({required String id}) => _powerSyncRepository
      .db()
      .watch(
        // Private fields come from `my_profile`, which only the owner
        // receives. A value still in `profiles` wins: it is an edit made on
        // this device that hasn't synced back yet (once it has, the synced
        // `profiles` row no longer carries it).
        '''
SELECT
  p.id, p.full_name, p.username, p.avatar_url, p.referral_tier,
  p.referral_tier_expires_at, p.bio, p.is_private, p.telegram, p.website,
  p.instagram,
  COALESCE(p.onboarded_at, mp.onboarded_at) AS onboarded_at,
  COALESCE(p.notifications_seen_at, mp.notifications_seen_at)
    AS notifications_seen_at,
  COALESCE(p.email, mp.email) AS email,
  COALESCE(p.birthday, mp.birthday) AS birthday,
  COALESCE(p.gender, mp.gender) AS gender,
  COALESCE(p.push_token, mp.push_token) AS push_token,
  COALESCE(p.last_seen_at, mp.last_seen_at) AS last_seen_at
FROM profiles p
  LEFT JOIN my_profile mp ON mp.id = p.id
WHERE p.id = ?''',
        parameters: [id],
      )
      .map(
        (event) => event.isEmpty ? User.anonymous : User.fromJson(event.first),
      );

  /// It was `UPDATE profiles SET last_seen_at` through the sync database:
  /// nearly every live query reads `profiles`, so each beat re-ran them all,
  /// twice (again when the server's copy came back), and offline each beat
  /// queued ahead of the user's own changes. The server (touch_presence,
  /// migration 019) keeps the time and the minute for the admin figures.
  @override
  Future<void> touchPresence() async {
    if (currentUserId == null) return;
    try {
      await _powerSyncRepository.postgrest().rpc<void>('touch_presence');
    } catch (_) {
      // Offline or the server busy: this beat is skipped; the next one counts.
    }
  }

  @override
  Future<void> reportDevice({
    required String deviceId,
    required String platform,
    required String appVersion,
    required int build,
    String? osVersion,
    String? model,
  }) async {
    // Signed out too: the server keeps the install without a user.
    await _powerSyncRepository.postgrest().rpc<void>(
      'report_device',
      params: {
        'p_device_id': deviceId,
        'p_platform': platform,
        'p_app_version': appVersion,
        'p_build': build,
        'p_os_version': osVersion,
        'p_model': model,
      },
    );
  }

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
  }) async {
    if (currentUserId == null) return null;
    final table = isWish ? wishPostsTable : 'posts';
    final result = await Future.wait([
      _powerSyncRepository.db().execute(
        '''
    INSERT INTO $table(id, user_id, caption, media, location, location_country, location_region, location_name, location_lat, location_lng, created_at)
    VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    RETURNING *
    ''',
        [
          id,
          currentUserId,
          caption,
          media,
          location,
          locationCountry,
          locationRegion,
          locationName,
          locationLat,
          locationLng,
          DateTime.timestamp().toIso8601String(),
        ],
      ),
      _powerSyncRepository.db().getOptional(
        '''
SELECT * FROM profiles WHERE id = ?
''',
        [currentUserId],
      ),
    ]);
    if (result.isEmpty) return null;
    final json = Map<String, dynamic>.from((result.first as ResultSet).first);
    final authorRow = result.last as Row?;
    final author = authorRow != null
        ? User.fromJson(authorRow)
        : User.anonymous;
    final postMedia = _decodeMedia(json['media'] as String);
    return Post.fromJson(
      json,
      media: postMedia,
    ).copyWith(author: author, isWish: isWish);
  }

  @override
  Stream<Map<String, int>> visitedRegionCountsOf({
    required String userId,
    bool withStories = true,
  }) => _powerSyncRepository
      .db()
      .watch(
        '''
    SELECT region AS location_region, SUM(c) AS c FROM (
      SELECT location_region AS region, COUNT(*) AS c FROM posts
      WHERE user_id = ?1 AND location_region IS NOT NULL
        AND location_region != ''
      GROUP BY location_region
      UNION ALL
      -- Regions marked without a post still colour the map.
      SELECT region_iso AS region, 1 AS c FROM visited_regions
      WHERE user_id = ?1
      ${withStories ? _storyRegionsSql : ''}
    )
    WHERE ${_visibleAuthorSql('?1')}
    GROUP BY region
    ''',
        parameters: [userId],
      )
      .map(
        (result) => <String, int>{
          for (final row in result)
            row['location_region'] as String: (row['c'] as num).toInt(),
        },
      );

  /// A story pinned to a place colours its region too, by the region saved
  /// with the pin (the same pins storyPointsOf draws). The maps used to work
  /// this out from each pin's coordinates on every repaint.
  static const _storyRegionsSql = '''
      UNION ALL
      SELECT ls.region_iso AS region, COUNT(*) AS c FROM location_stories ls
        INNER JOIN stories s ON s.id = ls.story_id AND s.user_id = ls.user_id
      WHERE ls.user_id = ?1 AND ls.lat IS NOT NULL AND ls.lng IS NOT NULL
        AND ls.region_iso IS NOT NULL AND ls.region_iso != ''
      GROUP BY ls.region_iso''';

  /// Travel globes fetched, each kept [_travelLife]; the last fetched last,
  /// at most [_travelKept].
  final _travelCache = <String, ({TravelMap map, DateTime at})>{};

  /// Globes on their way: asked for again meanwhile, the same answer (one
  /// call, not one per post of theirs on screen).
  final _travelFetching = <String, Future<TravelMap?>>{};

  /// Asked a few at a time.
  final _travelRequests = _Batcher<TravelMap?>(
    const Duration(milliseconds: 50),
  );

  /// Counts sign-outs: an answer for the account before isn't kept.
  int _travelEpoch = 0;

  static const _travelLife = Duration(minutes: 5);
  static const _travelKept = 200;

  /// The most people `travel_maps` reads per call.
  static const _travelMax = 50;

  @override
  Future<TravelMap?> travelMapOf({
    required String userId,
    bool fresh = false,
  }) {
    if (!_uuidShape.hasMatch(userId)) return Future.value();
    final cached = _travelCache[userId];
    if (!fresh &&
        cached != null &&
        DateTime.now().difference(cached.at) < _travelLife) {
      return Future.value(cached.map);
    }
    // One on its way is as fresh as any.
    final fetching = _travelFetching[userId];
    if (fetching != null) return fetching;
    late final Future<TravelMap?> fetch;
    fetch = _fetchTravelMap(userId, kept: cached?.map).whenComplete(() {
      if (identical(_travelFetching[userId], fetch)) {
        _travelFetching.remove(userId);
      }
    });
    return _travelFetching[userId] = fetch;
  }

  Future<TravelMap?> _fetchTravelMap(
    String userId, {
    required TravelMap? kept,
  }) async {
    final epoch = _travelEpoch;
    try {
      final map = await _travelRequests.get(userId, (ids) async {
        final parts = await Future.wait([
          for (var i = 0; i < ids.length; i += _travelMax)
            _powerSyncRepository.postgrest().rpc<List<dynamic>>(
              'travel_maps',
              params: {
                'p_ids': ids.sublist(
                  i,
                  i + _travelMax < ids.length ? i + _travelMax : ids.length,
                ),
              },
            ),
        ]);
        final found = <String, TravelMap?>{for (final id in ids) id: null};
        for (final part in parts) {
          for (final row in part.whereType<Map<String, dynamic>>()) {
            // One row that won't read costs that person's globe only.
            try {
              found[row['user_id'] as String] = TravelMap.fromRow(row);
            } catch (_) {}
          }
        }
        return found;
      });
      if (map != null && epoch == _travelEpoch) {
        _travelCache
          ..remove(userId)
          ..[userId] = (map: map, at: DateTime.now());
        while (_travelCache.length > _travelKept) {
          _travelCache.remove(_travelCache.keys.first);
        }
      }
      return map;
    } catch (_) {
      // Offline or the server busy: the last one fetched, if any.
      if (kept != null) return kept;
      rethrow;
    }
  }

  @override
  Future<TrendsGlobe> trendsGlobe() async {
    final rows = await _powerSyncRepository.postgrest().rpc<List<dynamic>>(
      'trends_globe',
    );
    final row = rows.whereType<Map<String, dynamic>>().firstOrNull;
    return row == null ? TrendsGlobe.empty : TrendsGlobe.fromRow(row);
  }

  @override
  Stream<List<({double lat, double lng, String? name})>> visitedPointsOf({
    required String userId,
  }) => _powerSyncRepository
      .db()
      .watch(
        '''
    SELECT location_lat, location_lng, location_name FROM posts
    WHERE user_id = ?1 AND location_lat IS NOT NULL AND location_lng IS NOT NULL
      AND ${_visibleAuthorSql('?1')}
    ORDER BY created_at DESC
    ''',
        parameters: [userId],
      )
      .map(
        (result) => result
            .map(
              (row) => (
                lat: (row['location_lat'] as num).toDouble(),
                lng: (row['location_lng'] as num).toDouble(),
                name: row['location_name'] as String?,
              ),
            )
            .toList(),
      );

  @override
  Stream<List<TravelPin>> postPinsOf({required String userId}) =>
      _powerSyncRepository
          .db()
          .watch(
            // visitedPointsOf's posts, order and numbers (the globe knows a
            // pin by its exact lat and lng), with the post's id and picture
            // (the server's post_thumb), and how many photos it has. Bad
            // media JSON leaves a pin with no picture (and 1), not a failed
            // query: that would lose every pin.
            '''
    SELECT id, location_lat, location_lng, location_name,
      ${_pinThumbSql('posts')} AS thumb, $_pinPhotosSql AS photos
    FROM posts
    WHERE user_id = ?1 AND location_lat IS NOT NULL AND location_lng IS NOT NULL
      AND ${_visibleAuthorSql('?1')}
    ORDER BY created_at DESC
    ''',
            parameters: [userId],
          )
          .map(
            (result) => [
              for (final row in result)
                (
                  postId: row['id'] as String,
                  lat: (row['location_lat'] as num).toDouble(),
                  lng: (row['location_lng'] as num).toDouble(),
                  name: row['location_name'] as String?,
                  thumb: switch (row['thumb']) {
                    final String url => url,
                    _ => null,
                  },
                  photos: pinPhotos(row['photos']),
                ),
            ],
          );

  /// A pin's small picture from its post's media, as the server's
  /// post_thumb: the first photo's thumbnail (a video's first frame); none
  /// for bad media JSON, or files still on another phone only.
  String _pinThumbSql(String postsTable) =>
      '''
      CASE WHEN json_valid(media) AND ${_postReadySql(postsTable)} THEN
        NULLIF(CASE json_extract(media, '\$[0].type')
          WHEN '__video_media__' THEN json_extract(media, '\$[0].first_frame_url')
          ELSE COALESCE(
            NULLIF(json_extract(media, '\$[0].thumb_url'), ''),
            json_extract(media, '\$[0].url'))
        END, '')
      END''';

  /// How many photos a pin's post has (null for bad media JSON).
  static const _pinPhotosSql =
      'CASE WHEN json_valid(media) THEN json_array_length(media) END';

  @override
  Stream<List<({double lat, double lng, String? name})>> storyPointsOf({
    required String userId,
  }) => _powerSyncRepository
      .db()
      .watch(
        // From the pins, not the story's own coordinates: unpinning left
        // those behind, so the marker stayed and opened an empty place.
        '''
    SELECT ls.lat AS location_lat, ls.lng AS location_lng, s.location_name
    FROM location_stories ls
      INNER JOIN stories s ON s.id = ls.story_id AND s.user_id = ls.user_id
    WHERE ls.user_id = ?1 AND ls.lat IS NOT NULL AND ls.lng IS NOT NULL
      AND ${_visibleAuthorSql('?1')}
    ''',
        parameters: [userId],
      )
      .map(
        (result) => result
            .map(
              (row) => (
                lat: (row['location_lat'] as num).toDouble(),
                lng: (row['location_lng'] as num).toDouble(),
                name: row['location_name'] as String?,
              ),
            )
            .toList(),
      );

  @override
  Stream<int> postsAmountOf({required String userId}) => _countOf(
    userId: userId,
    serverColumn: 'posts_count',
    localSql: 'SELECT COUNT(*) FROM posts WHERE user_id = ?1',
  );

  /// The badge everyone sees, read off the globally-synced profile.
  ///
  /// It cannot be computed from `referrals`: that table only syncs to the
  /// person who owns those invites, so a device has no rows for anyone else and
  /// every other profile would come out bare. The server publishes the earned
  /// tier and its end date here; the expiry is re-checked on the device so a
  /// badge visibly lapses on time even if the server has not run since.
  ///
  /// Someone whose profile isn't on the phone (not followed): their card from
  /// the server ([_cards]).
  ///
  /// No one (an empty id, e.g. a profile page whose user hasn't loaded yet):
  /// no badge, and nothing is asked.
  @override
  Stream<int> travelTierOf({required String userId}) {
    if (!_uuidShape.hasMatch(userId)) return Stream.value(0);
    return _powerSyncRepository
        .db()
        .watch(
          'SELECT referral_tier, referral_tier_expires_at FROM profiles '
          'WHERE id = ?',
          parameters: [userId],
        )
        .asyncMap((event) async {
          final rows = event.toList();
          if (rows.isEmpty) {
            final card = (await _cards([userId]))[userId];
            return _liveTier(card?.tier, card?.tierExpiresAt, DateTime.now());
          }
          final row = rows.first;
          return _liveTier(
            row['referral_tier'] as int?,
            row['referral_tier_expires_at'] as String?,
            DateTime.now(),
          );
        });
  }

  @override
  Stream<InviteBadgeStatus> inviteBadgeStatusOf({required String userId}) =>
      _powerSyncRepository
          .db()
          .watch(
            '''
SELECT
  (SELECT COUNT(*) FROM posts
     WHERE user_id = ?1 AND location_lat IS NOT NULL) AS locations,
  (SELECT COUNT(DISTINCT location_region) FROM posts
     WHERE user_id = ?1 AND location_region IS NOT NULL
       AND location_region != '') AS regions,
  (SELECT group_concat(created_at) FROM (
     SELECT created_at FROM referrals
       WHERE referrer_id = ?1 ORDER BY created_at ASC
   )) AS invite_dates
''',
            parameters: [userId],
          )
          .map((event) {
            final rows = event.toList();
            if (rows.isEmpty) return InviteBadgeStatus.empty;
            final row = rows.first;

            final dates = <DateTime>[];
            for (final part in ((row['invite_dates'] as String?) ?? '').split(
              ',',
            )) {
              final at = DateTime.tryParse(part.trim());
              if (at != null) dates.add(at);
            }
            dates.sort();

            final locations = (row['locations'] as int?) ?? 0;
            final regions = (row['regions'] as int?) ?? 0;

            return InviteBadgeStatus(
              invites: dates.length,
              locations: locations,
              regions: regions,
              colorTier: inviteBadgeColorTier(
                locations: locations,
                regions: regions,
              ),
              expiresAt: premiumEndFromInvites(dates),
            );
          });

  @override
  Stream<List<StoryHighlight>> storyHighlightsOf({required String userId}) =>
      _powerSyncRepository
          .db()
          .watch(
            '''
SELECT h.id, h.user_id, h.name, h.cover_url,
       -- A highlight only holds its OWNER's stories. Count only those, so a
       -- highlight left with just another user's story (bad legacy data from
       -- before pinning was owner-gated) reads as empty and is hidden.
       (SELECT COUNT(*) FROM story_highlight_items i
          JOIN stories s ON s.id = i.story_id
          WHERE i.highlight_id = h.id AND s.user_id = h.user_id) AS story_count
FROM story_highlights h
WHERE h.user_id = ?1 AND ${_visibleAuthorSql('?1')}
-- Newest activity first: a highlight jumps to the front when a story is added
-- to it, not only when it is created.
ORDER BY COALESCE(
    (SELECT MAX(i.created_at) FROM story_highlight_items i
       WHERE i.highlight_id = h.id),
    h.created_at
  ) DESC
''',
            parameters: [userId],
          )
          .map(
            (event) =>
                event.safeMap(StoryHighlight.fromRow).toList(growable: false),
          );

  @override
  Stream<List<Story>> highlightStoriesOf({required String highlightId}) =>
      _powerSyncRepository
          .db()
          .watch(
            '''
SELECT s.*, s.user_id as user_id, p.username, p.full_name, p.avatar_url
FROM story_highlight_items i
JOIN stories s ON s.id = i.story_id
JOIN story_highlights h ON h.id = i.highlight_id
LEFT JOIN profiles p ON p.id = s.user_id
-- Play only the highlight owner's own stories; ignore any foreign story that
-- was pinned in before pinning became owner-only.
WHERE i.highlight_id = ? AND s.user_id = h.user_id
  AND ${_visibleAuthorSql('s.user_id')}
ORDER BY i.created_at ASC
''',
            parameters: [highlightId],
          )
          .map(
            (event) => event.safeMap(Story.fromJson).toList(growable: false),
          );

  @override
  Future<void> createStoryHighlight({
    required String userId,
    required String name,
    required List<String> storyIds,
    String? coverUrl,
  }) async {
    final highlightId = uuid.v4();
    final now = DateTime.timestamp().toIso8601String();
    await _powerSyncRepository.db().writeTransaction((tx) async {
      await tx.execute(
        'INSERT INTO story_highlights(id, user_id, name, cover_url, created_at) '
        'VALUES (?, ?, ?, ?, ?)',
        [highlightId, userId, name, coverUrl, now],
      );
      for (final storyId in storyIds) {
        await tx.execute(
          'INSERT INTO story_highlight_items(id, highlight_id, story_id, created_at) '
          'VALUES (?, ?, ?, ?)',
          [uuid.v4(), highlightId, storyId, now],
        );
      }
    });
  }

  @override
  Future<void> deleteStoryHighlight({required String highlightId}) async {
    await _powerSyncRepository.db().writeTransaction((tx) async {
      await tx.execute(
        'DELETE FROM story_highlight_items WHERE highlight_id = ?',
        [highlightId],
      );
      await tx.execute(
        'DELETE FROM story_highlights WHERE id = ?',
        [highlightId],
      );
    });
  }

  @override
  Future<bool> isStoryPinned({required String storyId}) async {
    final loc = await _powerSyncRepository.db().getAll(
      'SELECT 1 FROM location_stories WHERE story_id = ? LIMIT 1',
      [storyId],
    );
    if (loc.isNotEmpty) return true;
    final hl = await _powerSyncRepository.db().getAll(
      'SELECT 1 FROM story_highlight_items WHERE story_id = ? LIMIT 1',
      [storyId],
    );
    return hl.isNotEmpty;
  }

  @override
  Future<void> unpinStoryEverywhere({required String storyId}) =>
      _powerSyncRepository.db().writeTransaction((tx) async {
        await tx.execute(
          'DELETE FROM location_stories WHERE story_id = ?',
          [storyId],
        );
        await tx.execute(
          'DELETE FROM story_highlight_items WHERE story_id = ?',
          [storyId],
        );
        await tx.execute(
          'UPDATE stories SET location_lat = NULL, location_lng = NULL '
          'WHERE id = ?',
          [storyId],
        );
      });

  @override
  Stream<List<User>> savedProfilesOf({required String userId}) => _people(
    '''
SELECT s.profile_id AS id FROM saved_profiles s
WHERE s.saver_id = ? AND ${_notBlockedSql('s.profile_id')}
ORDER BY s.created_at DESC
''',
    [userId],
  );

  /// The people [idsSql] lists (an `id` column, in order), live: their
  /// profiles where the phone has them, the server's card of the rest (the
  /// phone keeps only the profiles of the people the user follows).
  Stream<List<User>> _people(String idsSql, List<Object?> parameters) =>
      _powerSyncRepository
          .db()
          .watch(idsSql, parameters: parameters)
          .asyncMap(
            (rows) => _usersOf([for (final row in rows) row['id'] as String]),
          );

  /// The people [ids] are, in that order: from the phone, or their cards.
  Future<List<User>> _usersOf(List<String> ids) async {
    if (ids.isEmpty) return const <User>[];
    final local = await _powerSyncRepository.db().getAll(
      'SELECT * FROM profiles '
      'WHERE id IN (SELECT value FROM json_each(?))',
      [jsonEncode(ids)],
    );
    final byId = {
      for (final row in local) row['id'] as String: User.fromJson(row),
    };
    final cards = await _cards([
      for (final id in ids)
        if (!byId.containsKey(id)) id,
    ]);
    return [
      for (final id in ids)
        if (byId[id] ?? cards[id]?.user case final user?) user,
    ];
  }

  @override
  Stream<bool> isProfileSaved({
    required String userId,
    required String profileId,
  }) => _powerSyncRepository
      .db()
      .watch(
        'SELECT 1 FROM saved_profiles '
        'WHERE saver_id = ? AND profile_id = ? LIMIT 1',
        parameters: [userId, profileId],
      )
      .map((event) => event.isNotEmpty);

  @override
  Future<void> saveProfile({
    required String userId,
    required String profileId,
  }) async {
    _checkIds(userId, profileId);
    final db = _powerSyncRepository.db();
    // De-dupe by hand: PowerSync's local tables carry no unique index, so an
    // `ON CONFLICT(saver_id, profile_id)` clause has nothing to match and the
    // insert fails outright.
    final existing = await db.getAll(
      'SELECT id FROM saved_profiles WHERE saver_id = ? AND profile_id = ? '
      'LIMIT 1',
      [userId, profileId],
    );
    if (existing.isNotEmpty) return;
    await db.execute(
      'INSERT INTO saved_profiles(id, saver_id, profile_id, created_at) '
      'VALUES (?, ?, ?, ?)',
      [uuid.v4(), userId, profileId, DateTime.timestamp().toIso8601String()],
    );
  }

  @override
  Future<void> unsaveProfile({
    required String userId,
    required String profileId,
  }) async {
    _checkIds(userId, profileId);
    await _powerSyncRepository.db().execute(
      'DELETE FROM saved_profiles WHERE saver_id = ? AND profile_id = ?',
      [userId, profileId],
    );
  }

  @override
  Future<void> setVisitedRegions({
    required String userId,
    required Set<String> regionIsos,
  }) async {
    final db = _powerSyncRepository.db();
    await db.writeTransaction((tx) async {
      await tx.execute(
        'DELETE FROM visited_regions WHERE user_id = ?',
        [userId],
      );
      for (final iso in regionIsos) {
        await tx.execute(
          'INSERT INTO visited_regions(id, user_id, region_iso, created_at) '
          'VALUES (?, ?, ?, ?)',
          [uuid.v4(), userId, iso, DateTime.timestamp().toIso8601String()],
        );
      }
    });
  }

  @override
  Future<String> redeemReferral({required String handle}) async {
    final result = await _powerSyncRepository.postgrest().rpc<dynamic>(
      'redeem_referral',
      params: {'p_handle': handle},
    );
    return result is String ? result : 'unknown';
  }

  @override
  Future<void> deleteAccount() async {
    // A single server-side function does the whole cascade under one identity
    // (the JWT `sub`), so a half-deleted account can never be left behind.
    await _powerSyncRepository.postgrest().rpc<dynamic>('delete_account');
  }

  /// The user's notifications as the server keeps them (sql/sync_scoping.sql:
  /// likes and comments on their posts, follows, follow requests — the
  /// phone no longer has everyone's likes and comments to work them out
  /// from). A follow or request shows as its follow row on the phone has it
  /// now, so accepting or declining one updates it at once.
  static String _notificationsSql({required bool count}) =>
      '''
SELECT ${count ? 'COUNT(*) AS c' : '''
  CASE WHEN n.type IN ('follow', 'follow_request') THEN
    CASE WHEN s.status = 'pending' THEN 'follow_request' ELSE 'follow' END
  ELSE n.type END AS type,
  n.actor_id AS actor_id, n.post_id AS post_id, n.content AS content,
  n.created_at AS created_at, n.post_thumb AS post_thumb,
  COALESCE(pr.username, n.actor_username) AS actor_username,
  COALESCE(pr.avatar_url, n.actor_avatar_url) AS actor_avatar,
  COALESCE(pr.full_name, n.actor_full_name) AS actor_name'''}
FROM notifications n
  LEFT JOIN subscriptions s ON s.id = n.source_id
  LEFT JOIN profiles pr ON pr.id = n.actor_id
  -- The watermark lives on the profile, so this join puts `profiles` in the
  -- watched set too and the badge clears itself the moment it is bumped.
  -- Synced, it comes in `my_profile` (only the owner gets it); a value still
  -- in `profiles` is this device's own, not synced back yet, or one from
  -- before the server sent it there.
  LEFT JOIN profiles me ON me.id = ?1
  LEFT JOIN my_profile my ON my.id = ?1
WHERE n.recipient_id = ?1
  -- Only kinds this version can show (the badge counts what the list shows).
  AND n.type IN (${NotificationItem.knownTypes.map((t) => "'$t'").join(', ')})
  AND (n.type NOT IN ('follow', 'follow_request') OR s.id IS NOT NULL)
  AND NOT EXISTS (
    SELECT 1 FROM blocked_users vis_b
    WHERE (vis_b.blocker_id = ?1 AND vis_b.blocked_id = n.actor_id)
       OR (vis_b.blocker_id = n.actor_id AND vis_b.blocked_id = ?1)
  )
  ${count ? '''
  AND (COALESCE(me.notifications_seen_at, my.notifications_seen_at) IS NULL
       OR julianday(substr(n.created_at, 1, 19))
          > julianday(substr(
              COALESCE(me.notifications_seen_at, my.notifications_seen_at),
              1, 19)))''' : '''
ORDER BY n.created_at DESC
LIMIT 150'''}
''';

  @override
  Stream<List<NotificationItem>> notificationsOf({required String userId}) =>
      _powerSyncRepository
          .db()
          .watch(_notificationsSql(count: false), parameters: [userId])
          .map(
            (result) => result
                .where(
                  (row) =>
                      NotificationItem.typeFromString(row['type'] as String) !=
                      null,
                )
                .map(
                  (row) => NotificationItem(
                    type: NotificationItem.typeFromString(
                      row['type'] as String,
                    )!,
                    actorId: (row['actor_id'] as String?) ?? '',
                    actorUsername:
                        (row['actor_username'] as String?) ?? 'Someone',
                    actorAvatarUrl: row['actor_avatar'] as String?,
                    actorFullName: row['actor_name'] as String?,
                    postId: row['post_id'] as String?,
                    postThumbUrl: row['post_thumb'] as String?,
                    content: row['content'] as String?,
                    createdAt: DateTime.tryParse(
                      (row['created_at'] as String?) ?? '',
                    ),
                  ),
                )
                .toList(),
          );

  @override
  Stream<int> unreadNotificationsCount({required String userId}) =>
      _powerSyncRepository
          .db()
          .watch(_notificationsSql(count: true), parameters: [userId])
          .map((rows) => (rows.first['c'] as int?) ?? 0);

  /// The server puts its own clock's time in (migration 014): this phone's
  /// may be off, and the notifications it is compared with carry the
  /// server's.
  @override
  Future<void> markNotificationsSeen({required String userId}) =>
      _powerSyncRepository.db().execute(
        'UPDATE profiles SET notifications_seen_at = ?2 WHERE id = ?1',
        [userId, DateTime.now().toUtc().toIso8601String()],
      );

  /// Shared shape of the location-filtered post queries: same select and
  /// hydration as [postsOf], only the WHERE clause differs.
  Stream<List<Post>> _postsWhere(String where, List<Object?> parameters) =>
      _powerSyncRepository
          .db()
          .watch(
            '''
SELECT
  posts.*,
  posts.user_id as user_id,
  p.avatar_url as avatar_url,
  p.username as username,
  p.full_name as full_name
FROM
  posts
  left join profiles p on posts.user_id = p.id
WHERE ($where) AND ${_visibleAuthorSql('posts.user_id')}
  AND ${_postReadySql('posts')}
ORDER BY created_at DESC
      ''',
            parameters: parameters,
          )
          .asyncMap(_hydratePosts);

  @override
  Stream<List<Post>> postsInRegion({
    required String userId,
    required String iso,
  }) => _postsWhere('posts.user_id = ? AND posts.location_region = ?', [
    userId,
    iso,
  ]);

  @override
  Stream<List<Post>> postsAtPoint({
    required String userId,
    required double lat,
    required double lng,
    double radiusDegrees = 0.0002,
  }) => _postsWhere(
    '''
posts.user_id = ?
  AND posts.location_lat IS NOT NULL
  AND posts.location_lng IS NOT NULL
  AND ABS(posts.location_lat - ?) <= ?
  AND ABS(posts.location_lng - ?) <= ?''',
    [userId, lat, radiusDegrees, lng, radiusDegrees],
  );

  /// Turns raw post rows into [Post]s, decoding their media off the UI isolate.
  Future<List<Post>> _hydratePosts(ResultSet result) => _postsFromRows([
    for (final row in result) Map<String, dynamic>.from(row),
  ]);

  /// Post [rows] as [Post]s, one by one: a row that can't be read (media that
  /// isn't a list of media, no caption) is left out and reported. It used to
  /// fail the whole list, so one bad post broke the feed of everyone
  /// following its author, and Newest and Trends for everyone.
  Future<List<Post>> _postsFromRows(List<Map<String, dynamic>> rows) async {
    final media = await _decodeMediaLists([
      for (final row in rows)
        row['media'] is String ? row['media'] as String : null,
    ]);
    final posts = <Post>[];
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      try {
        final items = media[i];
        if (items == null || row['media'] is! String) {
          throw const FormatException('media is not a list of media');
        }
        posts.add(
          Post.fromJson(
            {...row, 'caption': row['caption'] ?? ''},
            media: [for (final item in items) Media.fromJson(item)],
          ),
        );
      } catch (error, stackTrace) {
        _reportUnreadablePost(row['id'], error, stackTrace);
      }
    }
    return posts;
  }

  /// Posts already reported this run, so a list read again stays quiet.
  final Set<Object?> _unreadablePosts = {};

  void _reportUnreadablePost(Object? id, Object error, StackTrace stackTrace) {
    if (!_unreadablePosts.add(id)) return;
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'database_client',
        context: ErrorDescription('while reading post $id (left out)'),
      ),
    );
  }

  @override
  Stream<List<Post>> postsOf({String? userId, int? limit}) {
    if (currentUserId == null) return const Stream.empty();
    assert(
      userId != null && currentUserId != null,
      'Both given `userId` and `currentUserId` cannot be null',
    );
    // `limit` caps the reactive window so a prolific profile doesn't load and
    // decode its entire post history at once. Null keeps the old unbounded
    // behaviour for callers that don't paginate. The watch stays live — growing
    // the limit re-subscribes with a larger window.
    return _powerSyncRepository
        .db()
        .watch(
          '''
SELECT
  posts.*,
  posts.user_id as user_id,
  p.avatar_url as avatar_url,
  p.username as username,
  p.full_name as full_name
FROM
  posts
  left join profiles p on posts.user_id = p.id
WHERE user_id = ? AND ${_visibleAuthorSql('posts.user_id')}
  AND ${_postReadySql('posts')}
ORDER BY created_at DESC
${limit != null ? 'LIMIT ?' : ''}
      ''',
          parameters: [
            userId ?? currentUserId,
            if (limit != null) limit,
          ],
        )
        .asyncMap(_hydratePosts);
  }

  @override
  Future<String?> deletePost({required String id}) async {
    final db = _powerSyncRepository.db();
    var result = await db.execute(
      'DELETE FROM posts WHERE id = ? RETURNING id',
      [id],
    );
    // Not a post: a wish (the upload deletes it from the server's posts).
    if (result.isEmpty) {
      result = await db.execute(
        'DELETE FROM $wishPostsTable WHERE id = ? RETURNING id',
        [id],
      );
    }
    if (result.isEmpty) return null;
    _postRemovals.add(PostRemoval.post(id));
    return result.first['id'] as String;
  }

  /// A page's media JSON, decoded here when small (a page of posts is a few
  /// KB) and on a background isolate only for a big batch. Every page used
  /// to start an isolate — and set up platform channels in it it never used
  /// — which cost more than the decoding, on each refresh of a profile or
  /// place page.
  static Future<List<List<Map<String, dynamic>>?>> _decodeMediaLists(
    List<String?> jsons,
  ) async {
    final size = jsons.fold<int>(0, (sum, json) => sum + (json?.length ?? 0));
    if (size < _isolateDecodeBytes) return _decodeMediaListsNow(jsons);
    return compute(_decodeMediaListsNow, jsons);
  }

  static const int _isolateDecodeBytes = 50 * 1024;

  /// Each of [jsons] as a list of media maps; null for one that isn't (one
  /// bad post must not fail the others' decoding).
  static List<List<Map<String, dynamic>>?> _decodeMediaListsNow(
    List<String?> jsons,
  ) => [
    for (final json in jsons)
      if (json == null) null else _decodeMediaList(json),
  ];

  static List<Map<String, dynamic>>? _decodeMediaList(String json) {
    try {
      return [
        for (final item in jsonDecode(json) as List<dynamic>)
          item as Map<String, dynamic>,
      ];
    } catch (_) {
      return null;
    }
  }

  /// One post's media JSON (a few hundred bytes), decoded in place. It used
  /// to start a background isolate per post — far more work than the decoding
  /// — e.g. for every post shared into a chat.
  static List<Media> _decodeMedia(String jsonMedia) => [
    for (final item in jsonDecode(jsonMedia) as List<dynamic>)
      Media.fromJson(item as Map<String, dynamic>),
  ];

  /// The posts the user hid on this phone ("Don't show again"), for the
  /// server lists to leave out.
  Future<List<String>> _hiddenPostIds() async {
    final me = currentUserId;
    if (me == null) return const [];
    final rows = await _powerSyncRepository.db().getAll(
      'SELECT post_id FROM hidden_posts WHERE user_id = ?',
      [me],
    );
    return [for (final row in rows) row['post_id'] as String];
  }

  /// The posts of a server list ([function] in sql/sync_scoping.sql, rows of
  /// `feed_post`); their counts are kept for the cards ([_remotePosts]).
  Future<List<Post>> _serverPosts(
    String function,
    Map<String, Object?> params,
  ) async {
    final rows = (await _powerSyncRepository.postgrest().rpc<List<dynamic>>(
      function,
      params: params,
    )).cast<Map<String, dynamic>>();
    _remotePosts.putAll(rows);
    return _postsFromRows(rows);
  }

  /// The feed's first part: the user's own posts and those of the people they
  /// follow, all of which the phone keeps, newest first.
  static const _ownAndFollowedSql = """
(posts.user_id = ?3 OR EXISTS (
  SELECT 1 FROM subscriptions f
   WHERE f.subscriber_id = ?3 AND f.subscribed_to_id = posts.user_id
     AND COALESCE(f.status, 'accepted') = 'accepted'
))""";

  @override
  Future<int?> feedPositionOf({
    required String postId,
    PostOrder order = PostOrder.newest,
  }) async {
    final hidden = await _hiddenPostIds();
    if (order == PostOrder.feed) {
      final local = await _localPosition(postId, order);
      if (local != null) return local;
      try {
        final position = await _powerSyncRepository.postgrest().rpc<dynamic>(
          'feed_position',
          params: {'p_post': postId, 'p_order': 'others', 'p_exclude': hidden},
        );
        if (position is! num) return null;
        return await _ownAndFollowedCount() + position.toInt();
      } catch (_) {
        return null;
      }
    }
    try {
      final position = await _powerSyncRepository.postgrest().rpc<dynamic>(
        'feed_position',
        params: {'p_post': postId, 'p_order': order.name, 'p_exclude': hidden},
      );
      return position is num ? position.toInt() : null;
    } catch (_) {
      // Offline: the posts on the phone.
      return _localPosition(postId, order);
    }
  }

  /// [postId]'s offset in [_localPage]'s [order], or null.
  Future<int?> _localPosition(String postId, PostOrder order) async {
    final result = await _powerSyncRepository.db().getAll(
      '''
SELECT position FROM (
  SELECT posts.id AS id,
         ROW_NUMBER() OVER (ORDER BY ${_postOrderSql(order)}) - 1 AS position
  FROM ${_localPostsSql(order)}
  WHERE ${_localPageWhereSql(order)}
)
WHERE id = ?1
    ''',
      [postId, null, currentUserId],
    );
    if (result.isEmpty) return null;
    return result.first['position'] as int?;
  }

  /// How many posts the feed's first part has (see [_ownAndFollowedSql]).
  Future<int> _ownAndFollowedCount() async {
    final row = await _powerSyncRepository.db().get(
      'SELECT COUNT(*) AS c FROM ${_localPostsSql(PostOrder.feed)} '
      'WHERE ${_localPageWhereSql(PostOrder.feed)}',
      [null, null, currentUserId],
    );
    return (row['c'] as int?) ?? 0;
  }

  /// [PostOrder] as an ORDER BY list over `posts`. The id last, so posts
  /// that tie keep the same order from page to page.
  String _postOrderSql(PostOrder order) => switch (order) {
    PostOrder.newest || PostOrder.feed => 'posts.created_at DESC, posts.id',
    // The first 19 characters are the UTC date and time in every format
    // the column has held; julianday() reads them whatever follows. The
    // server's count when the phone has it, else the likes and comments
    // it has (sync_scoping.sql's feed_post_ids ranks the same way).
    PostOrder.trending =>
      '''
CASE WHEN julianday(substr(posts.created_at, 1, 19)) >= julianday('now') - 14
  THEN 0 ELSE 1 END,
(COALESCE(
   (SELECT ps.likes_count + 2 * ps.comments_count FROM post_stats ps
     WHERE ps.id = posts.id),
   (SELECT COUNT(*) FROM likes l WHERE l.post_id = posts.id)
     + 2 * (SELECT COUNT(*) FROM comments c WHERE c.post_id = posts.id))
  + 1) * 1.0
  / (julianday('now') - julianday(substr(posts.created_at, 1, 19)) + 2) DESC,
posts.created_at DESC, posts.id''',
  };

  /// Which posts on the phone [_localPage] lists: those the user may see,
  /// uploaded, not hidden — and for the feed, only theirs and the people
  /// they follow. Binds `?3` to the user's id.
  String _localPageWhereSql(PostOrder order) =>
      '''
${_visibleAuthorSql('posts.user_id')}
  AND ${_postReadySql('posts')}
  -- "Don't show again" (device-only, see the hidden_posts table).
  AND posts.id NOT IN (SELECT post_id FROM hidden_posts WHERE user_id = ?3)
  ${order == PostOrder.feed ? 'AND $_ownAndFollowedSql' : ''}''';

  /// What [_localPage] reads [order]'s posts from, as `posts`: for the feed,
  /// the user's own wishes and those of the people they follow too (Home
  /// shows them; Newest and Trends never do), each marked `is_wish`.
  static String _localPostsSql(PostOrder order) => order == PostOrder.feed
      ? '''
(SELECT id, user_id, created_at, caption, media, updated_at, location,
   0 AS is_wish FROM posts
 UNION ALL
 SELECT id, user_id, created_at, caption, media, updated_at, location,
   1 AS is_wish FROM $wishPostsTable) AS posts'''
      : 'posts';

  /// A page of the posts on the phone, in [order].
  Future<List<Post>> _localPage({
    required int offset,
    required int limit,
    required PostOrder order,
  }) async {
    final result = await _powerSyncRepository.db().getAll(
      '''
SELECT
  posts.id,
  posts.created_at,
  posts.caption,
  posts.media,
  posts.updated_at,
  posts.location,
  ${order == PostOrder.feed ? 'posts.is_wish' : '0 AS is_wish'},
  posts.user_id as user_id,
  p.avatar_url as avatar_url,
  p.username as username,
  p.full_name as full_name
FROM
  ${_localPostsSql(order)}
  left join profiles p on posts.user_id = p.id
WHERE ${_localPageWhereSql(order)}
ORDER BY ${_postOrderSql(order)} LIMIT ?1 OFFSET ?2
    ''',
      [limit, offset, currentUserId],
    );
    return _hydratePosts(result);
  }

  /// Until this account's first sync has landed (after a sign-in: signing out
  /// empties the phone), at most [_firstSyncWait]; at once after that, and
  /// offline it goes on with what there is.
  Future<void> _firstSync() async {
    final db = _powerSyncRepository.db();
    if (db.currentStatus.hasSynced ?? false) return;
    try {
      await db.waitForFirstSync().timeout(_firstSyncWait);
    } catch (_) {}
  }

  static const _firstSyncWait = Duration(seconds: 8);

  /// Newest and Trends come from the server — every post the user may see,
  /// not just the ones on the phone. The feed is the user's own posts and
  /// those of the people they follow (on the phone), then everyone else's
  /// (from the server). When the server can't be reached it throws
  /// [PostsPageIncomplete] with the posts the phone has for that page.
  @override
  Future<List<Post>> getPage({
    required int offset,
    required int limit,
    PostOrder order = PostOrder.newest,
  }) async {
    final hidden = await _hiddenPostIds();
    if (order != PostOrder.feed) {
      try {
        return await _serverPosts('feed_posts', {
          'p_order': order.name,
          'p_limit': limit,
          'p_offset': offset,
          'p_exclude': hidden,
        });
      } catch (error) {
        // Offline, the first page can still show the posts on the phone; a
        // later one has nothing to fall back on.
        throw PostsPageIncomplete(
          offset == 0
              ? await _localPage(offset: offset, limit: limit, order: order)
              : const [],
          error,
        );
      }
    }
    // Just signed in: the phone has none of the user's own or followed posts
    // yet, so the first page was everyone else's (from the server) — they
    // showed for a moment, then the real feed replaced them once sync landed.
    if (offset == 0) await _firstSync();
    final ownAndFollowed = await _ownAndFollowedCount();
    final local = offset < ownAndFollowed
        ? await _localPage(offset: offset, limit: limit, order: order)
        : const <Post>[];
    if (local.length >= limit) return local;
    try {
      final others = await _serverPosts('feed_posts', {
        'p_order': 'others',
        'p_limit': limit - local.length,
        'p_offset': offset + local.length - ownAndFollowed,
        'p_exclude': hidden,
      });
      return [...local, ...others];
    } catch (error) {
      throw PostsPageIncomplete(local, error);
    }
  }

  @override
  Future<Post?> updatePost({required String id, String? caption}) async {
    final row = await _powerSyncRepository.db().execute(
      '''
UPDATE posts
SET
  caption = ?2,
  updated_at = ?3
WHERE id = ?1
RETURNING *
''',
      [id, caption, DateTime.timestamp().toIso8601String()],
    );
    if (row.isEmpty) return null;
    final json = Map<String, dynamic>.from(row.first);
    final media = _decodeMedia(json['media'] as String);
    return Post.fromJson(json, media: media);
  }

  /// One row per comment: its likes as the server counts them (the phone has
  /// only the user's own likes), whether the user liked it, and whether the
  /// post's author did.
  @override
  Stream<Map<String, CommentStats>> commentStatsOf({
    required List<String> commentIds,
  }) {
    if (commentIds.isEmpty) return Stream.value(const {});
    final me = currentUserId;
    return _powerSyncRepository
        .db()
        .watch(
          '''
SELECT
  c.id AS comment_id,
  c.likes_count AS likes,
  c.liked_by_author AS liked_by_author,
  c.post_owner_id AS post_owner_id,
  EXISTS (SELECT 1 FROM likes l
     WHERE l.user_id = ?2 AND l.comment_id = c.id) AS is_liked
FROM comments c
WHERE c.id IN (SELECT value FROM json_each(?1))
''',
          parameters: [jsonEncode(commentIds), me],
        )
        .map(
          (rows) => {
            for (final row in rows)
              row['comment_id'] as String: () {
                final id = row['comment_id'] as String;
                final isLiked = ((row['is_liked'] as int?) ?? 0) == 1;
                return CommentStats(
                  likes: _pendingLikes.apply(
                    id,
                    count: (row['likes'] as int?) ?? 0,
                    liked: isLiked,
                  ),
                  isLiked: isLiked,
                  // The user's own heart shows at once on their own post.
                  isLikedByPostAuthor: row['post_owner_id'] == me
                      ? isLiked
                      : ((row['liked_by_author'] as int?) ?? 0) == 1,
                );
              }(),
          },
        );
  }

  /// One row per post: its counts as the server keeps them (`post_stats`,
  /// or — for a post only a server list brought — what that list said), the
  /// user's like, save and follow, and the author's badge and places.
  /// PowerSync re-runs it when any of those tables changes — once for the
  /// whole screen instead of once per card and column — and it re-runs when
  /// a server list brings new numbers.
  @override
  Stream<Map<String, PostStats>> postStatsOf({
    required List<String> postIds,
  }) {
    if (postIds.isEmpty) return Stream.value(const {});
    final me = currentUserId;
    return restartOn(
      _remotePosts.changes,
      () => _powerSyncRepository
          .db()
          .watch(
            '''
SELECT
  ids.value AS post_id,
  (p.id IS NOT NULL OR wp.id IS NOT NULL) AS has_post,
  ps.id IS NOT NULL AS has_stats,
  ps.likes_count AS likes,
  ps.comments_count AS comments,
  ps.wishlists_count AS wishlists,
  EXISTS (SELECT 1 FROM likes l
     WHERE l.user_id = ?2 AND l.post_id = ids.value) AS is_liked,
  EXISTS (SELECT 1 FROM saved_posts s
     WHERE s.user_id = ?2 AND s.post_id = ids.value) AS is_bookmarked,
  EXISTS (SELECT 1 FROM wishlists w
     WHERE w.user_id = ?2 AND w.post_id = ids.value) AS is_wishlisted,
  f.status AS follow_status,
  f.id IS NOT NULL AS has_follow,
  a.id IS NOT NULL AS has_author,
  a.referral_tier AS author_tier,
  a.referral_tier_expires_at AS author_tier_expires_at,
  st.places_count AS author_places
FROM json_each(?1) ids
  LEFT JOIN posts p ON p.id = ids.value
  -- A wish (Home shows them): its own table on the phone.
  LEFT JOIN $wishPostsTable wp ON wp.id = ids.value
  LEFT JOIN post_stats ps ON ps.id = ids.value
  LEFT JOIN profiles a ON a.id = COALESCE(p.user_id, wp.user_id, json_extract(?3, '\$."' || ids.value || '"'))
  LEFT JOIN profile_stats st ON st.id = COALESCE(p.user_id, wp.user_id, json_extract(?3, '\$."' || ids.value || '"'))
  LEFT JOIN subscriptions f ON f.subscriber_id = ?2
    AND f.subscribed_to_id = COALESCE(p.user_id, wp.user_id, json_extract(?3, '\$."' || ids.value || '"'))
''',
            parameters: [
              jsonEncode(postIds),
              me,
              // Authors of the posts only a server list brought.
              jsonEncode({
                for (final id in postIds)
                  if (_remotePosts[id] case final remote?) id: remote.authorId,
              }),
            ],
          )
          .map((rows) {
            final now = DateTime.now();
            final stats = <String, PostStats>{};
            for (final row in rows) {
              final id = row['post_id'] as String;
              final remote = _remotePosts[id];
              // The server's counts arrive a moment after a new post; until
              // then it reads as none.
              final hasStats =
                  row['has_stats'] == 1 ||
                  (remote == null && row['has_post'] == 1);
              // Neither on the phone nor from a list: nothing to tell yet.
              if (!hasStats && remote == null) continue;
              final isLiked = row['is_liked'] == 1;
              final likes = hasStats
                  ? _pendingLikes.apply(
                      id,
                      count: (row['likes'] as int?) ?? 0,
                      liked: isLiked,
                    )
                  : remote!.likes +
                        (isLiked ? 1 : 0) -
                        (remote.likedByMe ? 1 : 0);
              final isWishlisted = row['is_wishlisted'] == 1;
              final wishlists = hasStats
                  ? _pendingWishlists.apply(
                      id,
                      count: (row['wishlists'] as int?) ?? 0,
                      liked: isWishlisted,
                    )
                  : remote!.wishlists +
                        (isWishlisted ? 1 : 0) -
                        (remote.wishlistedByMe ? 1 : 0);
              final status = row['follow_status'] as String?;
              final hasFollow = row['has_follow'] == 1;
              final hasAuthor = row['has_author'] == 1;
              stats[id] = PostStats(
                likes: likes < 0 ? 0 : likes,
                comments: hasStats
                    ? (row['comments'] as int?) ?? 0
                    : remote!.comments,
                isLiked: isLiked,
                isBookmarked: row['is_bookmarked'] == 1,
                wishlists: wishlists < 0 ? 0 : wishlists,
                isWishlisted: isWishlisted,
                isAuthorFollowed:
                    hasFollow && (status == null || status == 'accepted'),
                isAuthorFollowRequested: hasFollow && status == 'pending',
                authorTier: hasAuthor
                    ? _liveTier(
                        row['author_tier'] as int?,
                        row['author_tier_expires_at'] as String?,
                        now,
                      )
                    : _liveTier(
                        remote?.authorTier,
                        remote?.authorTierExpiresAt,
                        now,
                      ),
                authorPlaces:
                    (row['author_places'] as int?) ?? remote?.authorPlaces ?? 0,
              );
            }
            return stats;
          }),
    );
  }

  /// [travelTierOf]'s rule: a tier counts only until it runs out.
  static int _liveTier(int? tier, String? expiresAt, DateTime now) {
    if (tier == null || tier <= 0) return 0;
    final endsAt = DateTime.tryParse(expiresAt ?? '');
    if (endsAt == null) return 0;
    return now.isBefore(endsAt) ? tier : 0;
  }

  @override
  Stream<bool> isLiked({
    required String id,
    String? userId,
    bool post = true,
  }) {
    final statement = post ? 'post_id' : 'comment_id';
    return _powerSyncRepository
        .db()
        .watch(
          '''
      SELECT EXISTS (
        SELECT 1 
        FROM likes
        WHERE user_id = ? AND $statement = ? AND $statement IS NOT NULL
      )
''',
          parameters: [userId ?? currentUserId, id],
        )
        .map((event) => (event.first.values.first! as int).isTrue);
  }

  @override
  Future<Post?> getPostBy({required String id}) async {
    // A post, or a wish (its own table on the phone, marked).
    String byId(String table, {required bool wish}) =>
        '''
SELECT
  $table.*,
  ${wish ? 1 : 0} AS is_wish,
  $table.user_id as user_id,
  p.avatar_url as avatar_url,
  p.username as username,
  p.full_name as full_name
FROM
  $table
  join profiles p on $table.user_id = p.id
WHERE $table.id = ? AND ${_visibleAuthorSql('$table.user_id')}
  AND ${_postReadySql(table)}
  ''';
    final db = _powerSyncRepository.db();
    final row =
        await db.getOptional(byId('posts', wish: false), [id]) ??
        await db.getOptional(byId(wishPostsTable, wish: true), [id]);
    if (row == null) {
      // Not on the phone (someone the user doesn't follow): the server's,
      // if they may see it.
      final List<Post> posts;
      try {
        posts = await _serverPosts('post_by_id', {'p_id': id});
      } catch (error) {
        throw PostLoadFailed(error);
      }
      return posts.isEmpty ? null : posts.first;
    }
    final json = Map<String, dynamic>.from(row);
    final postMedia = _decodeMedia(json['media'] as String);
    return Post.fromJson(json, media: postMedia);
  }

  @override
  Future<void> like({
    required String id,
    bool post = true,
    bool? liked,
  }) async {
    final me = currentUserId;
    if (me == null) return;
    final statement = post ? 'post_id' : 'comment_id';
    // Check and write in one transaction: writes run one at a time, so two
    // quick taps no longer both saw "not liked" and inserted twice (or a
    // stale "liked" turned a double tap into an unlike).
    await _powerSyncRepository.db().writeTransaction((tx) async {
      final exists = await tx.getOptional(
        'SELECT 1 FROM likes '
        'WHERE user_id = ? AND $statement = ? AND $statement IS NOT NULL',
        [me, id],
      );
      final want = liked ?? exists == null;
      if (want != (exists != null)) {
        // The server's count moves only once the like syncs; show the change
        // now (see [PendingLikes]).
        final counted = await tx.getOptional(
          post
              ? 'SELECT likes_count FROM post_stats WHERE id = ?'
              : 'SELECT likes_count FROM comments WHERE id = ?',
          [id],
        );
        if (counted != null) {
          _pendingLikes.record(
            id,
            base: (counted['likes_count'] as int?) ?? 0,
            likedBefore: exists != null,
          );
        }
      }
      if (want && exists == null) {
        await tx.execute(
          'INSERT INTO likes(user_id, $statement, id) VALUES(?, ?, uuid())',
          [me, id],
        );
      } else if (!want && exists != null) {
        await tx.execute(
          'DELETE FROM likes '
          'WHERE user_id = ? AND $statement = ? AND $statement IS NOT NULL',
          [me, id],
        );
      }
    });
  }

  @override
  Future<void> wishlist({required String id, bool? wished}) async {
    final me = currentUserId;
    if (me == null) return;
    // As [like]: the check and the write in one transaction, the count moved
    // now (the server's moves once the row syncs).
    await _powerSyncRepository.db().writeTransaction((tx) async {
      final exists = await tx.getOptional(
        'SELECT 1 FROM wishlists WHERE user_id = ? AND post_id = ?',
        [me, id],
      );
      final want = wished ?? exists == null;
      if (want == (exists != null)) return;
      final counted = await tx.getOptional(
        'SELECT wishlists_count FROM post_stats WHERE id = ?',
        [id],
      );
      if (counted != null) {
        _pendingWishlists.record(
          id,
          base: (counted['wishlists_count'] as int?) ?? 0,
          likedBefore: exists != null,
        );
      }
      if (want) {
        await tx.execute(
          'INSERT INTO wishlists(user_id, post_id, id) VALUES(?, ?, uuid())',
          [me, id],
        );
      } else {
        await tx.execute(
          'DELETE FROM wishlists WHERE user_id = ? AND post_id = ?',
          [me, id],
        );
      }
    });
  }

  @override
  Future<void> hidePost({required String postId}) async {
    final me = currentUserId;
    if (me == null) return;
    await _powerSyncRepository.db().execute(
      '''
INSERT INTO hidden_posts(id, user_id, post_id, created_at)
SELECT uuid(), ?1, ?2, ?3
WHERE NOT EXISTS (
  SELECT 1 FROM hidden_posts WHERE user_id = ?1 AND post_id = ?2
)''',
      [me, postId, DateTime.timestamp().toIso8601String()],
    );
    _postRemovals.add(PostRemoval.post(postId));
  }

  @override
  Future<void> bookmarkPost({required String postId}) async {
    final me = currentUserId;
    if (me == null) return;
    // One transaction, like `like`: quick taps run one after the other.
    await _powerSyncRepository.db().writeTransaction((tx) async {
      final exists = await tx.getOptional(
        'SELECT 1 FROM saved_posts WHERE user_id = ? AND post_id = ?',
        [me, postId],
      );
      if (exists == null) {
        await tx.execute(
          '''
          INSERT INTO saved_posts(id, user_id, post_id, created_at)
            VALUES(uuid(), ?, ?, ?)
      ''',
          [me, postId, DateTime.timestamp().toIso8601String()],
        );
        return;
      }
      await tx.execute(
        'DELETE FROM saved_posts WHERE user_id = ? AND post_id = ?',
        [me, postId],
      );
    });
  }

  @override
  Stream<bool> isBookmarked({required String postId, String? userId}) {
    return _powerSyncRepository
        .db()
        .watch(
          '''
      SELECT EXISTS (
        SELECT 1
        FROM saved_posts
        WHERE user_id = ? AND post_id = ?
      )
''',
          parameters: [userId ?? currentUserId, postId],
        )
        .map((event) => (event.first.values.first! as int).isTrue);
  }

  @override
  Stream<Set<String>> savedPostIds() => _powerSyncRepository
      .db()
      .watch(
        'SELECT post_id FROM saved_posts WHERE user_id = ?',
        parameters: [currentUserId],
      )
      .map((rows) => {for (final row in rows) row['post_id'] as String});

  /// From the server: a saved post's author is often someone the phone
  /// doesn't keep. Offline, the saved posts on the phone.
  @override
  Future<List<Post>> getSavedPosts({
    required int offset,
    required int limit,
  }) async {
    if (currentUserId == null) return [];
    // From the server only. When it failed, the phone's saved posts stood in
    // — but the phone holds only the user's own and followed authors' posts,
    // so everyone else's looked unsaved, or the whole list "Nothing saved".
    // A failure now reaches the page, which offers Retry.
    return _serverPosts('saved_posts_page', {
      'p_limit': limit,
      'p_offset': offset,
    });
  }

  @override
  Future<void> archivePost({required String postId}) async {
    if (currentUserId == null) return;
    final exists = await _powerSyncRepository.db().execute(
      'SELECT 1 FROM archived_posts WHERE user_id = ? AND post_id = ?',
      [currentUserId, postId],
    );
    if (exists.isEmpty) {
      await _powerSyncRepository.db().execute(
        '''
          INSERT INTO archived_posts(id, user_id, post_id, created_at)
            VALUES(uuid(), ?, ?, ?)
      ''',
        [currentUserId, postId, DateTime.timestamp().toIso8601String()],
      );
      // Archived: out of view like a deleted post (unarchiving brings it
      // back on the next load).
      _postRemovals.add(PostRemoval.post(postId));
      return;
    }
    await _powerSyncRepository.db().execute(
      'DELETE FROM archived_posts WHERE user_id = ? AND post_id = ?',
      [currentUserId, postId],
    );
  }

  @override
  Stream<bool> isArchived({required String postId, String? userId}) {
    return _powerSyncRepository
        .db()
        .watch(
          '''
      SELECT EXISTS (
        SELECT 1
        FROM archived_posts
        WHERE user_id = ? AND post_id = ?
      )
''',
          parameters: [userId ?? currentUserId, postId],
        )
        .map((event) => (event.first.values.first! as int).isTrue);
  }

  @override
  Future<List<Post>> getArchivedPosts({
    required int offset,
    required int limit,
  }) async {
    if (currentUserId == null) return [];
    final result = await _powerSyncRepository.db().getAll(
      '''
SELECT
  posts.id,
  posts.created_at,
  posts.caption,
  posts.media,
  posts.updated_at,
  posts.location,
  posts.user_id as user_id,
  p.avatar_url as avatar_url,
  p.username as username,
  p.full_name as full_name
FROM
  archived_posts
  inner join posts on archived_posts.post_id = posts.id
  left join profiles p on posts.user_id = p.id
WHERE archived_posts.user_id = ?1
ORDER BY archived_posts.created_at DESC LIMIT ?2 OFFSET ?3
    ''',
      [currentUserId, limit, offset],
    );
    return _hydratePosts(result);
  }

  /// The user's own: counted from their follows on the phone, so it moves
  /// the moment they change. Anyone else's: the server's count (the phone
  /// doesn't have their follows), or a count of what it has.
  Stream<int> _countOf({
    required String userId,
    required String serverColumn,
    required String localSql,
  }) => _powerSyncRepository
      .db()
      .watch(
        userId == currentUserId
            ? 'SELECT ($localSql) AS c'
            : 'SELECT COALESCE('
                  '(SELECT $serverColumn FROM profile_stats WHERE id = ?1), '
                  '($localSql)) AS c',
        parameters: [userId],
      )
      .map((rows) => (rows.first['c'] as int?) ?? 0);

  // Only accepted follows count — a 'pending' request to a private account
  // must NOT bump the follower count until it's approved. Legacy rows have
  // NULL status and count as accepted.
  @override
  Stream<int> followersCountOf({required String userId}) => _countOf(
    userId: userId,
    serverColumn: 'followers_count',
    localSql:
        'SELECT COUNT(*) FROM subscriptions WHERE subscribed_to_id = ?1 '
        "AND COALESCE(status, 'accepted') = 'accepted'",
  );

  @override
  Future<void> follow({
    required String followToId,
    String? followerId,
  }) async {
    final me = currentUserId;
    if (me == null) return;
    if (followToId == me) return;
    final follower = followerId ?? me;
    // A private account is followed by REQUEST: the row lands as 'pending'
    // and only unlocks content once the owner accepts it; a public one
    // outright ('accepted'). Unknown (offline, never seen): a request — the
    // server sets the real one either way (subscriptions_enforce). Taking an
    // unknown account for public showed "Following" and counted it, until the
    // server's 'pending' came back.
    final private = await _isPrivate(followToId);
    // Check and write in one transaction: two quick taps both saw "not
    // following" and inserted twice — the server had no unique pair, so the
    // follower count went up by two.
    await _powerSyncRepository.db().writeTransaction((tx) async {
      final exists = await tx.getOptional(
        'SELECT 1 FROM subscriptions '
        'WHERE subscriber_id = ? AND subscribed_to_id = ?',
        [follower, followToId],
      );
      // Already following, or asked: nothing to do. This used to delete it —
      // follow was a toggle, so a quick double tap followed and unfollowed
      // (the "started following you" push still went out), and the second
      // tap of a double tap on a private account withdrew the request.
      if (exists != null) return;
      await tx.execute(
        '''
          INSERT INTO subscriptions(id, subscriber_id, subscribed_to_id, status)
            VALUES(uuid(), ?, ?, ?)
      ''',
        [follower, followToId, private == false ? 'accepted' : 'pending'],
      );
    });
  }

  /// Whether [userId]'s account is private: from their profile on the phone,
  /// else their card from the server; null when neither is to be had.
  Future<bool?> _isPrivate(String userId) async {
    final row = await _powerSyncRepository.db().getOptional(
      'SELECT is_private FROM profiles WHERE id = ?',
      [userId],
    );
    if (row != null) {
      final private = row['is_private'];
      return private == 1 || private == true;
    }
    return (await _cards([userId]))[userId]?.user.isPrivate;
  }

  @override
  Future<void> acceptFollowRequest({required String requesterId}) async {
    if (currentUserId == null) return;
    await _powerSyncRepository.db().execute(
      '''
        UPDATE subscriptions SET status = 'accepted'
        WHERE subscriber_id = ? AND subscribed_to_id = ? AND status = 'pending'
      ''',
      [requesterId, currentUserId],
    );
  }

  @override
  Future<void> declineFollowRequest({required String requesterId}) async {
    if (currentUserId == null) return;
    await _powerSyncRepository.db().execute(
      '''
        DELETE FROM subscriptions
        WHERE subscriber_id = ? AND subscribed_to_id = ? AND status = 'pending'
      ''',
      [requesterId, currentUserId],
    );
  }

  @override
  Stream<String> followState({required String userId, String? followerId}) {
    if (followerId == null && currentUserId == null) {
      return const Stream.empty();
    }
    return _powerSyncRepository
        .db()
        .watch(
          '''
    SELECT status FROM subscriptions
    WHERE subscriber_id = ? AND subscribed_to_id = ?
    ''',
          parameters: [followerId ?? currentUserId, userId],
        )
        .map(
          (event) => event.isEmpty
              ? 'none'
              // Rows written before the status column existed read as null;
              // treat those as an accepted follow.
              : (event.first['status'] as String?) ?? 'accepted',
        );
  }

  @override
  Future<void> unfollow({
    required String unfollowId,
    String? unfollowerId,
  }) async {
    if (currentUserId == null) return;
    await _powerSyncRepository.db().execute(
      '''
          DELETE FROM subscriptions WHERE subscriber_id = ? AND subscribed_to_id = ?
      ''',
      [unfollowerId ?? currentUserId, unfollowId],
    );
  }

  @override
  Future<void> removeFollower({required String id}) async {
    if (currentUserId == null) return;
    await _powerSyncRepository.db().execute(
      '''
          DELETE FROM subscriptions WHERE subscriber_id = ? AND subscribed_to_id = ?
      ''',
      [id, currentUserId],
    );
  }

  @override
  Stream<int> followingsCountOf({
    required String userId,
  }) => _countOf(
    userId: userId,
    serverColumn: 'following_count',
    localSql:
        'SELECT COUNT(*) FROM subscriptions WHERE subscriber_id = ?1 '
        "AND COALESCE(status, 'accepted') = 'accepted'",
  );

  @override
  Future<List<User>> getFollowers({
    String? userId,
    int? limit,
    int offset = 0,
  }) => _followList(
    userId: userId ?? currentUserId,
    followers: true,
    limit: limit,
    offset: offset,
  );

  /// The most `follow_list` hands out per call.
  static const _followListMax = 200;

  /// [userId]'s followers ([followers]) or followings, from the server: the
  /// phone keeps the user's own follows but not the people behind them, nor
  /// anyone else's. A private account's lists only show to its followers.
  /// [limit] from [offset] (null: the first 200), asked for 200 at a time —
  /// the server's most: the lists stopped at 200. The user's own list leaves
  /// out anyone they unfollowed or removed on the phone that the server
  /// doesn't know about yet. Offline, the user's own list is the people on
  /// the phone ([_followListSql]); anyone else's throws (the phone holds only
  /// part of it, which read as the whole list).
  Future<List<User>> _followList({
    required String? userId,
    required bool followers,
    int? limit,
    int offset = 0,
  }) async {
    if (userId == null) return const [];
    final want = limit ?? _followListMax;
    try {
      final users = <User>[];
      while (users.length < want) {
        final left = want - users.length;
        final ask = left < _followListMax ? left : _followListMax;
        final rows = await _powerSyncRepository.postgrest().rpc<List<dynamic>>(
          'follow_list',
          params: {
            'p_user': userId,
            'p_followers': followers,
            'p_limit': ask,
            'p_offset': offset + users.length,
          },
        );
        users.addAll(rows.cast<Map<String, dynamic>>().map(User.fromJson));
        if (rows.length < ask) break;
      }
      if (userId != currentUserId) return users.toList(growable: false);
      final current = await _powerSyncRepository.db().getAll(
        followers
            ? 'SELECT subscriber_id AS id FROM subscriptions '
                  'WHERE subscribed_to_id = ?'
            : 'SELECT subscribed_to_id AS id FROM subscriptions '
                  'WHERE subscriber_id = ?',
        [userId],
      );
      final ids = {for (final row in current) row['id'] as String};
      return users
          .where((user) => ids.contains(user.id))
          .toList(growable: false);
    } catch (_) {
      if (userId != currentUserId) rethrow;
      final rows = await _powerSyncRepository.db().getAll(
        _followListSql(followers: followers),
        [userId, want, offset],
      );
      return rows.safeMap(User.fromJson).toList(growable: false);
    }
  }

  /// The people following [?1] ([followers]) or followed by them, with their
  /// profiles, newest follow first — one query. It used to fetch the ids,
  /// then each profile with its own query, in no particular order. A private
  /// account's list only shows to its followers, and blocked people are left
  /// out of anyone's list. `LIMIT ?2 OFFSET ?3`, for scroll pagination.
  String _followListSql({required bool followers}) {
    final person = followers ? 's.subscriber_id' : 's.subscribed_to_id';
    final owner = followers ? 's.subscribed_to_id' : 's.subscriber_id';
    return '''
SELECT p.*
FROM subscriptions s
  JOIN profiles p ON p.id = $person
WHERE $owner = ?1
  AND COALESCE(s.status, 'accepted') = 'accepted'
  AND ${_visibleAuthorSql('?1')}
  AND ${_notBlockedSql(person)}
ORDER BY s.created_at DESC
LIMIT ?2 OFFSET ?3''';
  }

  @override
  Future<void> clearPushTokenOnServer() async {
    final id = currentUserId;
    if (id == null) return;
    await _powerSyncRepository
        .postgrest()
        .from('profiles')
        .update({'push_token': ''})
        .eq('id', id);
  }

  @override
  Future<void> savePushSettingsOnServer({
    String? pushToken,
    String? lang,
  }) async {
    final id = currentUserId;
    final values = {
      if (pushToken != null) 'push_token': pushToken,
      if (lang != null) 'lang': lang,
    };
    if (id == null || values.isEmpty) return;
    await _powerSyncRepository
        .postgrest()
        .from('profiles')
        .update(values)
        .eq('id', id);
  }

  /// The profiles on the phone, live, and — once — the server's card of
  /// anyone it doesn't have (the phone keeps only the people the user
  /// follows).
  @override
  Stream<Map<String, User>> profilesOf({required List<String> ids}) {
    if (ids.isEmpty) return Stream.value(const {});
    return _powerSyncRepository
        .db()
        .watch(
          'SELECT id, avatar_url, username, full_name FROM profiles '
          'WHERE id IN (SELECT value FROM json_each(?1))',
          parameters: [jsonEncode(ids)],
        )
        .asyncMap((rows) async {
          final profiles = {
            for (final row in rows) row['id'] as String: User.fromJson(row),
          };
          final cards = await _cards([
            for (final id in ids)
              if (!profiles.containsKey(id)) id,
          ]);
          return {
            for (final MapEntry(:key, :value) in cards.entries) key: value.user,
            ...profiles,
          };
        });
  }

  /// The server's cards of people whose profiles aren't on the phone,
  /// fetched a few at a time and kept [_cardLife].
  final _cardCache = <String, ({_Card card, DateTime at})>{};
  final _cardRequests = _Batcher<_Card?>(const Duration(milliseconds: 50));
  static const _cardLife = Duration(minutes: 10);

  /// The most ids `profile_cards` reads per call.
  static const _cardsMax = 200;

  /// The server's card (name, username, avatar, badge) of each of [ids] it
  /// knows; none offline.
  ///
  /// Only ids shaped like a UUID are asked for: the ids of a few moments go to
  /// the server as one `uuid[]`, and a single empty one (a profile not loaded
  /// yet, a story or notification without an author) failed the whole call —
  /// everyone asked for with it lost their name, avatar and badge.
  Future<Map<String, _Card>> _cards(List<String> ids) async {
    final now = DateTime.now();
    final cards = <String, _Card>{};
    final wanted = <String>[];
    for (final id in ids) {
      if (!_uuidShape.hasMatch(id)) continue;
      final cached = _cardCache[id];
      if (cached != null && now.difference(cached.at) < _cardLife) {
        cards[id] = cached.card;
      } else {
        wanted.add(id);
      }
    }
    final fetched = await Future.wait([
      for (final id in wanted)
        _cardRequests
            .get(id, (ids) async {
              // `profile_cards` reads the first [_cardsMax] ids only: a bigger
              // batch goes in parts, or everyone past them came back empty.
              final parts = await Future.wait([
                for (var i = 0; i < ids.length; i += _cardsMax)
                  _powerSyncRepository.postgrest().rpc<List<dynamic>>(
                    'profile_cards',
                    params: {
                      'p_ids': ids.sublist(
                        i,
                        i + _cardsMax < ids.length ? i + _cardsMax : ids.length,
                      ),
                    },
                  ),
              ]);
              final rows = [for (final part in parts) ...part];
              final found = <String, _Card?>{for (final id in ids) id: null};
              for (final row in rows.cast<Map<String, dynamic>>()) {
                found[row['id'] as String] = (
                  user: User.fromJson(row),
                  tier: (row['referral_tier'] as num?)?.toInt(),
                  tierExpiresAt: row['referral_tier_expires_at'] as String?,
                );
              }
              return found;
            })
            .then<_Card?>((card) => card, onError: (Object _) => null),
    ]);
    for (var i = 0; i < wanted.length; i++) {
      final card = fetched[i];
      if (card == null) continue;
      cards[wanted[i]] = card;
      _cardCache[wanted[i]] = (card: card, at: now);
    }
    return cards;
  }

  @override
  Future<List<User>> profilesByIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final placeholders = List.filled(ids.length, '?').join(', ');
    final result = await _powerSyncRepository.db().getAll(
      'SELECT id, avatar_url, username, full_name '
      'FROM profiles WHERE id IN ($placeholders)',
      ids,
    );
    final local = result.safeMap(User.fromJson).toList();
    final found = {for (final user in local) user.id};
    final cards = await _cards([
      for (final id in ids)
        if (!found.contains(id)) id,
    ]);
    return [...local, for (final card in cards.values) card.user];
  }

  /// Whenever the follower count (or, for the user's own list, their
  /// followers on the phone) changes.
  @override
  Stream<void> followersChanged({required String userId}) =>
      _powerSyncRepository
          .db()
          .watch(
            'SELECT '
            '(SELECT followers_count FROM profile_stats WHERE id = ?1) AS n, '
            '(SELECT COUNT(*) FROM subscriptions '
            'WHERE subscribed_to_id = ?1) AS mine',
            parameters: [userId],
          )
          // Other profiles' counts change the table too; only these count.
          .map((rows) => '${rows.first['n']}/${rows.first['mine']}')
          .distinct()
          .map((_) {});

  @override
  Future<List<User>> getFollowings({
    String? userId,
    int? limit,
    int offset = 0,
  }) => _followList(
    userId: userId ?? currentUserId,
    followers: false,
    limit: limit,
    offset: offset,
  );

  @override
  Future<bool> isFollowed({
    required String userId,
    String? followerId,
  }) async {
    final result = await _powerSyncRepository.db().execute(
      '''
    SELECT 1 FROM subscriptions WHERE subscriber_id = ? AND subscribed_to_id = ?
    ''',
      [followerId ?? currentUserId, userId],
    );
    return result.isNotEmpty;
  }

  @override
  Stream<bool> followingStatus({
    required String userId,
    String? followerId,
  }) {
    if (followerId == null && currentUserId == null) {
      return const Stream.empty();
    }
    return _powerSyncRepository
        .db()
        .watch(
          '''
    SELECT 1 FROM subscriptions
    WHERE subscriber_id = ? AND subscribed_to_id = ?
      AND (status = 'accepted' OR status IS NULL)
    ''',
          parameters: [followerId ?? currentUserId, userId],
        )
        .map((event) => event.isNotEmpty);
  }

  /// A comment's author's card: the one the server keeps on the comment
  /// (their profile may not be on the phone), else their profile — the
  /// user's own comment before the server has filled it in.

  static const _commentAuthorSql = '''
  COALESCE(c1.author_avatar_url, p.avatar_url) as avatar_url,
  COALESCE(c1.author_username, p.username) as username,
  COALESCE(c1.author_full_name, p.full_name) as full_name''';

  @override
  Stream<List<Comment>> commentsOf({required String postId}) =>
      _powerSyncRepository
          .db()
          .watch(
            '''
SELECT
  c1.*,
$_commentAuthorSql,
  COUNT(c2.id) AS replies
FROM
  comments c1
  LEFT JOIN
    profiles p ON p.id = c1.user_id
  LEFT JOIN
    comments c2 ON c1.id = c2.replied_to_comment_id
      AND ${_notBlockedSql('c2.user_id')}
WHERE
  c1.post_id = ? AND c1.replied_to_comment_id IS NULL
  AND ${_notBlockedSql('c1.user_id')}
GROUP BY
    c1.id
ORDER BY c1.created_at ASC
''',
            parameters: [postId],
          )
          .map(
            (result) => result.safeMap(Comment.fromRow).toList(growable: false),
          );

  @override
  Future<void> createComment({
    required String postId,
    required String userId,
    required String content,
    String? repliedToCommentId,
  }) => _powerSyncRepository.db().execute(
    '''
INSERT INTO
  comments(id, post_id, user_id, content, created_at, replied_to_comment_id)
VALUES(uuid(), ?, ?, ?, ?, ?)
''',
    [
      postId,
      userId,
      content,
      DateTime.timestamp().toIso8601String(),
      repliedToCommentId,
    ],
  );

  @override
  Future<void> deleteComment({required String id}) =>
      _powerSyncRepository.db().execute(
        '''
DELETE FROM comments
WHERE id = ?
''',
        [id],
      );

  @override
  Stream<List<Comment>> repliedCommentsOf({required String commentId}) =>
      _powerSyncRepository
          .db()
          .watch(
            '''
SELECT
  c1.*,
$_commentAuthorSql
FROM
  comments c1
  LEFT JOIN
    profiles p ON p.id = c1.user_id
WHERE
  c1.replied_to_comment_id = ? AND ${_notBlockedSql('c1.user_id')}
ORDER BY c1.created_at ASC
''',
            parameters: [commentId],
          )
          .map(
            (result) => result.safeMap(Comment.fromRow).toList(growable: false),
          );

  @override
  Future<void> updateUser({
    String? fullName,
    String? email,
    String? username,
    String? avatarUrl,
    String? pushToken,
    String? bio,
    String? birthday,
    String? telegram,
    String? website,
    String? instagram,
    String? gender,
    String? password,
    String? lang,
    bool clearAvatar = false,
    bool clearWebsite = false,
  }) async {
    // Writes straight to the `profiles` table (PowerSync uploads the change).
    // The password and sign-in live in the auth service, not here.
    final userId = currentUserId;
    if (userId == null) return;
    // `null` means "leave alone" for every field here, so removing a value
    // needs its own flag — otherwise an avatar can be replaced but never
    // taken off.
    final fields = <String, dynamic>{
      if (fullName != null) 'full_name': fullName,
      if (username != null) 'username': username,
      if (clearAvatar)
        'avatar_url': null
      else if (avatarUrl != null)
        'avatar_url': avatarUrl,
      if (pushToken != null) 'push_token': pushToken,
      if (email != null) 'email': email,
      if (bio != null) 'bio': bio,
      if (birthday != null) 'birthday': birthday,
      if (telegram != null) 'telegram': telegram,
      if (clearWebsite)
        'website': null
      else if (website != null)
        'website': website,
      if (instagram != null) 'instagram': instagram,
      if (gender != null) 'gender': gender,
      if (lang != null) 'lang': lang,
    };
    if (fields.isEmpty) return;
    final setClause = fields.keys.map((k) => '$k = ?').join(', ');
    await _powerSyncRepository.db().execute(
      'UPDATE profiles SET $setClause WHERE id = ?',
      [...fields.values, userId],
    );
  }

  @override
  Future<void> completeOnboarding() async {
    final userId = currentUserId;
    if (userId == null) return;
    await _powerSyncRepository.db().execute(
      'UPDATE profiles SET onboarded_at = ? WHERE id = ?',
      [DateTime.now().toUtc().toIso8601String(), userId],
    );
  }

  @override
  Future<void> updateUserBio({
    required String userId,
    required String bio,
  }) => _powerSyncRepository.db().execute(
    'UPDATE profiles SET bio = ? WHERE id = ?',
    [bio, userId],
  );

  @override
  Future<void> blockUser({
    required String userId,
    required String blockedId,
  }) async {
    _checkIds(userId, blockedId);
    final exists = await _powerSyncRepository.db().getOptional(
      'SELECT 1 FROM blocked_users WHERE blocker_id = ? AND blocked_id = ?',
      [userId, blockedId],
    );
    if (exists == null) {
      await _powerSyncRepository.db().execute(
        '''
INSERT INTO blocked_users(id, blocker_id, blocked_id, created_at)
VALUES(?, ?, ?, ?)''',
        [uuid.v4(), userId, blockedId, JiffyX.now()],
      );
    }
    // Their posts leave every screen now, not only the home feed.
    _postRemovals.add(PostRemoval.author(blockedId));
    // A block ends the follow both ways (and any pending request), as the
    // block dialog says. Its own statement, so the block above stands even if
    // this part were ever refused by the server.
    await _powerSyncRepository.db().execute(
      '''
DELETE FROM subscriptions
WHERE (subscriber_id = ?1 AND subscribed_to_id = ?2)
   OR (subscriber_id = ?2 AND subscribed_to_id = ?1)''',
      [userId, blockedId],
    );
  }

  @override
  Future<void> unblockUser({
    required String userId,
    required String blockedId,
  }) async {
    _checkIds(userId, blockedId);
    await _powerSyncRepository.db().execute(
      'DELETE FROM blocked_users WHERE blocker_id = ? AND blocked_id = ?',
      [userId, blockedId],
    );
  }

  @override
  Stream<bool> isBlocked({
    required String userId,
    required String otherUserId,
  }) => _powerSyncRepository
      .db()
      .watch(
        'SELECT 1 FROM blocked_users WHERE blocker_id = ? AND blocked_id = ?',
        parameters: [userId, otherUserId],
      )
      .map((rows) => rows.isNotEmpty);

  @override
  Stream<Set<String>> blockedPeersOf({required String userId}) =>
      _powerSyncRepository
          .db()
          .watch(
            '''
SELECT blocked_id AS peer FROM blocked_users WHERE blocker_id = ?1
UNION
SELECT blocker_id FROM blocked_users WHERE blocked_id = ?1''',
            parameters: [userId],
          )
          .map((rows) => {for (final row in rows) row['peer'] as String});

  @override
  Stream<List<User>> blockedUsers({required String userId}) => _people(
    'SELECT blocked_id AS id FROM blocked_users '
    'WHERE blocker_id = ? ORDER BY created_at DESC',
    [userId],
  );

  @override
  Future<void> updatePrivacy({
    required String userId,
    required bool isPrivate,
  }) => _powerSyncRepository.db().execute(
    'UPDATE profiles SET is_private = ? WHERE id = ?',
    [isPrivate ? 1 : 0, userId],
  );

  @override
  Future<List<User>> searchUsers({
    required int limit,
    required int offset,
    required String? query,
    String? userId,
  }) async {
    if (query == null || _searchKey(query).isEmpty) return <User>[];
    final me = currentUserId;

    // Server-first, so EVERY account is findable, not just the profiles
    // already synced to this device. `search_profiles` matches a search key of
    // the query against usernames and names (Cyrillic and Latin alike, see
    // oci-backend/sql/search_profiles.sql) and takes the query as a parameter.
    // Falls back to the same match on the local profiles when offline.
    try {
      final rows = await _powerSyncRepository.postgrest().rpc<List<dynamic>>(
        'search_profiles',
        params: {'p_query': query, 'p_limit': limit, 'p_offset': offset},
      );
      // The server doesn't know about blocks yet; drop them here, both ways.
      final blocked = await _blockedPeerIds();
      return rows
          .cast<Map<String, dynamic>>()
          .map(User.fromJson)
          .where((user) => user.id != me && !blocked.contains(user.id))
          .toList(growable: false);
    } catch (_) {
      // Offline / server error — fall back to the local synced profiles.
    }

    final rows = await _powerSyncRepository.db().getAll(
      '''
SELECT id, avatar_url, full_name, username
  FROM profiles
WHERE id <> ?1
  AND ${_notBlockedSql('profiles.id')}
''',
      [currentUserId],
    );
    final key = _searchKey(query);
    bool startsWith(Row row) =>
        _searchKey(row['username'] as String? ?? '').startsWith(key) ||
        _searchKey(row['full_name'] as String? ?? '').startsWith(key);
    final matches =
        rows
            .where(
              (row) =>
                  _searchKey(row['username'] as String? ?? '').contains(key) ||
                  _searchKey(row['full_name'] as String? ?? '').contains(key),
            )
            .toList()
          ..sort((a, b) {
            final byStart = (startsWith(b) ? 1 : 0) - (startsWith(a) ? 1 : 0);
            if (byStart != 0) return byStart;
            return (a['username'] as String? ?? '').compareTo(
              b['username'] as String? ?? '',
            );
          });
    return matches
        .skip(offset)
        .take(limit)
        .map(User.fromJson)
        .toList(growable: false);
  }

  /// The search key of [text]: lower-cased, whitespace collapsed, apostrophes
  /// dropped, Cyrillic (Russian and Uzbek) spelled in Latin and the common
  /// double spellings folded (kh / x -> h, zh -> j) — so "Шаҳзод", "Shakhzod"
  /// and "shahzod" all match. Must stay in step with `search_key` in
  /// oci-backend/sql/search_profiles.sql.
  static String _searchKey(String text) {
    var s = text.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    for (final MapEntry(:key, :value) in _cyrillicDigraphs.entries) {
      s = s.replaceAll(key, value);
    }
    final out = StringBuffer();
    for (final rune in s.runes) {
      final char = String.fromCharCode(rune);
      final latin = _cyrillicLetters[char];
      if (latin != null) {
        out.write(latin);
      } else if (!_droppedInSearch.contains(char)) {
        out.write(char);
      }
    }
    return out
        .toString()
        .replaceAll('kh', 'h')
        .replaceAll('zh', 'j')
        .replaceAll('x', 'h');
  }

  static const _cyrillicDigraphs = {
    'щ': 'sh',
    'ш': 'sh',
    'ч': 'ch',
    'ц': 'ts',
    'ю': 'yu',
    'я': 'ya',
    'ё': 'yo',
    'ж': 'j',
    'х': 'h',
    'ҳ': 'h',
  };

  static const _cyrillicLetters = {
    'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'з': 'z', //
    'и': 'i', 'й': 'y', 'к': 'k', 'л': 'l', 'м': 'm', 'н': 'n', 'о': 'o', //
    'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'u', 'ф': 'f', 'ы': 'i', //
    'э': 'e', 'ў': 'o', 'қ': 'q', 'ғ': 'g',
  };

  static const _droppedInSearch = {'ъ', 'ь', "'", '’', 'ʻ', 'ʼ', '`'};

  /// From the server, which knows everyone; offline, the profiles on the
  /// phone.
  @override
  Future<List<User>> suggestedUsers({int limit = 50}) async {
    final me = currentUserId;
    if (me == null) return <User>[];
    try {
      final rows = await _powerSyncRepository.postgrest().rpc<List<dynamic>>(
        'suggested_profiles',
        params: {'p_limit': limit},
      );
      return rows
          .cast<Map<String, dynamic>>()
          .map(User.fromJson)
          .toList(growable: false);
    } catch (_) {}
    final result = await _powerSyncRepository.db().getAll(
      '''
SELECT id, avatar_url, full_name, username, bio, is_private
FROM profiles
WHERE id <> ?1
  AND id NOT IN (
    SELECT subscribed_to_id FROM subscriptions WHERE subscriber_id = ?1
  )
  AND ${_notBlockedSql('profiles.id')}
LIMIT ?2
''',
      [me, limit],
    );
    return result.safeMap(User.fromJson).toList(growable: false);
  }

  @override
  Future<void> createStory({
    required User author,
    required StoryContentType contentType,
    required String contentUrl,
    String? id,
    int? duration,
    String? locationName,
    double? locationLat,
    double? locationLng,
  }) => _powerSyncRepository.db().execute(
    '''
insert into stories (id, user_id, content_type, content_url, duration, created_at, expires_at, location_name, location_lat, location_lng)
values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
''',
    [
      id ?? uuid.v4(),
      author.id,
      contentType.toJson(),
      contentUrl,
      duration,
      DateTime.timestamp().toIso8601String(),
      DateTime.timestamp().add(1.days).toIso8601String(),
      locationName,
      locationLat,
      locationLng,
    ],
  );

  @override
  Future<void> deleteStory({required String id}) =>
      _powerSyncRepository.db().execute(
        '''
DELETE FROM stories WHERE id = ?
''',
        [id],
      );

  @override
  Future<void> recordStoryView({
    required String storyId,
    required String viewerId,
  }) async {
    // The viewer's own view rows don't sync back to them (only the story's
    // owner gets them), so the table can't tell once the first has gone up;
    // this session's set does (and the server drops a repeat anyway).
    if (!_viewsSent.add('$storyId/$viewerId')) return;
    final already = await _powerSyncRepository.db().getOptional(
      'SELECT 1 FROM story_views WHERE story_id = ? AND user_id = ?',
      [storyId, viewerId],
    );
    if (already != null) return;
    await _powerSyncRepository.db().execute(
      'INSERT INTO story_views (id, story_id, user_id, created_at) '
      'VALUES (?, ?, ?, ?)',
      [uuid.v4(), storyId, viewerId, DateTime.timestamp().toIso8601String()],
    );
  }

  @override
  Stream<int> storyViewsCountOf({required String storyId}) => _storyViews(
    storyId,
    onPhone: () => _powerSyncRepository
        .db()
        .watch(
          'SELECT COUNT(*) AS c FROM story_views sv '
          'WHERE sv.story_id = ? AND ${_notBlockedSql('sv.user_id')}',
          parameters: [storyId],
        )
        .map((rows) => (rows.first['c'] as int?) ?? 0),
    onServer: () async =>
        ((await _powerSyncRepository.postgrest().rpc<dynamic>(
                  'story_view_count',
                  params: {'p_story': storyId},
                ))
                as num?)
            ?.toInt() ??
        0,
  );

  @override
  Stream<List<User>> storyViewersOf({required String storyId, int? limit}) =>
      _storyViews(
        storyId,
        onPhone: () => _people(
          '''
SELECT sv.user_id AS id FROM story_views sv
WHERE sv.story_id = ? AND ${_notBlockedSql('sv.user_id')}
ORDER BY sv.created_at DESC
${limit != null ? 'LIMIT ?' : ''}
''',
          [storyId, if (limit != null) limit],
        ),
        onServer: () async {
          final rows = await _powerSyncRepository.postgrest().rpc<dynamic>(
            'story_viewer_ids',
            params: {'p_story': storyId, 'p_limit': limit ?? 1000},
          );
          return _usersOf([
            if (rows is List)
              for (final row in rows)
                if (row is Map && row['user_id'] is String)
                  row['user_id'] as String,
          ]);
        },
      );

  /// A story's views: from the phone while they sync there (the story is
  /// still shown: its 24 hours, a highlight, the map), from the server once it
  /// is archived (migration 025: its views leave the phone). Follows the story
  /// moving between the two while watched. Off the network, an archived
  /// story's are what the phone has.
  Stream<T> _storyViews<T>(
    String storyId, {
    required Stream<T> Function() onPhone,
    required Future<T> Function() onServer,
  }) {
    StreamSubscription<List<Map<String, dynamic>>>? story;
    StreamSubscription<T>? views;
    bool? archived;
    late final StreamController<T> controller;
    controller = StreamController<T>(
      onListen: () {
        story = _powerSyncRepository
            .db()
            .watch(
              'SELECT visibility FROM stories WHERE id = ?',
              parameters: [storyId],
            )
            .listen((rows) {
              final now =
                  rows.isNotEmpty && rows.first['visibility'] == 'owner';
              if (now == archived) return;
              archived = now;
              unawaited(views?.cancel());
              views =
                  (now
                          ? Stream.fromFuture(
                              onServer().catchError(
                                (Object _) => onPhone().first,
                              ),
                            )
                          : onPhone())
                      .listen(controller.add, onError: controller.addError);
            }, onError: controller.addError);
      },
      onCancel: () async {
        await views?.cancel();
        await story?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Stream<List<Story>> activeStories() => _powerSyncRepository
      .db()
      .watch(
        '''
SELECT s.*
FROM stories s
-- As dates, not text: a story made on this phone carries '2026-11-01T…Z',
-- the server's '2026-11-01 …Z', and current_timestamp neither.
WHERE julianday(s.expires_at) > julianday('now')
  AND ${_visibleAuthorSql('s.user_id')}
ORDER BY s.created_at ASC
''',
      )
      .map((event) => event.safeMap(Story.fromJson).toList(growable: false));

  @override
  Stream<List<Story>> getStories({
    required String userId,
    bool includeAuthor = true,
  }) => _powerSyncRepository
      .db()
      .watch(
        '''
SELECT
  s.*${includeAuthor ? ', s.user_id as user_id, p.username, p.full_name, p.avatar_url' : ''}
FROM stories s
  ${includeAuthor ? 'LEFT JOIN profiles p ON s.user_id = p.id' : ''}
WHERE s.user_id = ? AND julianday(s.expires_at) > julianday('now')
  AND ${_visibleAuthorSql('s.user_id')}
ORDER BY s.created_at ASC
''',
        parameters: [userId],
      )
      .map((event) => event.safeMap(Story.fromJson).toList(growable: false));

  @override
  Stream<List<String>> followingsWithActiveStories({String? userId}) =>
      _powerSyncRepository
          .db()
          .watch(
            '''
SELECT DISTINCT s.user_id AS user_id
FROM stories s
  INNER JOIN subscriptions f ON f.subscribed_to_id = s.user_id
WHERE f.subscriber_id = ? AND julianday(s.expires_at) > julianday('now')
  AND COALESCE(f.status, 'accepted') = 'accepted'
  AND ${_visibleAuthorSql('s.user_id')}
''',
            parameters: [userId ?? currentUserId],
          )
          .map(
            (rows) => rows
                .map((row) => row['user_id'] as String)
                .toList(growable: false),
          );

  @override
  Future<Story?> getStoryBy({required String id}) async {
    final row = await _powerSyncRepository.db().getOptional(
      '''
SELECT s.*, s.user_id as user_id, p.username, p.full_name, p.avatar_url
FROM stories s
  LEFT JOIN profiles p ON s.user_id = p.id
WHERE s.id = ? AND ${_visibleAuthorSql('s.user_id')}
''',
      [id],
    );
    if (row != null) return Story.fromJson(row);
    // Not on the phone (someone the user doesn't follow): the server's, if
    // they may see it.
    try {
      final rows = await _powerSyncRepository.postgrest().rpc<List<dynamic>>(
        'story_by_id',
        params: {'p_id': id},
      );
      if (rows.isEmpty) return null;
      return Story.fromJson(rows.first as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<List<Story>> archivedStoriesOf({required String userId}) =>
      _powerSyncRepository
          .db()
          .watch(
            '''
SELECT s.*, s.user_id as user_id, p.username, p.full_name, p.avatar_url
FROM stories s
  LEFT JOIN profiles p ON s.user_id = p.id
WHERE s.user_id = ?
ORDER BY s.created_at DESC
''',
            parameters: [userId],
          )
          .map(
            (event) => event.safeMap(Story.fromJson).toList(growable: false),
          );

  @override
  Stream<List<Story>> locationStoriesOf({
    required String userId,
    required String regionIso,
    double? lat,
    double? lng,
    double radiusDegrees = 0.0002,
  }) {
    // A pin and a whole region are the same table, told apart by whether the
    // row carries coordinates — so the point view never picks up region pins
    // sitting at some unrelated spot. The radius is tight (~22 m): a story pin
    // is an exact point, so two distinct pins in one region stay separate.
    final scoped = lat != null && lng != null;
    return _powerSyncRepository
        .db()
        .watch(
          '''
SELECT s.*, s.user_id as user_id, p.username, p.full_name, p.avatar_url
FROM location_stories ls
  INNER JOIN stories s ON s.id = ls.story_id
  LEFT JOIN profiles p ON s.user_id = p.id
WHERE ls.user_id = ?1 AND ls.region_iso = ?2
  -- Only the place owner's own stories (the server now refuses pinning
  -- anyone else's; this ignores any pinned in before), like highlights.
  AND s.user_id = ls.user_id
  AND ${_visibleAuthorSql('s.user_id')}
  ${scoped ? 'AND ls.lat IS NOT NULL AND ABS(ls.lat - ?3) <= ?4 '
                    'AND ls.lng IS NOT NULL AND ABS(ls.lng - ?5) <= ?4' : ''}
ORDER BY ls.created_at DESC
''',
          parameters: [
            userId,
            regionIso,
            if (scoped) ...[lat, radiusDegrees, lng],
          ],
        )
        .map((event) => event.safeMap(Story.fromJson).toList(growable: false));
  }

  @override
  Future<void> pinStoryToLocation({
    required String userId,
    required String storyId,
    required String regionIso,
    double? lat,
    double? lng,
  }) async {
    // SELECT-then-INSERT rather than ON CONFLICT: the local PowerSync tables
    // carry no unique index for the conflict target to resolve against.
    final existing = await _powerSyncRepository.db().getAll(
      '''
SELECT id FROM location_stories
WHERE user_id = ?1 AND story_id = ?2 AND region_iso = ?3
  AND ((lat IS NULL AND ?4 IS NULL) OR lat = ?4)
  AND ((lng IS NULL AND ?5 IS NULL) OR lng = ?5)
''',
      [userId, storyId, regionIso, lat, lng],
    );
    if (existing.isNotEmpty) return;
    await _powerSyncRepository.db().execute(
      '''
INSERT INTO location_stories (id, user_id, story_id, region_iso, lat, lng, created_at)
VALUES (uuid(), ?1, ?2, ?3, ?4, ?5, ?6)
''',
      [
        userId,
        storyId,
        regionIso,
        lat,
        lng,
        DateTime.timestamp().toIso8601String(),
      ],
    );
  }

  @override
  Future<void> pinStory({
    required String userId,
    required String storyId,
    required String regionIso,
    required double lat,
    required double lng,
    String? placeName,
    String? highlightId,
    String? newHighlightName,
    String? coverUrl,
  }) => _powerSyncRepository.db().writeTransaction((tx) async {
    final now = DateTime.timestamp().toIso8601String();
    final pinned = await tx.getOptional(
      'SELECT id FROM location_stories WHERE user_id = ?1 AND story_id = ?2 '
      'AND region_iso = ?3 AND lat = ?4 AND lng = ?5',
      [userId, storyId, regionIso, lat, lng],
    );
    if (pinned == null) {
      await tx.execute(
        'INSERT INTO location_stories '
        '(id, user_id, story_id, region_iso, lat, lng, created_at) '
        'VALUES (uuid(), ?1, ?2, ?3, ?4, ?5, ?6)',
        [userId, storyId, regionIso, lat, lng, now],
      );
    }
    // The name labels the pin on the map; a blank one keeps the old label.
    final name = placeName?.trim();
    if (name != null && name.isNotEmpty) {
      await tx.execute(
        'UPDATE stories SET location_lat = ?, location_lng = ?, '
        'location_name = ? WHERE id = ?',
        [lat, lng, name, storyId],
      );
    } else {
      await tx.execute(
        'UPDATE stories SET location_lat = ?, location_lng = ? WHERE id = ?',
        [lat, lng, storyId],
      );
    }
    if (highlightId != null) {
      final item = await tx.getOptional(
        'SELECT id FROM story_highlight_items '
        'WHERE highlight_id = ? AND story_id = ?',
        [highlightId, storyId],
      );
      if (item == null) {
        await tx.execute(
          'INSERT INTO story_highlight_items '
          '(id, highlight_id, story_id, created_at) VALUES (?, ?, ?, ?)',
          [uuid.v4(), highlightId, storyId, now],
        );
      }
    }
    if (newHighlightName != null) {
      final newId = uuid.v4();
      await tx.execute(
        'INSERT INTO story_highlights '
        '(id, user_id, name, cover_url, created_at) VALUES (?, ?, ?, ?, ?)',
        [newId, userId, newHighlightName, coverUrl, now],
      );
      await tx.execute(
        'INSERT INTO story_highlight_items '
        '(id, highlight_id, story_id, created_at) VALUES (?, ?, ?, ?)',
        [uuid.v4(), newId, storyId, now],
      );
    }
  });

  @override
  Future<String?> savedRegionNear({
    required String userId,
    required double lat,
    required double lng,
  }) async {
    final row = await _powerSyncRepository.db().getOptional(
      '''
SELECT region_iso AS iso FROM location_stories
WHERE user_id = ?1 AND region_iso IS NOT NULL AND lat IS NOT NULL
  AND ABS(lat - ?2) <= ?4 AND ABS(lng - ?3) <= ?4
UNION ALL
SELECT location_region FROM posts
WHERE user_id = ?1 AND location_region IS NOT NULL
  AND location_lat IS NOT NULL
  AND ABS(location_lat - ?2) <= ?4 AND ABS(location_lng - ?3) <= ?4
LIMIT 1
''',
      [userId, lat, lng, _pinRadiusDegrees],
    );
    final iso = row?['iso'] as String?;
    return iso == null || iso.isEmpty ? null : iso;
  }

  @override
  Future<void> unpinStoryFromLocation({
    required String userId,
    required String storyId,
    required String regionIso,
    double? lat,
    double? lng,
  }) => _powerSyncRepository.db().execute(
    // The pins that put the story on this page: near the point, by the same
    // radius the page lists them with — or, on a whole region's page (no
    // point), all of them in the region. It matched lat/lng exactly and NULL
    // only with NULL, so on a region's page it never matched anything.
    '''
DELETE FROM location_stories
WHERE user_id = ?1 AND story_id = ?2 AND region_iso = ?3
  AND (?4 IS NULL OR (lat IS NOT NULL AND ABS(lat - ?4) <= ?6))
  AND (?5 IS NULL OR (lng IS NOT NULL AND ABS(lng - ?5) <= ?6))
''',
    [userId, storyId, regionIso, lat, lng, _pinRadiusDegrees],
  );

  /// How near a pin has to be to a place's point to count as there; the
  /// place pages list pins with the same default radius.
  static const double _pinRadiusDegrees = 0.0002;

  /// From the server: the phone keeps only the user's own likes.
  @override
  Future<List<User>> getPostLikers({
    required String postId,
    int limit = 30,
    int offset = 0,
  }) async {
    final rows = await _powerSyncRepository.postgrest().rpc<List<dynamic>>(
      'post_likers',
      params: {'p_post': postId, 'p_limit': limit, 'p_offset': offset},
    );
    return rows
        .cast<Map<String, dynamic>>()
        .map(User.fromJson)
        .toList(growable: false);
  }

  @override
  Stream<TravelMap> wishlistGlobeOf({required String userId}) {
    if (!_uuidShape.hasMatch(userId)) return const Stream.empty();
    // The user's own wishes too, on their own globe: one just made shows at
    // once, before the server has it (its photos are up before it is made).
    final own = userId == currentUserId;
    return _powerSyncRepository
        .db()
        // The user's own rows (the only ones on the phone): a change to them
        // asks the server again. Anyone else's globe is asked for once.
        .watch(
          '''
    SELECT post_id AS id, NULL AS location_lat, NULL AS location_lng,
      NULL AS location_name, NULL AS location_region, NULL AS thumb,
      NULL AS photos, NULL AS created_at
    FROM wishlists WHERE user_id = ?1
    ${own ? '''
    UNION ALL
    SELECT id, location_lat, location_lng, location_name, location_region,
      ${_pinThumbSql(wishPostsTable)}, $_pinPhotosSql, created_at
    FROM $wishPostsTable
    WHERE user_id = ?1 AND location_lat IS NOT NULL
      AND location_lng IS NOT NULL''' : ''}
    ORDER BY created_at DESC, id
    ''',
          parameters: [userId],
        )
        .map((rows) => [for (final row in rows) Map<String, Object?>.of(row)])
        .distinct(_sameRows)
        .asyncMap((local) async {
          final rows = await _powerSyncRepository
              .postgrest()
              .rpc<List<dynamic>>(
                'wishlist_globe',
                params: {'p_user': userId},
              );
          final row = rows.whereType<Map<String, dynamic>>().firstOrNull;
          final map = _withOwnWishes(
            row == null
                ? const TravelMap(regions: {}, pins: [])
                : TravelMap.fromRow(
                    own ? _withoutWishesGone(row, userId, local) : row,
                  ),
            local,
          );
          _wishlistAnswers.add((userId: userId, map: map));
          return map;
        });
  }

  /// Every wishlist globe the server gives, and whose: how many posts are
  /// on someone's wishlist follows them ([wishlistCountOf]).
  final _wishlistAnswers =
      StreamController<({String userId, TravelMap map})>.broadcast();

  @override
  Stream<int> wishlistCountOf({required String userId}) {
    StreamSubscription<({String userId, TravelMap map})>? later;
    late final StreamController<int> counts;
    counts = StreamController<int>(
      onListen: () {
        var answered = false;
        later = _wishlistAnswers.stream
            .where((answer) => answer.userId == userId)
            .listen((answer) {
              answered = true;
              counts.add(_wishCount(answer.map));
            });
        unawaited(
          wishlistGlobeOnce(userId: userId).then(
            (map) {
              // One asked anew came first: it is as new.
              if (!answered && !counts.isClosed) counts.add(_wishCount(map));
            },
            onError: (Object _) {},
          ),
        );
      },
      onCancel: () => later?.cancel(),
    );
    return counts.stream.distinct();
  }

  static int _wishCount(TravelMap map) =>
      map.pins.where((pin) => pin.postId != null).length;

  /// The wishlist globes kept ([wishlistGlobeOnce]), each with when it came
  /// and which ask it answered; and those on their way.
  final _wishlistCache = <String, ({TravelMap map, DateTime at, int ask})>{};
  final _wishlistFetching = <String, Future<TravelMap>>{};
  var _wishlistAsks = 0;

  /// How long a wishlist globe kept is new enough not to be asked for
  /// again: someone's wishlist changes on their phone, not this one, so the
  /// one kept is behind by this much at most.
  static const _wishlistLife = Duration(seconds: 30);

  @override
  TravelMap? wishlistGlobeKept({required String userId}) =>
      userId == currentUserId ? null : _wishlistCache[userId]?.map;

  @override
  void refreshWishlistGlobes() {
    _wishlistCache.updateAll(
      (_, kept) => (
        map: kept.map,
        at: DateTime.fromMillisecondsSinceEpoch(0),
        ask: kept.ask,
      ),
    );
    // One on its way may have been asked before the refresh.
    _wishlistFetching.clear();
  }

  @override
  Future<TravelMap> wishlistGlobeOnce({required String userId}) {
    final own = userId == currentUserId;
    // (The user's own is never kept, below.)
    final kept = _wishlistCache[userId];
    if (kept != null && DateTime.now().difference(kept.at) < _wishlistLife) {
      return Future.value(kept.map);
    }
    // One on its way is as fresh as any.
    final fetching = _wishlistFetching[userId];
    if (fetching != null) return fetching;
    final epoch = _travelEpoch;
    final ask = ++_wishlistAsks;
    late final Future<TravelMap> fetch;
    fetch = wishlistGlobeOf(userId: userId).first
        .then(
          (map) {
            if (own || epoch != _travelEpoch) return map;
            final last = _wishlistCache[userId];
            // No different: the one kept (and drawn already).
            final answer = last != null && _sameTravel(last.map, map)
                ? last.map
                : map;
            // An older ask answering last (one from before a refresh)
            // keeps nothing.
            if (last != null && last.ask > ask) return answer;
            _wishlistCache
              ..remove(userId)
              ..[userId] = (map: answer, at: DateTime.now(), ask: ask);
            while (_wishlistCache.length > _travelKept) {
              _wishlistCache.remove(_wishlistCache.keys.first);
            }
            return answer;
          },
          // Offline or the server busy: the last one kept, if any.
          onError: (Object error, StackTrace stack) =>
              kept?.map ?? Error.throwWithStackTrace(error, stack),
        )
        .whenComplete(() {
          if (identical(_wishlistFetching[userId], fetch)) {
            _wishlistFetching.remove(userId);
          }
        });
    _wishlistFetching[userId] = fetch;
    return fetch;
  }

  /// [row] (`wishlist_globe`'s answer for [userId], the user themselves)
  /// without their own wishes no longer on the phone: deleted, the delete
  /// on its way up (the server, asked at once, still had it), each taken
  /// off its region's count. [local] holds the wishes on the phone among
  /// the wishlist's rows (those with a spot). One made on another phone and
  /// not synced yet waits for it: its coming asks again.
  static Map<String, dynamic> _withoutWishesGone(
    Map<String, dynamic> row,
    String userId,
    List<Map<String, Object?>> local,
  ) {
    final points = row['points'];
    if (points is! List) return row;
    final here = {
      for (final wish in local)
        if (wish['location_lat'] != null) wish['id'],
    };
    final regions = <String, dynamic>{
      if (row['regions'] case final Map<dynamic, dynamic> counts)
        for (final MapEntry(:key, :value) in counts.entries) '$key': value,
    };
    final kept = <Object?>[];
    for (final point in points) {
      if (point is Map &&
          point['user_id'] == userId &&
          !here.contains(point['post_id'])) {
        if (point['region'] case final String region
            when regions[region] is num) {
          final left = (regions[region] as num).toInt() - 1;
          if (left > 0) {
            regions[region] = left;
          } else {
            regions.remove(region);
          }
        }
        continue;
      }
      kept.add(point);
    }
    if (kept.length == points.length) return row;
    return {...row, 'points': kept, 'regions': regions};
  }

  @override
  Future<TravelPin?> wishPinOf({required String postId}) async {
    final row = await _powerSyncRepository.db().getOptional(
      '''
    SELECT id, location_lat, location_lng, location_name,
      ${_pinThumbSql(wishPostsTable)} AS thumb, $_pinPhotosSql AS photos
    FROM $wishPostsTable
    WHERE id = ? AND location_lat IS NOT NULL AND location_lng IS NOT NULL
    ''',
      [postId],
    );
    if (row == null) return null;
    return (
      postId: postId,
      lat: (row['location_lat'] as num).toDouble(),
      lng: (row['location_lng'] as num).toDouble(),
      name: row['location_name'] as String?,
      thumb: switch (row['thumb']) {
        final String url when url.isNotEmpty => url,
        _ => null,
      },
      photos: pinPhotos(row['photos']),
    );
  }

  static bool _sameTravel(TravelMap a, TravelMap b) =>
      mapEquals(a.regions, b.regions) && listEquals(a.pins, b.pins);

  static bool _sameRows(
    List<Map<String, Object?>> a,
    List<Map<String, Object?>> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!mapEquals(a[i], b[i])) return false;
    }
    return true;
  }

  /// [server]'s wishlist globe with the user's own wishes on the phone it
  /// hasn't got yet (just made, on their way up) — newest first, ahead of
  /// the rest, each counted in its region. [local] holds them among the
  /// wishlist's rows (those with a spot).
  static TravelMap _withOwnWishes(
    TravelMap server,
    List<Map<String, Object?>> local,
  ) {
    final known = {for (final pin in server.pins) pin.postId};
    final regions = {...server.regions};
    final mine = <TravelPin>[];
    for (final row in local) {
      final id = row['id'];
      final lat = row['location_lat'];
      final lng = row['location_lng'];
      if (id is! String || lat is! num || lng is! num || known.contains(id)) {
        continue;
      }
      mine.add((
        postId: id,
        lat: lat.toDouble(),
        lng: lng.toDouble(),
        name: row['location_name'] as String?,
        thumb: switch (row['thumb']) {
          final String url => url,
          _ => null,
        },
        photos: pinPhotos(row['photos']),
      ));
      if (row['location_region'] case final String region
          when region.isNotEmpty) {
        regions[region] = (regions[region] ?? 0) + 1;
      }
    }
    if (mine.isEmpty) return server;
    return TravelMap(regions: regions, pins: [...mine, ...server.pins]);
  }

  /// From the server, as [getPostLikers]: the phone keeps only the user's
  /// own wishlist.
  @override
  Future<List<User>> getPostWishlisters({
    required String postId,
    int limit = 30,
    int offset = 0,
  }) async {
    final rows = await _powerSyncRepository.postgrest().rpc<List<dynamic>>(
      'post_wishlisters',
      params: {'p_post': postId, 'p_limit': limit, 'p_offset': offset},
    );
    return rows
        .cast<Map<String, dynamic>>()
        .map(User.fromJson)
        .toList(growable: false);
  }
}

/// A person's card from the server ([PowerSyncDatabaseClient._cards]).
typedef _Card = ({User user, int? tier, String? tierExpiresAt});

/// Gathers the keys asked for within [_window] into one call of the loader
/// passed with them (e.g. the profile cards a list builds at once), and
/// hands each caller its own answer.
class _Batcher<T> {
  _Batcher(this._window);

  final Duration _window;
  final _waiting = <String, List<Completer<T>>>{};
  Future<Map<String, T>> Function(List<String> keys)? _load;
  Timer? _timer;

  Future<T> get(
    String key,
    Future<Map<String, T>> Function(List<String> keys) load,
  ) {
    final completer = Completer<T>();
    (_waiting[key] ??= []).add(completer);
    _load = load;
    _timer ??= Timer(_window, _flush);
    return completer.future;
  }

  Future<void> _flush() async {
    _timer = null;
    final waiting = Map.of(_waiting);
    _waiting.clear();
    final load = _load;
    if (load == null || waiting.isEmpty) return;
    try {
      final answers = await load(waiting.keys.toList());
      waiting.forEach((key, completers) {
        for (final completer in completers) {
          if (answers.containsKey(key)) {
            completer.complete(answers[key] as T);
          } else {
            completer.completeError(StateError('No answer for $key'));
          }
        }
      });
    } catch (error, stackTrace) {
      for (final completers in waiting.values) {
        for (final completer in completers) {
          completer.completeError(error, stackTrace);
        }
      }
    }
  }
}
