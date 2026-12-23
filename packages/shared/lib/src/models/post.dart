// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'package:json_annotation/json_annotation.dart';
import 'package:meta/meta.dart';
import 'package:shared/shared.dart';
import 'package:shared/src/models/user_converter.dart';
import 'package:user_repository/user_repository.dart';

part 'post.g.dart';

@immutable
@JsonSerializable(createFactory: false)
/// {@template post}
/// A post model.
/// {@endtemplate}
class Post {
  /// {@macro post}
  const Post({
    required this.id,
    required this.createdAt,
    required this.author,
    required this.caption,
    this.media = const [],
    this.updatedAt,
    this.location,
    this.isWish = false,
  });

  /// Converts a `Map<String, dynamic>` into a [Post] instance.
  factory Post.fromJson(
    Map<String, dynamic> json, {
    required List<Media> media,
  }) => Post(
    id: json['id'] as String,
    createdAt: DateTime.parse(json['created_at'] as String),
    author: User.fromJson(json),
    caption: json['caption'] as String,
    media: media,
    updatedAt: json['updated_at'] != null
        ? DateTime.parse(json['updated_at'] as String)
        : null,
    location: json['location'] as String?,
    // The server's `is_wish` (a boolean), or the phone's mark on a row read
    // from its wishes (1).
    isWish: json['is_wish'] == true || json['is_wish'] == 1,
  );

  /// The post unique identifier.
  final String id;

  /// The author of the post.
  @UserConverter()
  final User author;

  /// The post caption.
  final String caption;

  /// The date time when the post was created.
  final DateTime createdAt;

  /// The date time(if updated) when the post was updated.
  final DateTime? updatedAt;

  /// The list of media of the post.
  final List<Media> media;

  /// The location of the post.
  final String? location;

  /// A wish of its author's own (made on Plus as a post is): on their
  /// wishlist globe, never among their posts, places or counts.
  final bool isWish;

  /// Converts current [Post] instance to a `Map<String, dynamic>`.
  Map<String, dynamic> toJson() => _$PostToJson(this);

  Post copyWith({
    String? id,
    User? author,
    String? caption,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<Media>? media,
    String? location,
    bool? isWish,
  }) {
    return Post(
      id: id ?? this.id,
      author: author ?? this.author,
      caption: caption ?? this.caption,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      media: media ?? this.media,
      location: location ?? this.location,
      isWish: isWish ?? this.isWish,
    );
  }
}

extension PostConverter on PostBlock {
  Post get toPost => Post(
    id: id,
    author: author.toUser,
    caption: caption,
    createdAt: createdAt,
    media: media,
    location: location,
    isWish: isWish,
  );
}
