part of 'post_bloc.dart';

enum PostStatus { initial, loading, success, failure }

@JsonSerializable()
class PostState extends Equatable {
  const PostState({
    required this.status,
    required this.likes,
    required this.likers,
    required this.commentsCount,
    required this.isLiked,
    required this.isOwner,
    this.isBookmarked = false,
    this.wishlists = 0,
    this.isWishlisted = false,
    this.isFollowed,
    this.authorTier = 0,
    this.authorPlaces = 0,
  });

  factory PostState.fromJson(Map<String, dynamic> json) =>
      _$PostStateFromJson(json);

  const PostState.initial()
    : this(
        status: PostStatus.initial,
        likes: 0,
        likers: const [],
        commentsCount: 0,
        isLiked: false,
        isOwner: false,
      );

  final PostStatus status;
  final int likes;
  final List<User> likers;
  final int commentsCount;
  final bool isLiked;
  final bool isOwner;
  final bool isBookmarked;

  /// How many have the post on their wishlist.
  final int wishlists;

  /// Whether it is on the user's wishlist.
  final bool isWishlisted;
  final bool? isFollowed;

  /// The author's travel tier badge (0: none).
  final int authorTier;

  /// How many of the author's posts have a location.
  final int authorPlaces;

  Map<String, dynamic> toJson() => _$PostStateToJson(this);

  @override
  List<Object?> get props => [
    status,
    likes,
    isLiked,
    likers,
    commentsCount,
    isOwner,
    isBookmarked,
    wishlists,
    isWishlisted,
    isFollowed,
    authorTier,
    authorPlaces,
  ];

  PostState copyWith({
    PostStatus? status,
    int? likes,
    List<User>? likers,
    int? commentsCount,
    bool? isLiked,
    bool? isOwner,
    bool? isBookmarked,
    int? wishlists,
    bool? isWishlisted,
    bool? isFollowed,
    int? authorTier,
    int? authorPlaces,
  }) {
    return PostState(
      status: status ?? this.status,
      likes: likes ?? this.likes,
      likers: likers ?? this.likers,
      commentsCount: commentsCount ?? this.commentsCount,
      isLiked: isLiked ?? this.isLiked,
      isOwner: isOwner ?? this.isOwner,
      isBookmarked: isBookmarked ?? this.isBookmarked,
      wishlists: wishlists ?? this.wishlists,
      isWishlisted: isWishlisted ?? this.isWishlisted,
      isFollowed: isFollowed ?? this.isFollowed,
      authorTier: authorTier ?? this.authorTier,
      authorPlaces: authorPlaces ?? this.authorPlaces,
    );
  }
}
