import 'app_strings.dart';

/// English (the default language)
class StringsEn extends AppStrings {
  const StringsEn();

  @override
  String get nativeName => 'English';

  /// "1 day" but "3 days"
  static String _count(int n, String word) => n == 1 ? '1 $word' : '$n ${word}s';

  // --------------- Language ---------------
  @override
  String get localeName => 'en';
  @override
  String get listSeparator => ', ';
  @override
  String get language => 'Language';

  // --------------- Shared words ---------------
  @override
  String get cancel => 'Cancel';
  @override
  String get save => 'Save';
  @override
  String get edit => 'Edit';
  @override
  String get ok => 'OK';
  @override
  String get you => 'You';
  @override
  String get group => 'Group';
  @override
  String get chat => 'Chat';
  @override
  String get file => 'File';
  @override
  String get message => 'Message';
  @override
  String get sharedNote => 'Shared note';
  @override
  String get timeCapsule => 'Time capsule';
  @override
  String get geoMessage => 'Message at a place';
  @override
  String get replyLater => 'Reply later';
  @override
  String get newGroup => 'New group';
  @override
  String get newChat => 'New chat';
  @override
  String get settings => 'Settings';
  @override
  String get tryAgain => 'Try again';
  @override
  String somethingWentWrong(Object error) => 'Something went wrong: $error';
  @override
  String connectionProblem(Object error) => 'Connection problem\n$error';
  @override
  String get defaultAbout => 'Available on Chat Them';

  // --------------- Dates and times ---------------
  @override
  String get today => 'Today';
  @override
  String get yesterday => 'Yesterday';
  @override
  String get tomorrow => 'Tomorrow';
  @override
  String get lastSeenJustNow => 'Last seen just now';
  @override
  String lastSeenMinutes(int minutes) => 'Last seen ${_count(minutes, 'minute')} ago';
  @override
  String lastSeenToday(String time) => 'Last seen today at $time';
  @override
  String lastSeenYesterday(String time) => 'Last seen yesterday at $time';
  @override
  String lastSeenOn(String day) => 'Last seen $day';
  @override
  String daysAndHours(int days, int hours) => '${_count(days, 'day')} ${_count(hours, 'hour')}';

  // --------------- Sign in and sign up ---------------
  @override
  String get tagline => 'Real-time chat, encrypted end to end 🔒';
  @override
  String get yourName => 'Your name';
  @override
  String get enterYourName => 'Enter your name';
  @override
  String get usernameLabel => 'Username';
  @override
  String get usernameRule => '3 to 24 characters: lowercase letters, digits and _';
  @override
  String get usernameTaken => 'This username is taken, try another one';
  @override
  String get email => 'Email';
  @override
  String get invalidEmail => 'This email is not valid';
  @override
  String get password => 'Password';
  @override
  String get passwordRule => 'At least 8 characters';
  @override
  String get createAccount => 'Create account';
  @override
  String get signIn => 'Sign in';
  @override
  String get haveAccount => 'Already have an account? Sign in';
  @override
  String get noAccount => 'New here? Create an account';
  @override
  String get demoHint => 'Or try it right away with a demo account (open one on each device and chat between them)';
  @override
  String get tryAsAdam => 'Try as Adam';
  @override
  String get tryAsSara => 'Try as Sara';
  @override
  String get confirmationSent => 'We sent you a confirmation email. Confirm it, then sign in 📩';
  @override
  String get wrongCredentials => 'Wrong email or password';
  @override
  String get alreadyRegistered => 'This email already has an account';
  @override
  String get emailNotConfirmed => 'Confirm your email first';

  // --------------- Chat list and starting chats ---------------
  @override
  String get searchChats => 'Search chats';
  @override
  String get cannotLoadChats => "Couldn't load your chats";
  @override
  String get noChatsYet => 'No chats yet';
  @override
  String get noChatsHint => 'Tap the button below to start your first chat';
  @override
  String get startChatting => 'Say hello 👋';
  @override
  String get searchPeople => 'Type a name or username';
  @override
  String get findFriends => 'Find your friends by username';
  @override
  String get groupName => 'Group name';
  @override
  String get addMembers => 'Add members';
  @override
  String get groupNeedsNameAndMember => 'Enter a group name and pick at least one member';
  @override
  String createGroup(int members) => 'Create group ($members)';

  // --------------- Message previews ---------------
  @override
  String get messageDeleted => '🚫 This message was deleted';
  @override
  String get encryptedMessage => '🔒 Encrypted message';
  @override
  String get photo => 'Photo';
  @override
  String get voiceMessage => 'Voice message';
  @override
  String get geoLockedMessage => 'Locked at a place';

