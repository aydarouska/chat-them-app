import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'strings_ar.dart';
import 'strings_en.dart';

/// =====================================================================
/// Every text the user sees, in one place.
/// Each language is a class that implements this one, so if a text is added here
/// and forgotten in a language, the app does not compile.
///
/// To add a language: create strings_xx.dart, then add it to [AppStrings.supported].
/// =====================================================================
abstract class AppStrings {
  const AppStrings();

  /// Supported languages; the first one is the default
  static const List<AppStrings> supported = [StringsEn(), StringsAr()];

  static AppStrings get fallback => supported.first;

  /// The texts for a language code, or the default language if it is not supported
  static AppStrings forCode(String? code) => supported.firstWhere((s) => s.localeName == code, orElse: () => fallback);

  static AppStrings of(BuildContext context) => Localizations.of<AppStrings>(context, AppStrings) ?? fallback;

  static const LocalizationsDelegate<AppStrings> delegate = _AppStringsDelegate();

  /// The language's own name, shown in the language switch ("English" / "العربية")
  String get nativeName;

  // --------------- Language ---------------
  String get localeName;
  String get listSeparator;
  String get language;

  // --------------- Shared words ---------------
  String get cancel;
  String get save;
  String get edit;
  String get ok;
  String get you;
  String get group;
  String get chat;
  String get file;
  String get message;
  String get sharedNote;
  String get timeCapsule;
  String get geoMessage;
  String get replyLater;
  String get newGroup;
  String get newChat;
  String get settings;
  String get tryAgain;
  String somethingWentWrong(Object error);
  String connectionProblem(Object error);
  String get defaultAbout;

  // --------------- Dates and times ---------------
  String get today;
  String get yesterday;
  String get tomorrow;
  String get lastSeenJustNow;
  String lastSeenMinutes(int minutes);
  String lastSeenToday(String time);
  String lastSeenYesterday(String time);
  String lastSeenOn(String day);
  String daysAndHours(int days, int hours);

  // --------------- Sign in and sign up ---------------
  String get tagline;
  String get yourName;
  String get enterYourName;
  String get usernameLabel;
  String get usernameRule;
  String get usernameTaken;
  String get email;
  String get invalidEmail;
  String get password;
  String get passwordRule;
  String get createAccount;
  String get signIn;
  String get haveAccount;
  String get noAccount;
  String get demoHint;
  String get tryAsAdam;
  String get tryAsSara;
  String get confirmationSent;
  String get wrongCredentials;
  String get alreadyRegistered;
  String get emailNotConfirmed;

  // --------------- Chat list and starting chats ---------------
  String get searchChats;
  String get cannotLoadChats;
  String get noChatsYet;
  String get noChatsHint;
  String get startChatting;
  String get searchPeople;
  String get findFriends;
  String get groupName;
  String get addMembers;
  String get groupNeedsNameAndMember;
  String createGroup(int members);

  // --------------- Message previews ---------------
  String get messageDeleted;
  String get encryptedMessage;
  String get photo;
  String get voiceMessage;
  String get geoLockedMessage;

  // --------------- Chat screen ---------------
  String get typing;
  String typingNames(String names);
  String get onlineNow;
  String get emptyChatTitle;
  String get emptyChatHint;
  String get cannotDecrypt;
  String get fileTooLarge;
  String savedTo(String path);
  String get resend;
  String get reply;
  String get copy;
  String get copied;
  String get whoRead;
  String get deleteForEveryone;
  String readBy(int count);
  String deliveredTo(int count);
  String willRemindYou(String when);
  String get liveTyping;
  String get liveTypingOn;
  String get liveTypingOff;
  String typingNow(String name);

  // --------------- Message composer ---------------
  String get writeMessage;
  String replyTo(String name);
  String get yourself;
  String get attachments;
  String get camera;
  String get microphoneNeeded;

  // --------------- Message at a place ---------------
  String get geoExplain;
  String get placeName;
  String get pasteLocation;
  String get myLocation;
  String get noCoordinates;
  String cannotGetLocation(Object error);
  String allowedDistance(int meters);
  String metersShort(Object meters);
  String get sendLocked;
  String get turnOnGps;
  String get locationNeeded;
  String get opensThereForThem;
  String get opensWhenYouArrive;
  String get iArrived;

  // --------------- Time capsule ---------------
  String get capsuleExplain;
  String get messageToFuture;
  String get inOneHour;
  String get inOneWeek;
  String get inOneYear;
  String get change;
  String get lockAndSend;
  String get opensInTimeForThem;
  String get timeReached;
  String timeLeft(String countdown);
  String get open;

  // --------------- Why a locked message did not open ---------------
  String get unlockTooEarly;
  String get unlockNeedsLocation;
  String unlockTooFar(Object meters);
  String get unlockFailed;

  // --------------- Shared note ---------------
  String get noteTitleHint;
  String get create;
  String get noteExplain;
  String get openNote;
  String get noteKeyMissing;
  String notSent(Object error);
  String noteStatus(int done, int total);
  String get addFirstItem;
  String get newItem;

  // --------------- Reply later ---------------
  String get remindMeWhen;
  String get tonightAt9;
  String get tomorrowAt9;
  String get inThreeDays;
  String get noReminders;
  String get noRemindersHint;
  String get didYouReply;
  String get notYet;
  String get yesDone;

  // --------------- Tone check ---------------
  String get waitASecond;
  String toneWarning(Object reason);
  String get calmerWording;
  String get sendCalmer;
  String get sendAsIs;
  String get editMyself;

  // --------------- Chat and group info ---------------
  String get groupInfo;
  String get chatInfo;
  String memberCount(int count);
  String get muted;
  String get mute;
  String get eightHours;
  String get oneWeek;
  String get always;
  String get unmute;
  String get safetyNumber;
  String get safetyNumberHint;
  String get safetyNumberTitle;
  String get members;
  String get owner;
  String get admin;
  String get removeAdmin;
  String get makeAdmin;
  String get removeFromGroup;
  String get leaveGroup;
  String get encryptedFooter;
  String get addMember;
  String get username;

  // --------------- Settings ---------------
  String get name;
  String get about;
  String get demoProfileFixed;
  String get showOnline;
  String get showOnlineHint;
  String get toneCheck;
  String get toneCheckHint;
  String get encryption;
  String get encryptionHint;
  String get signOut;

  // --------------- Safety and account ---------------
  String get block;
  String get unblock;
  String get blockHint;
  String get blocked;
  String get blockedPeople;
  String get noBlockedPeople;
  String get chatBlockedByMe;
  String get demoCannotBlock;
  String get report;
  String get reportMessage;
  String get reportWhy;
  String get reportSpam;
  String get reportAbuse;
  String get reportIllegal;
  String get reportOther;
  String get reportSharesText;
  String get reportSent;
  String get deleteAccount;
  String get deleteAccountWarning;
  String get deleteForGood;
  String get demoCannotDelete;
  String get privacyPolicy;
  String get agreeToTerms;
}

class _AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const _AppStringsDelegate();

  @override
  bool isSupported(Locale locale) => AppStrings.supported.any((s) => s.localeName == locale.languageCode);

  // The texts are already in memory, so there is nothing to wait for (no blank frame when switching)
  @override
  Future<AppStrings> load(Locale locale) => SynchronousFuture(AppStrings.forCode(locale.languageCode));

  @override
  bool shouldReload(_AppStringsDelegate old) => false;
}

/// Shortcut used by the screens: context.s.send
/// The screen rebuilds on its own when the language changes
extension AppStringsContext on BuildContext {
  AppStrings get s => AppStrings.of(this);
}
