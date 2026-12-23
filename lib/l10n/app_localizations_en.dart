// ignore_for_file: dart-format

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get feedAppBarTitle => 'Feed';

  @override
  String get homeNavBarItemLabel => 'Home';

  @override
  String get searchNavBarItemLabel => 'Search';

  @override
  String get createMediaNavBarItemLabel => 'Create media';

  @override
  String get reelsNavBarItemLabel => 'Reels';

  @override
  String get profileNavBarItemLabel => 'Profile';

  @override
  String get likesText => 'Likes';

  @override
  String likesCountText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count likes',
      one: '$count like',
    );
    return '$_temp0';
  }

  @override
  String likedByText(String userName, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count others',
      one: '$count other',
    );
    return 'Liked by $userName and $_temp0';
  }

  @override
  String get likeText => 'Like';

  @override
  String get unlikeText => 'Unlike';

  @override
  String likesCountTextShort(int count) {
    return '$count';
  }

  @override
  String get originalAudioText => 'Original audio';

  @override
  String get discardEditsText => 'Discard Edits';

  @override
  String get discardText => 'Discard';

  @override
  String get doneText => 'Done';

  @override
  String get draftEmpty => 'Draft empty';

  @override
  String get errorText => 'Error';

  @override
  String get uploadText => 'Upload';

  @override
  String get loseAllEditsText =>
      'If you go back now, you\'ll loose all the edits you\'ve made.';

  @override
  String get saveDraft => 'Save Draft';

  @override
  String get successfullySavedText => 'Successfully saved';

  @override
  String get noPostsText => 'No Posts Yet!';

  @override
  String get noPostFoundText => 'No post found!';

  @override
  String get addCommentText => 'Add a comment';

  @override
  String get noChatsText => 'No chats yet!';

  @override
  String get startChatText => 'Start a chat';

  @override
  String get deleteCommentText => 'Delete comment';

  @override
  String get commentDeleteConfirmationText =>
      'Are you sure you want to delete this comment?';

  @override
  String get deleteMessageText => 'Delete message';

  @override
  String get messageDeleteConfirmationText =>
      'Are you sure you want to delete this message?';

  @override
  String get deleteChatText => 'Delete chat';

  @override
  String get chatDeleteConfirmationText =>
      'This chat will be deleted only for you. The other person will still have it.';

  @override
  String get deleteReelText => 'Delete Reel';

  @override
  String get reelDeleteConfirmationText =>
      'Are you sure you want to delete this Reel?';

  @override
  String get deleteStoryText => 'Delete story';

  @override
  String get storyDeleteConfirmationText =>
      'Are you sure you want to delete this story?';

  @override
  String get commentText => 'Comment';

  @override
  String get commentsText => 'Comments';

  @override
  String get noCommentsText => 'No comments';

  @override
  String get commentsWhenOnlineText => 'Comments will load once you\'re online';

  @override
  String seeAllComments(int count) {
    return 'View all $count comments';
  }

  @override
  String get yourStoryLabel => 'Your story';

  @override
  String get postsText => 'Posts';

  @override
  String get followUser => 'Follow';

  @override
  String get followingUser => 'Following';

  @override
  String get followersText => 'Followers';

  @override
  String get followingsText => 'Following';

  @override
  String get noFollowersText => 'No followers yet';

  @override
  String get noFollowingsText => 'Not following anyone yet';

  @override
  String followersCountText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count followers',
      one: '$count follower',
    );
    return '$_temp0';
  }

  @override
  String followingsCountText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count following',
    );
    return '$_temp0';
  }

  @override
  String postsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Posts',
      one: 'Post',
    );
    return '$_temp0';
  }

  @override
  String get profilePostsAppBarTitle => 'Posts';

  @override
  String followersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Followers',
      one: 'Follower',
    );
    return '$_temp0';
  }

  @override
  String followingsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Followings',
      one: 'Following',
    );
    return '$_temp0';
  }

  @override
  String get optionsText => 'Options';

  @override
  String get viewProfileText => 'View profile';

  @override
  String get editProfileText => 'Edit profile';

  @override
  String get editingText => 'Editing';

  @override
  String get editPostText => 'Edit post';

  @override
  String get shareProfileText => 'Share profile';

  @override
  String get sharePostText => 'Share';

  @override
  String get sharePostCaptionHintText => 'Add a message...';

  @override
  String get sendText => 'Send';

  @override
  String get sendSeparatelyText => 'Send separately';

  @override
  String get addStoryText => 'New';

  @override
  String get sponsoredPostText => 'Sponsored';

  @override
  String get visitSponsoredInstagramProfile => 'Visit Treepnet Profile';

  @override
  String get visitSponsoredPostAuthorProfileText => 'Visit Treepnet Profile';

  @override
  String get learnMoreAboutUserPromoText => 'Learn more';

  @override
  String get visitUserPromoWebsiteText => 'Go to website';

  @override
  String get cancelFollowingText => 'Unfollow';

  @override
  String unfollowPrivateTitle(String username) {
    return 'Unfollow $username?';
  }

  @override
  String get unfollowPrivateText =>
      'This account is private. To see its posts again, you\'ll have to send a follow request.';

  @override
  String get andText => 'and';

  @override
  String othersText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count others',
      one: '$count other',
      zero: '',
    );
    return '$_temp0';
  }

  @override
  String get newPostText => 'New post';

  @override
  String get newStoryText => 'New story';

  @override
  String get newAvatarImageText => 'New avatar image';

  @override
  String get writeCaptionText => 'Write caption...';

  @override
  String get logOutText => 'Log out';

  @override
  String get logOutConfirmationText => 'Are you sure you want to log out?';

  @override
  String get notShowAgainText => 'Dont\'t show again';

  @override
  String get postHiddenText => 'You won\'t see this post in your feed again.';

  @override
  String get blockPostAuthorText => 'Block post author';

  @override
  String get blockAuthorText => 'Block author';

  @override
  String get blockAuthorConfirmationText =>
      'They won\'t be able to find your profile or message you, and you\'ll both stop following each other.';

  @override
  String get blockText => 'Block';

  @override
  String get refreshText => 'Refresh';

  @override
  String get noReelsFoundText => 'No Reels Yet';

  @override
  String get publishText => 'Publish';

  @override
  String get searchText => 'Search';

  @override
  String get addMessageText => 'Add message';

  @override
  String get messageText => 'Message';

  @override
  String get editPictureText => 'Edit picture';

  @override
  String get requiredFieldText => 'This field is required';

  @override
  String passwordLengthErrorText(int count) {
    return 'Password should contain at least $count characters';
  }

  @override
  String get emailInvalidErrorText => 'Email is not correct';

  @override
  String get otpInvalidErrorText =>
      'Invalid code. Please check and re-enter it.';

  @override
  String get changeText => 'Change';

  @override
  String get changePhotoText => 'Change photo';

  @override
  String get fullNameEditDescription =>
      'Help people discover your account by using the name yor\'re known by: either your full name, nickname, or business name.\n\nYou can only change your name twice within 14 days.';

  @override
  String usernameEditDescription(String username) {
    return 'You\'ll be able to change your username back to $username for another 14 days';
  }

  @override
  String profileInfoEditConfirmationText(
    String newUsername,
    String changeType,
  ) {
    return 'Are you sure you want to change your $changeType to $newUsername ?';
  }

  @override
  String get forgotPasswordText => 'Forgot password?';

  @override
  String get recoveryPasswordText => 'Password recovery';

  @override
  String get orText => 'Or';

  @override
  String signInWithText(String provider) {
    return 'Sign in with $provider';
  }

  @override
  String get goBackConfirmationText => 'Are you sure you want to go back?';

  @override
  String get goBackText => 'Go back';

  @override
  String get furtherText => 'Furhter';

  @override
  String get somethingWentWrongText => 'Something went wrong!';

  @override
  String get failedToCreateStoryText => 'Failed to create story';

  @override
  String get successfullyCreatedStoryText => 'Successfully created story!';

  @override
  String get createText => 'Create';

  @override
  String get reelText => 'Reel';

  @override
  String get postText => 'Post';

  @override
  String get storyText => 'Story';

  @override
  String get removeText => 'Remove';

  @override
  String get removeFollowerText => 'Remove follower';

  @override
  String get removeFollowerConfirmationText =>
      'Are you sure you want to remove follower?';

  @override
  String get deletePostText => 'Delete post';

  @override
  String get deletePostConfirmationText =>
      'Are you sure you want to delete this post?';

  @override
  String get cancelText => 'Cancel';

  @override
  String get captionText => 'Caption';

  @override
  String get noCameraFoundText => 'No camera found!';

  @override
  String get videoText => 'VIDEO';

  @override
  String get photoText => 'PHOTO';

  @override
  String get clearImagesText => 'Clear selected images';

  @override
  String get galleryText => 'GALLERY';

  @override
  String get deletingText => 'DELETE';

  @override
  String get notFoundingCameraText => 'No secondary camera found';

  @override
  String get holdButtonText => 'Press and hold to record';

  @override
  String get noMediaFound => 'There is no media';

  @override
  String get noPhotoAccessText =>
      'No access to photos. Allow it in Settings to post from your gallery.';

  @override
  String get selectMorePhotosText => 'Select more photos';

  @override
  String get photoUnavailableText =>
      'This photo isn\'t available (iCloud or no internet).';

  @override
  String get photoCantBeUsedText =>
      'This photo can\'t be used. It was taken out of the selection.';

  @override
  String get acceptAllPermissionsText =>
      'Allow access in Settings to continue.';

  @override
  String get noLastMessagesText => 'No last messages';

  @override
  String get onlineText => 'online';

  @override
  String get moreText => 'More';

  @override
  String get noAccountText => 'Don\'t have an account?';

  @override
  String get alreadyHaveAccountText => 'Already have an account?';

  @override
  String get nameText => 'Name';

  @override
  String get usernameText => 'Username';

  @override
  String get forgotPasswordEmailConfirmationText => 'Email verification';

  @override
  String verificationTokenSentText(String email) {
    return 'Verification token sent to $email';
  }

  @override
  String get emailText => 'Email';

  @override
  String get otpText => 'Reset token';

  @override
  String get changePasswordText => 'Change password';

  @override
  String get passwordText => 'Password';

  @override
  String get newPasswordText => 'New password';

  @override
  String get loginText => 'Login';

  @override
  String get signUpText => 'Sign up';

  @override
  String get bioText => 'Bio';

  @override
  String get postUnavailableText => 'Post unavailable';

  @override
  String get postUnavailableDescriptionText => 'This post is unavailable';

  @override
  String get editText => 'Edit';

  @override
  String get editedText => 'edited';

  @override
  String get deleteText => 'Delete';

  @override
  String get replyText => 'Reply';

  @override
  String replyToText(String username) {
    return 'Reply to $username';
  }

  @override
  String get themeText => 'Theme';

  @override
  String get systemOption => 'System';

  @override
  String get lightModeOption => 'Light';

  @override
  String get darkModeOption => 'Dark';

  @override
  String get languageText => 'Language';

  @override
  String get ruOptionText => 'Russian';

  @override
  String get enOptionText => 'English';

  @override
  String get systemDefaultText => 'System default';

  @override
  String secondsAgo(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds seconds ago',
      one: '1 second ago',
    );
    return '$_temp0';
  }

  @override
  String minutesAgo(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes minutes ago',
      one: '1 minute ago',
    );
    return '$_temp0';
  }

  @override
  String hoursAgo(int hours) {
    String _temp0 = intl.Intl.pluralLogic(
      hours,
      locale: localeName,
      other: '$hours hours ago',
      one: '1 hour ago',
    );
    return '$_temp0';
  }

  @override
  String daysAgo(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days ago',
      one: '1 day ago',
    );
    return '$_temp0';
  }

  @override
  String weeksAgo(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: '$weeks weeks ago',
      one: '1 week ago',
    );
    return '$_temp0';
  }

  @override
  String monthsAgo(int months) {
    String _temp0 = intl.Intl.pluralLogic(
      months,
      locale: localeName,
      other: '$months months ago',
      one: '1 month ago',
    );
    return '$_temp0';
  }

  @override
  String yearsAgo(int years) {
    String _temp0 = intl.Intl.pluralLogic(
      years,
      locale: localeName,
      other: '$years years ago',
      one: '1 year ago',
    );
    return '$_temp0';
  }

  @override
  String likedByLabel(String userName, String and, String count) {
    return 'Liked by <username>$userName</username>$and<count>$count</count>';
  }

  @override
  String get privateAccountTitle => 'This account is private';

  @override
  String get privateAccountSubtitle =>
      'Follow this account to see their posts, stories and travel map.';

  @override
  String get signUpDetailsTitle => 'Create account';

  @override
  String get signUpDetailsSubtitle =>
      'Username, your name, password and date of birth.';

  @override
  String get signUpEmailTitle => 'Your email';

  @override
  String get signUpEmailSubtitle =>
      'We\'ll send a verification code to this address.';

  @override
  String get signUpCodeTitle => 'Enter the code';

  @override
  String signUpCodeSubtitle(String email) {
    return 'Code sent to $email.';
  }

  @override
  String get continueText => 'Continue';

  @override
  String get sendCodeText => 'Send code';

  @override
  String get verifyText => 'Verify';

  @override
  String get backText => 'Back';

  @override
  String get birthdayText => 'Birthday';

  @override
  String get fullNameText => 'Full name';

  @override
  String codeHintText(int length) {
    return '$length-digit code';
  }

  @override
  String get passwordWeakText => 'Weak';

  @override
  String get passwordMediumText => 'Medium';

  @override
  String get passwordStrongText => 'Strong';

  @override
  String get signUpSelectBirthdayError => 'Select your date of birth.';

  @override
  String get signUpInvalidFieldsError => 'Please check the fields above.';

  @override
  String get signUpUsernameTakenError =>
      'This username is taken. Try another one.';

  @override
  String get signUpInvalidEmailError => 'Invalid email address.';

  @override
  String get signUpInvalidCodeError => 'Enter the code correctly.';

  @override
  String get signUpGenericError => 'Something went wrong. Please try again.';

  @override
  String get signUpWeakPasswordError =>
      'Choose a stronger password — 8+ characters with letters, numbers and a symbol.';

  @override
  String get passwordNeedStrongerText => 'You need a stronger password.';

  @override
  String get genderMaleText => 'Male';

  @override
  String get genderFemaleText => 'Female';

  @override
  String get genderNotSayText => 'Prefer not to say';

  @override
  String get genderText => 'Gender';

  @override
  String get linksSectionText => 'Links';

  @override
  String get aboutYouSectionText => 'About you';

  @override
  String get inviteFriendsText => 'Invite friends';

  @override
  String get inviteHeroTitle => 'Invite your friends';

  @override
  String get inviteHeroSubtitle =>
      'Bring your friends to Treepnet — map the places you have been, together.';

  @override
  String get inviteStepShareTitle => 'Share your code';

  @override
  String get inviteStepShareSub => 'Send your invite code to friends';

  @override
  String get inviteStepJoinTitle => 'Your friend joins';

  @override
  String get inviteStepJoinSub => 'They enter your code in the app';

  @override
  String get inviteStepTravelTitle => 'Travel together';

  @override
  String get inviteStepTravelSub => 'Pin your places on the map';

  @override
  String get inviteYourCodeText => 'Your invite code';

  @override
  String get inviteCopyMessageText => 'Copy invite message';

  @override
  String get inviteCopiedText => 'Copied';

  @override
  String inviteMessageBody(String code) {
    return 'Treepnet — map every place you travel! Join me and use my invite code: $code';
  }

  @override
  String get inviteRewardsTitle => 'Rewards';

  @override
  String inviteRewardsSubtitle(int count) {
    return 'Invite friends to unlock badges. Friends invited: $count';
  }

  @override
  String get inviteRedeemCardText => 'Were you invited? Enter the code';

  @override
  String get inviteRedeemDialogTitle => 'Enter invite code';

  @override
  String get inviteRedeemHintText => 'Your friend\'s username or code';

  @override
  String get inviteRedeemOkText => 'Thanks! Invite accepted';

  @override
  String get inviteRedeemAlreadyText => 'You have already been invited';

  @override
  String get inviteRedeemSelfText => 'You cannot invite yourself';

  @override
  String get inviteRedeemUnknownText => 'No such code';

  @override
  String get inviteRedeemFailedText =>
      'Something went wrong — please try again';

  @override
  String get inviteLinkAcceptedText => 'Invite link accepted';

  @override
  String get confirmText => 'Confirm';

  @override
  String get inviteCopyCodeText => 'Copy code';

  @override
  String get inviteCodeHelpText =>
      'Your friend enters this code in Settings → Invite friends.';

  @override
  String get profileLinkCopiedText => 'Profile link copied';

  @override
  String get mapPickLocationTitle => 'Pick a location';

  @override
  String get mapOceanText => 'Ocean';

  @override
  String get mapDragToLandText => 'Drag the pin onto land';

  @override
  String get mapSelectText => 'Select';

  @override
  String get mapPickCountryText => 'Pick a country';

  @override
  String get mapSearchCountryHint => 'Search country...';

  @override
  String get mapSearchRegionHint => 'Search region...';

  @override
  String get onboardingSkipText => 'Skip';

  @override
  String get avatarUploadText => 'Upload photo';

  @override
  String get avatarChangeText => 'Change photo';

  @override
  String get avatarRemoveText => 'Remove photo';

  @override
  String get avatarRemoveConfirmText => 'Remove your profile photo?';

  @override
  String get avatarRemovedText => 'Photo removed';

  @override
  String get avatarUpdatedText => 'Photo updated';

  @override
  String get avatarFailedText =>
      'Could not update the photo — please try again';

  @override
  String get locationPostsTitle => 'Posts here';

  @override
  String get locationPostsThisSpot => 'This spot';

  @override
  String locationPostsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count posts',
      one: '1 post',
      zero: 'No posts yet',
    );
    return '$_temp0';
  }

  @override
  String get locationAddPostText => 'Add post here';

  @override
  String get locationEmptyText => 'Nothing posted from here yet.';

  @override
  String get locationWholeRegionText => 'See the whole region';

  @override
  String get storyReplyHint => 'Send a message';

  @override
  String get storyViewersTitle => 'Viewers';

  @override
  String storyViewsLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count views',
      one: '1 view',
      zero: 'No views',
    );
    return '$_temp0';
  }

  @override
  String get storyNoViewersText => 'No views yet';

  @override
  String get storyReplySentText => 'Reply sent';

  @override
  String get storyReplyFailedText => 'Could not send the reply';

  @override
  String get noStoriesText => 'No stories yet';

  @override
  String get changeNotSavedText =>
      'Couldn\'t save your change. Please try again.';

  @override
  String get inviteIntroText =>
      'Invite your friends to have a more interesting time together and get a reward for it.';

  @override
  String get inviteRewardRuleText =>
      'For every 5 people you invite, you will receive 1 month of a tick in your profile to test a premium subscription.';

  @override
  String get inviteYourLinkText => 'Your link to invite friends';

  @override
  String get inviteRegisteredText => 'Registered people by your link';

  @override
  String get invitePlusOneMonthText => '+1 month';

  @override
  String get inviteProgressTitle => 'Your progress';

  @override
  String get inviteFriendsUnit => 'friends';

  @override
  String inviteMonthsText(num count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString months',
      one: '1 month',
    );
    return '$_temp0';
  }

  @override
  String inviteDaysLeftText(num count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString days left',
      one: '1 day left',
    );
    return '$_temp0';
  }

  @override
  String get inviteNeedPostText =>
      'Add at least one post with a location — until then the checkmark stays hidden.';

  @override
  String get inviteTierExplainText =>
      'Based on the number of cities visited, locations added and posts, you will receive one of these checkmarks. By adding new posts to your profile this checkmark will be improved according to this sequence.';

  @override
  String get inviteCopyText => 'Copy';

  @override
  String get inviteNoDataText => '—';

  @override
  String get visitedTitle => 'Where have you been?';

  @override
  String get visitedSubtitle =>
      'Mark the regions you\'ve visited — your travel map starts filled in.';

  @override
  String get visitedSearchHint => 'Search a region or country';

  @override
  String get visitedNearbyTitle => 'Your country';

  @override
  String get visitedContinueText => 'Continue';

  @override
  String get visitedRevealTitle => 'Your map';

  @override
  String visitedRevealRegions(int count) {
    return '$count regions';
  }

  @override
  String get visitedRevealHint =>
      'Post from a new place to raise your checkmark.';

  @override
  String get visitedStartText => 'Start';

  @override
  String get visitedNothingFound => 'Nothing found';

  @override
  String get highlightNewText => 'New';

  @override
  String get highlightCreateTitle => 'New highlight';

  @override
  String get highlightNameHint => 'Highlight name';

  @override
  String get highlightPickStories => 'Pick stories';

  @override
  String get highlightNoStories => 'You have no stories yet';

  @override
  String get highlightSave => 'Save';

  @override
  String get highlightDeleteTitle => 'Delete highlight?';

  @override
  String get locationTabPosts => 'Posts';

  @override
  String get locationTabStories => 'Stories';

  @override
  String get locationAddText => 'Add +';

  @override
  String get locationNoStoriesText => 'No stories pinned here yet';

  @override
  String get locationPickFromArchiveTitle => 'Pin a story here';

  @override
  String get locationArchiveEmptyText => 'Nothing in your archive yet';

  @override
  String get locationStoryPinnedText => 'Pinned to this place';

  @override
  String get locationUnpinStoryText => 'Remove from this place';

  @override
  String get settingsText => 'Settings';

  @override
  String get savedText => 'Saved';

  @override
  String get archiveText => 'Archive';

  @override
  String get securityText => 'Security';

  @override
  String get privacyText => 'Privacy';

  @override
  String get blockedUsersText => 'Blocked users';

  @override
  String get deleteAccountText => 'Delete account';

  @override
  String get confirmPasswordText => 'Confirm password';

  @override
  String get accountPasswordText => 'Account password';

  @override
  String get couldNotIdentifyAccountText => 'Could not identify your account.';

  @override
  String deleteFailedText(String error) {
    return 'Delete failed: $error';
  }

  @override
  String get couldNotLoadText => 'Couldn\'t load';

  @override
  String get discardPhotoTitleText => 'Discard photo?';

  @override
  String get discardPhotoText => 'Discard';

  @override
  String photoLimitText(int count) {
    return 'You can pick up to $count photos';
  }

  @override
  String get retryText => 'Retry';

  @override
  String get couldNotLoadMorePostsText => 'Couldn\'t load more posts';

  @override
  String get messageNotSentText => 'Message not sent';

  @override
  String get messageStillSendingText =>
      'Still sending — it will go out when the connection is back.';

  @override
  String get typingText => 'typing…';

  @override
  String get failedToOpenUrlText => 'Failed to open the url.';

  @override
  String get chatsTypeTabText => 'Type';

  @override
  String get chatsTabText => 'Chats';

  @override
  String get linkText => 'Link';

  @override
  String get failedToCreatePostText => 'Failed to create post!';

  @override
  String get descriptionText => 'Description';

  @override
  String get writeDescriptionHintText => 'Write a description...';

  @override
  String get addInformationText => 'Add information';

  @override
  String get acceptText => 'Accept';

  @override
  String get declineText => 'Decline';

  @override
  String get unblockedText => 'Unblocked';

  @override
  String get blockedText => 'Blocked';

  @override
  String get unblockText => 'Unblock';

  @override
  String get nameOfLocationText => 'Name of location';

  @override
  String get removeFromSavedText => 'Remove from saved';

  @override
  String get blueBadgeText => 'Blue check';

  @override
  String get darkBlueBadgeText => 'Dark blue check';

  @override
  String get purpleBadgeText => 'Purple check';

  @override
  String get pinkBadgeText => 'Pink check';

  @override
  String get redBadgeText => 'Red check';

  @override
  String get couldNotReachServerText =>
      'Could not reach the server. Check your connection and try again.';

  @override
  String get emailAlreadyExistsText => 'User with this email already exists.';

  @override
  String get usernameOrEmailText => 'Username or email';

  @override
  String get codeText => 'Code';

  @override
  String get sendCodeAgainText => 'Send the code again';

  @override
  String get backToLoginText => 'Back to login';

  @override
  String get incorrectCredentialsText => 'Wrong username, email or password.';

  @override
  String get postArchivedText => 'Post archived';

  @override
  String get storiesText => 'Stories';

  @override
  String get successfullyCreatedPostText => 'Successfully created post!';

  @override
  String get loggedOutSuccessfullyText => 'Logged out successfully';

  @override
  String get logOutFailedText => 'Log out failed';

  @override
  String get featureNotAvailableText => 'Feature is not available!';

  @override
  String get linkCopiedText => 'Link copied!';

  @override
  String get successfullySharedPostText => 'Successfully shared post!';

  @override
  String get failedToSharePostText => 'Failed to share post.';

  @override
  String get successfullySharedStoryText => 'Successfully shared story!';

  @override
  String get failedToShareStoryText => 'Failed to share story.';

  @override
  String get copyLinkText => 'Copy link';

  @override
  String get successfullyPinnedText => 'Successfully pinned!';

  @override
  String get highlightNameText => 'Highlight name';

  @override
  String get addLocationText => 'Add location';

  @override
  String get newHighlightText => 'New highlight';

  @override
  String get tryAgainLaterText => 'Try again later.';

  @override
  String get internetConnectionErrorText => 'Internet connection error!';

  @override
  String get checkInternetConnectionText =>
      'Check your internet connection and try again.';

  @override
  String get tryAnotherEmailText => 'Try another email address.';

  @override
  String get featureNotAvailableDescriptionText =>
      'We are trying our best to implement it as fast as possible.';

  @override
  String get linkNoPreviewText =>
      'The page doesn\'t contain any title, description or url.';

  @override
  String get noOneToMessageText => 'No one new to message';

  @override
  String get noMessagesYetText => 'No messages yet';

  @override
  String get sayHiText => 'Say hi 👋';

  @override
  String get notificationsText => 'Notifications';

  @override
  String get noNotificationsText => 'No notifications yet';

  @override
  String get noSavedProfilesText => 'No saved profiles yet';

  @override
  String get savedProfilesHintText => 'Open a profile, tap ⋮ and choose Save.';

  @override
  String get nothingSavedText => 'Nothing saved yet';

  @override
  String get savedPostsHintText =>
      'Tap the bookmark on any post to save it here.';

  @override
  String get privateAccountText => 'Private account';

  @override
  String get privateAccountDescriptionText =>
      'Only your followers can see your posts, stories and travel map.';

  @override
  String get comingSoonText => 'Coming soon';

  @override
  String get noBlockedUsersText => 'No blocked users';

  @override
  String get blockedUsersHintText => 'People you block will show up here.';

  @override
  String get inviteFriendText => 'Invite friend';

  @override
  String get resetPasswordText => 'Reset password';

  @override
  String get forgotPasswordSubtitleText =>
      'Enter your username or email and we will send you a code.';

  @override
  String emailedCodeText(int count) {
    return 'We emailed a $count-digit code. Enter it below and choose a new password.';
  }

  @override
  String get passwordChangedText => 'Password changed';

  @override
  String get passwordChangedDescriptionText =>
      'You can sign in with your new password now.';

  @override
  String get unblockConfirmationText =>
      'They will be able to find your profile and message you again.';

  @override
  String get blockConfirmationText =>
      'They won\'t be able to find your profile or message you, and you\'ll both stop following each other.';

  @override
  String get addLocationAndNameText => 'Add a location and name it';

  @override
  String get noLikesYetText => 'No likes yet';

  @override
  String get deleteAccountWarningText =>
      'This permanently deletes your account and everything in it — posts, stories, messages and profile. This cannot be undone.';

  @override
  String get passwordManagedText => 'Your password is kept secure';

  @override
  String get passwordSecurityDescriptionText =>
      'Your password is stored securely and never shown in plain text.\n\nTo change it, use \"Forgot password?\" on the sign-in screen.';

  @override
  String get errorCompressingVideoText => 'Error compressing video';

  @override
  String get noArchivedStoriesText => 'No archived stories';

  @override
  String get archiveHintText =>
      'Stories move here once their 24 hours are up. Only you can see them.';

  @override
  String get pinStoryText => 'Pin story';

  @override
  String get saveText => 'Save';

  @override
  String get unsaveText => 'Unsave';

  @override
  String get subscribesText => 'Subscribes';

  @override
  String get copyProfileLinkText => 'Copy profile link';

  @override
  String get removedFromSavedText => 'Removed from saved';

  @override
  String removeFromSavedConfirmText(String username) {
    return 'Remove @$username from your saved profiles?';
  }

  @override
  String unblockUserTitleText(String username) {
    return 'Unblock @$username?';
  }

  @override
  String blockUserTitleText(String username) {
    return 'Block @$username?';
  }

  @override
  String youBlockedUserText(String username) {
    return 'You blocked @$username';
  }

  @override
  String get youBlockedUserHintText =>
      'Unblock them to see their profile, follow and message them.';

  @override
  String get unblockAuthorText => 'Unblock author';

  @override
  String lastSeenMinutesText(int count) {
    return 'last seen ${count}m ago';
  }

  @override
  String lastSeenHoursText(int count) {
    return 'last seen ${count}h ago';
  }

  @override
  String lastSeenDaysText(int count) {
    return 'last seen ${count}d ago';
  }

  @override
  String get lastSeenAWhileText => 'last seen a while ago';

  @override
  String get blockedThisUserText =>
      'You\'ve blocked this user. Unblock to send a message.';

  @override
  String get cantMessageUserText =>
      'You can\'t message this user because they\'ve blocked you.';

  @override
  String get tooManyNewChatsText =>
      'Too many new chats in a short time. Try again later.';

  @override
  String get chatSharedPostText => 'Post';

  @override
  String get chatSharedStoryText => 'Story';

  @override
  String get yesterdayText => 'Yesterday';

  @override
  String get openPostText => 'Open post';

  @override
  String get storyUnavailableText => 'Story unavailable';

  @override
  String get couldNotOpenChatText => 'Couldn\'t open the chat';

  @override
  String get couldNotDeleteChatText => 'Couldn\'t delete the chat';

  @override
  String locationsCountText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count locations',
      one: '1 location',
    );
    return '$_temp0';
  }

  @override
  String get notifLikedText => 'Liked your post.';

  @override
  String get notifCommentedText => 'Left a comment on your post.';

  @override
  String notifCommentedContentText(String text) {
    return 'Left a comment on your post: $text.';
  }

  @override
  String get notifFollowedText => 'Followed to your profile.';

  @override
  String get notifFollowRequestText => 'Wants to follow your profile.';

  @override
  String get notifRepliedText => 'Replied to your comment.';

  @override
  String notifRepliedContentText(String text) {
    return 'Replied to your comment: $text.';
  }

  @override
  String get notifFollowAcceptedText => 'Accepted your follow request.';

  @override
  String get notifCommentLikedText => 'Liked your comment.';

  @override
  String get notificationsOffTitleText => 'Turn on notifications';

  @override
  String get notificationsOffText =>
      'Allow them in Settings to hear about likes, comments and messages.';

  @override
  String notifLikedOthersText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'And $count others liked your post.',
      one: 'And 1 other person liked your post.',
    );
    return '$_temp0';
  }

  @override
  String get nowText => 'now';

  @override
  String get locationText => 'Location';

  @override
  String get profileText => 'Profile';

  @override
  String get unpinStoryText => 'Unpin story';

  @override
  String get noStoriesHereText => 'No stories here';

  @override
  String get noPostsHereText => 'No posts here';

  @override
  String get requestedText => 'Requested';

  @override
  String get unknownText => 'Unknown';

  @override
  String get usernameValidationText =>
      'Username must be 6–16 characters: lower-case letters, numbers, periods and underscores only.';

  @override
  String get selectCountryText => 'Select a country';

  @override
  String get searchCountryText => 'Search country...';

  @override
  String get searchRegionText => 'Search region...';

  @override
  String get nameLocationErrorText => 'Name this location to continue';

  @override
  String get moveOntoLandText => 'Move the pin onto land';

  @override
  String get networkProblemText =>
      'Network problem — check your connection and try again.';

  @override
  String get postedText => 'Posted';

  @override
  String get postingText => 'Posting…';

  @override
  String get cameraUnavailableText => 'Camera unavailable';

  @override
  String get updateRequiredTitle => 'Update required';

  @override
  String get updateRequiredDescription =>
      'This version of Treepnet is no longer supported. Update the app to keep using it.';

  @override
  String get updateAvailableTitle => 'New version available';

  @override
  String get updateAvailableDescription =>
      'Update Treepnet to get the latest fixes and features.';

  @override
  String get updateText => 'Update';

  @override
  String get laterText => 'Later';

  @override
  String get postNotPublishedText => 'Couldn\'t post';

  @override
  String get storyPostingText => 'Posting story…';

  @override
  String get storyPostedText => 'Story posted';

  @override
  String get storyNotPublishedText => 'Story not posted';

  @override
  String get waitingForNetworkText => 'Waiting for network…';

  @override
  String get chatsLoadFailedText => 'Couldn\'t load chats';

  @override
  String get chatPhotoPreviewText => 'Photo';

  @override
  String get chatVideoPreviewText => 'Video';

  @override
  String get chatVoicePreviewText => 'Voice message';

  @override
  String get chatFilePreviewText => 'File';

  @override
  String get chatMessageDeletedPreviewText => 'Message deleted';

  @override
  String get authCodeExpiredText => 'This code has expired. Send a new one.';

  @override
  String get authCodeAttemptsText => 'Too many attempts. Send a new code.';

  @override
  String get emailSendFailedText =>
      'Couldn\'t send the email. Please try again in a few minutes.';

  @override
  String get enterUsernameOrEmailText => 'Enter your username or email.';

  @override
  String enterCodeText(int length) {
    return 'Enter the $length-digit code.';
  }

  @override
  String resendCodeInText(String time) {
    return 'Send again in $time';
  }

  @override
  String get deleteAccountFailedText =>
      'Couldn\'t delete the account. Try again.';

  @override
  String logOutUnsavedChangesText(int count) {
    return 'Unsaved changes: $count. They haven\'t reached the server yet and will be lost if you log out now.';
  }

  @override
  String logOutPublishingText(int count) {
    return 'Posts and stories still publishing: $count. They will finish the next time you log in to this account on this phone.';
  }

  @override
  String get logOutAnywayText => 'Log out anyway';

  @override
  String get avatarUpdateFailedText => 'Couldn\'t update the photo. Try again.';

  @override
  String get signInIdInvalidText => 'Enter your username or email.';

  @override
  String get newPostsText => 'New posts';

  @override
  String get storyNotReadyText => 'Couldn\'t prepare the story. Try again.';

  @override
  String get storyLoadFailedText => 'Couldn\'t load the story';

  @override
  String get placeRegionUnknownText =>
      'Couldn\'t tell which region this place is in.';

  @override
  String sharedToSomeText(int sent, int total) {
    return 'Sent to $sent of $total';
  }

  @override
  String get searchNothingFoundText => 'Nothing found';

  @override
  String get cameraAccessDeniedText =>
      'Allow camera access in Settings to take a story.';

  @override
  String get openSettingsText => 'Open Settings';

  @override
  String get noNotificationsHintText =>
      'Likes, comments and new followers will show up here.';

  @override
  String get notificationChannelDescriptionText =>
      'Likes, comments, follows and messages';

  @override
  String countriesCountText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count countries',
      one: '1 country',
    );
    return '$_temp0';
  }

  @override
  String regionsCountText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count regions',
      one: '1 region',
    );
    return '$_temp0';
  }

  @override
  String get continueWithGoogleText => 'Continue with Google';

  @override
  String get continueWithAppleText => 'Continue with Apple';

  @override
  String get chooseUsernameTitleText => 'Choose a username';

  @override
  String get chooseUsernameSubtitleText =>
      'This is how people will find you on Treepnet. You can change it later.';

  @override
  String get socialSignInFailedText => 'Couldn\'t sign in. Please try again.';

  @override
  String get socialSignInUnavailableText =>
      'This sign-in isn\'t available yet.';

  @override
  String get socialSignInNoEmailText =>
      'Your Google or Apple account has no confirmed email.';

  @override
  String get socialSignInExpiredText =>
      'That took too long. Please sign in again.';

  @override
  String get socialSignInWrongAccountText =>
      'That\'s a different account. Choose the one you use for Treepnet.';

  @override
  String get trendsMapsTabText => 'Maps';

  @override
  String get feedModeNewText => 'New feed';

  @override
  String get feedModeClassicText => 'Feed';

  @override
  String get comeBackReminderChannelName => 'Reminders';

  @override
  String get comeBackReminderChannelDescription =>
      'A reminder when you haven\'t opened the app for a few days';

  @override
  String get comeBackReminderTitle1 => 'The world is waiting 🌍';

  @override
  String get comeBackReminderBody1 =>
      'See where your friends have been and add your own trips to the map.';

  @override
  String get comeBackReminderTitle2 => 'Your globe misses you';

  @override
  String get comeBackReminderBody2 =>
      'Come back: new places and new memories are waiting here.';

  @override
  String get comeBackReminderTitle3 => 'Haven\'t seen you in a while 👋';

  @override
  String get comeBackReminderBody3 =>
      'People you follow are sharing new trips. Take a look!';

  @override
  String get wishlistText => 'Wishlist';

  @override
  String get addToWishlistText => 'Add to wishlist';

  @override
  String get removeFromWishlistText => 'Remove from wishlist';

  @override
  String get noWishlistsYetText => 'No one has added it yet';

  @override
  String get wishPostingText => 'Adding to your wishlist…';

  @override
  String get wishPostedText => 'Added to your wishlist';

  @override
  String get wishNotPublishedText => 'Not added to your wishlist';

  @override
  String wishlistsCountText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count wishlists',
      one: '1 wishlist',
    );
    return '$_temp0';
  }

  @override
  String wishlistsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Wishlists',
      one: 'Wishlist',
    );
    return '$_temp0';
  }
}