  // --------------- Chat screen ---------------
  @override
  String get typing => 'typing...';
  @override
  String typingNames(String names) => '$names typing...';
  @override
  String get onlineNow => 'Online';
  @override
  String get emptyChatTitle => 'Messages here are end-to-end encrypted 🔒';
  @override
  String get emptyChatHint => 'Nobody else can read them, not even the server';
  @override
  String get cannotDecrypt => "🔒 This message can't be decrypted on this device";
  @override
  String get fileTooLarge => 'The file is larger than 50 MB';
  @override
  String savedTo(String path) => 'Saved to: $path';
  @override
  String get resend => 'Send again';
  @override
  String get reply => 'Reply';
  @override
  String get copy => 'Copy';
  @override
  String get copied => 'Copied';
  @override
  String get whoRead => 'Who read it?';
  @override
  String get deleteForEveryone => 'Delete for everyone';
  @override
  String readBy(int count) => 'Read by ($count)';
  @override
  String deliveredTo(int count) => 'Delivered only ($count)';
  @override
  String willRemindYou(String when) => "We'll remind you: $when ⏰";
  @override
  String get liveTyping => 'Live typing preview';
  @override
  String get liveTypingOn => 'Live typing preview is on 👀 It starts once the other person turns it on too';
  @override
  String get liveTypingOff => 'Live typing preview is off';
  @override
  String typingNow(String name) => '👀 $name is typing now:';

  // --------------- Message composer ---------------
  @override
  String get writeMessage => 'Message';
  @override
  String replyTo(String name) => 'Reply to $name';
  @override
  String get yourself => 'yourself';
  @override
  String get attachments => 'Attachments';
  @override
  String get camera => 'Camera';
  @override
  String get microphoneNeeded => 'Microphone permission is needed';

  // --------------- Message at a place ---------------
  @override
  String get geoExplain => "It arrives locked, and only opens once they reach this place.";
  @override
  String get placeName => 'Place name (e.g. Work)';
  @override
  String get pasteLocation => 'Paste a Google Maps link or coordinates';
  @override
  String get myLocation => 'My current location';
  @override
  String get noCoordinates => 'No coordinates found in what you typed';
  @override
  String cannotGetLocation(Object error) => "Couldn't get your location: $error";
  @override
  String allowedDistance(int meters) => 'Allowed distance: $meters m';
  @override
  String metersShort(Object meters) => '$meters m';
  @override
  String get sendLocked => 'Send it locked';
  @override
  String get turnOnGps => 'Turn on GPS first';
  @override
  String get locationNeeded => 'Location permission is needed to open this message';
  @override
  String get opensThereForThem => 'It opens for them when they reach the place';
  @override
  String get opensWhenYouArrive => 'Opens when you reach the place';
  @override
  String get iArrived => "I'm here, open it";

  // --------------- Time capsule ---------------
  @override
  String get capsuleExplain =>
      'It arrives now, locked with a countdown, and opens only on its date, even if they change the phone clock.';
  @override
  String get messageToFuture => 'Write a message to the future...';
  @override
  String get inOneHour => 'In an hour';
  @override
  String get inOneWeek => 'In a week';
  @override
  String get inOneYear => 'In a year';
  @override
  String get change => 'Change';
  @override
  String get lockAndSend => 'Lock and send';
  @override
  String get opensInTimeForThem => 'It opens for them on its date';
  @override
  String get timeReached => "It's time! 🎉";
  @override
  String timeLeft(String countdown) => '$countdown left';
  @override
  String get open => 'Open';

  // --------------- Why a locked message did not open ---------------
  @override
  String get unlockTooEarly => "It's not time yet ⏳";
  @override
  String get unlockNeedsLocation => 'Your location is needed to open it';
  @override
  String unlockTooFar(Object meters) => 'You are still $meters m away from the place 📍';
  @override
  String get unlockFailed => "This message can't be opened right now";

  // --------------- Shared note ---------------
  @override
  String get noteTitleHint => 'Title (e.g. Groceries)';
  @override
  String get create => 'Create';
  @override
  String get noteExplain => 'A live note that everyone can edit at the same time';
  @override
  String get openNote => 'Open the note';
  @override
  String get noteKeyMissing => "This note can't be decrypted on this device";
  @override
  String notSent(Object error) => 'Not sent: $error';
  @override
  String noteStatus(int done, int total) => '$done of $total done · Live 🔴 · Encrypted 🔒';
  @override
  String get addFirstItem => 'Add the first item below 👇';
  @override
  String get newItem => 'New item...';

  // --------------- Reply later ---------------
  @override
  String get remindMeWhen => '⏰ When should we remind you to reply?';
  @override
  String get tonightAt9 => 'Tonight at 9:00';
  @override
  String get tomorrowAt9 => 'Tomorrow morning at 9:00';
  @override
  String get inThreeDays => 'In 3 days';
  @override
  String get noReminders => 'No messages waiting for you 🎉';
  @override
  String get noRemindersHint => 'Long press any message and choose "Reply later"';
  @override
  String get didYouReply => 'Did you reply?';
  @override
  String get notYet => 'Not yet';
  @override
  String get yesDone => 'Yes, done';

  // --------------- Tone check ---------------
  @override
  String get waitASecond => '🤔 Wait a second';
  @override
  String toneWarning(Object reason) => 'This message may sound harsher than you mean.\n$reason';
  @override
  String get calmerWording => 'Calmer wording:';
  @override
  String get sendCalmer => 'Send the calmer wording';
  @override
  String get sendAsIs => 'Send it as it is';
  @override
  String get editMyself => "I'll edit it myself";

  // --------------- Chat and group info ---------------
  @override
  String get groupInfo => 'Group info';
  @override
  String get chatInfo => 'Chat info';
  @override
  String memberCount(int count) => _count(count, 'member');
  @override
  String get muted => 'Notifications are muted';
  @override
  String get mute => 'Mute notifications';
  @override
  String get eightHours => '8 hours';
  @override
  String get oneWeek => 'A week';
  @override
  String get always => 'Always';
  @override
  String get unmute => 'Unmute';
  @override
  String get safetyNumber => 'Safety number (encryption)';
  @override
  String get safetyNumberHint => 'Compare this number on both phones to make sure nobody is in the middle';
  @override
  String get safetyNumberTitle => '🔐 Safety number';
  @override
  String get members => 'Members';
  @override
  String get owner => 'Owner';
  @override
  String get admin => 'Admin';
  @override
  String get removeAdmin => 'Remove as admin';
  @override
  String get makeAdmin => 'Make admin';
  @override
  String get removeFromGroup => 'Remove from the group';
  @override
  String get leaveGroup => 'Leave the group';
  @override
  String get encryptedFooter => '🔒 Messages and media are end-to-end encrypted';
  @override
  String get addMember => 'Add a member';
  @override
  String get username => 'Username';

  // --------------- Settings ---------------
  @override
  String get name => 'Name';
  @override
  String get about => 'About';
  @override
  String get demoProfileFixed => 'Demo accounts keep their name and photo. Create your own account to change yours';
  @override
  String get showOnline => 'Show "Online" and "Last seen"';
  @override
  String get showOnlineHint => "If you turn this off, nobody sees when you're online";
  @override
  String get toneCheck => 'Tone check before sending';
  @override
  String get toneCheckHint => 'Warns you if a message may sound angry and suggests a calmer wording';
  @override
  String get encryption => 'Encryption';
  @override
  String get encryptionHint => 'All messages, photos and voice notes are end-to-end encrypted (X25519 + AES-256-GCM). '
      'The private key is kept only in the secure storage of your phone.';
  @override
  String get signOut => 'Sign out';

  // --------------- Safety and account ---------------
  @override
  String get block => 'Block';
  @override
  String get unblock => 'Unblock';
  @override
  String get blockHint =>
      'They can no longer message you, and their group messages are hidden from you. They are not told.';
  @override
  String get blocked => 'Blocked';
  @override
  String get blockedPeople => 'Blocked people';
  @override
  String get noBlockedPeople => "You haven't blocked anyone";
  @override
  String get chatBlockedByMe => 'You blocked this person. Unblock them to write again.';
  @override
  String get demoCannotBlock =>
      'Demo accounts are shared by everyone, so they cannot block people. Create your own account to try it';
  @override
  String get report => 'Report';
  @override
  String get reportMessage => 'Report this message';
  @override
  String get reportWhy => 'What is wrong?';
  @override
  String get reportSpam => 'Spam or scam';
  @override
  String get reportAbuse => 'Harassment or hate';
  @override
  String get reportIllegal => 'Illegal or violent content';
  @override
  String get reportOther => 'Something else';
  @override
  String get reportSharesText => 'A copy of this message is sent with the report, so our team can read it.';
  @override
  String get reportSent => 'Thanks, we got your report and will review it';
  @override
  String get deleteAccount => 'Delete my account';
  @override
  String get deleteAccountWarning =>
      'Your profile, messages, photos and chats are deleted for good, for the people you talked to as well. This cannot be undone.';
  @override
  String get deleteForGood => 'Delete for good';
  @override
  String get demoCannotDelete => 'Demo accounts cannot be deleted. Create your own account to try it';
  @override
  String get privacyPolicy => 'Privacy and terms';
  @override
  String get agreeToTerms =>
      'By creating an account you agree to the privacy policy and terms. Abusive content is not allowed.';
}
