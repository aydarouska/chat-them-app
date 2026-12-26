import 'app_strings.dart';

/// Egyptian Arabic
class StringsAr extends AppStrings {
  const StringsAr();

  @override
  String get nativeName => 'العربية';

  // --------------- Language ---------------
  @override
  String get localeName => 'ar';
  @override
  String get listSeparator => '، ';
  @override
  String get language => 'اللغة';

  // --------------- Shared words ---------------
  @override
  String get cancel => 'إلغاء';
  @override
  String get save => 'حفظ';
  @override
  String get edit => 'تعديل';
  @override
  String get ok => 'تمام';
  @override
  String get you => 'إنت';
  @override
  String get group => 'جروب';
  @override
  String get chat => 'محادثة';
  @override
  String get file => 'ملف';
  @override
  String get message => 'رسالة';
  @override
  String get sharedNote => 'ورقة مشتركة';
  @override
  String get timeCapsule => 'كبسولة زمنية';
  @override
  String get geoMessage => 'رسالة بمكان';
  @override
  String get replyLater => 'ارد بعدين';
  @override
  String get newGroup => 'جروب جديد';
  @override
  String get newChat => 'شات جديد';
  @override
  String get settings => 'الإعدادات';
  @override
  String get tryAgain => 'حاول تاني';
  @override
  String somethingWentWrong(Object error) => 'حصلت مشكلة: $error';
  @override
  String connectionProblem(Object error) => 'حصلت مشكلة في الاتصال\n$error';
  @override
  String get defaultAbout => 'متاح على Chat Them';

  // --------------- Dates and times ---------------
  @override
  String get today => 'النهارده';
  @override
  String get yesterday => 'امبارح';
  @override
  String get tomorrow => 'بكرة';
  @override
  String get lastSeenJustNow => 'آخر ظهور من لحظات';
  @override
  String lastSeenMinutes(int minutes) => 'آخر ظهور من $minutes دقيقة';
  @override
  String lastSeenToday(String time) => 'آخر ظهور النهارده $time';
  @override
  String lastSeenYesterday(String time) => 'آخر ظهور امبارح $time';
  @override
  String lastSeenOn(String day) => 'آخر ظهور $day';
  @override
  String daysAndHours(int days, int hours) => '$days يوم $hours ساعة';

  // --------------- Sign in and sign up ---------------
  @override
  String get tagline => 'شات لحظي متشفر من طرف لطرف 🔒';
  @override
  String get yourName => 'اسمك';
  @override
  String get enterYourName => 'اكتب اسمك';
  @override
  String get usernameLabel => 'اسم المستخدم (إنجليزي)';
  @override
  String get usernameRule => 'من 3 لـ 24 حرف: إنجليزي صغير وأرقام و _';
  @override
  String get usernameTaken => 'اسم المستخدم ده محجوز، جرب اسم تاني';
  @override
  String get email => 'الإيميل';
  @override
  String get invalidEmail => 'إيميل مش صحيح';
  @override
  String get password => 'الباسورد';
  @override
  String get passwordRule => '8 حروف على الأقل';
  @override
  String get createAccount => 'اعمل حساب';
  @override
  String get signIn => 'ادخل';
  @override
  String get haveAccount => 'عندك حساب؟ ادخل';
  @override
  String get noAccount => 'جديد هنا؟ اعمل حساب';
  @override
  String get demoHint => 'أو جرّب على طول بحساب تجريبي (افتح حساب في جهاز والتاني في جهاز تاني واتكلموا)';
  @override
  String get tryAsAdam => 'جرّب كـ آدم';
  @override
  String get tryAsSara => 'جرّب كـ سارة';
  @override
  String get confirmationSent => 'بعتنالك إيميل تأكيد — أكّد وبعدين ادخل 📩';
  @override
  String get wrongCredentials => 'الإيميل أو الباسورد غلط';
  @override
  String get alreadyRegistered => 'الإيميل ده عنده حساب بالفعل';
  @override
  String get emailNotConfirmed => 'أكّد الإيميل الأول';

  // --------------- Chat list and starting chats ---------------
  @override
  String get searchChats => 'دوّر في الشاتات';
  @override
  String get cannotLoadChats => 'مش قادرين نجيب الشاتات';
  @override
  String get noChatsYet => 'لسه مفيش شاتات';
  @override
  String get noChatsHint => 'دوس على الزرار تحت وابدأ أول محادثة';
  @override
  String get startChatting => 'ابدأ المحادثة 👋';
  @override
  String get searchPeople => 'اكتب اسم أو اسم مستخدم';
  @override
  String get findFriends => 'دوّر على صحابك باسم المستخدم';
  @override
  String get groupName => 'اسم الجروب';
  @override
  String get addMembers => 'ضيف أعضاء';
  @override
  String get groupNeedsNameAndMember => 'اكتب اسم الجروب واختار عضو واحد على الأقل';
  @override
  String createGroup(int members) => 'اعمل الجروب ($members)';

  // --------------- Message previews ---------------
  @override
  String get messageDeleted => '🚫 الرسالة دي اتحذفت';
  @override
  String get encryptedMessage => '🔒 رسالة مشفرة';
  @override
  String get photo => 'صورة';
  @override
  String get voiceMessage => 'رسالة صوتية';
  @override
  String get geoLockedMessage => 'رسالة مقفولة بمكان';

  // --------------- Chat screen ---------------
  @override
  String get typing => 'بيكتب...';
  @override
  String typingNames(String names) => '$names بيكتب...';
  @override
  String get onlineNow => 'متصل الآن';
  @override
  String get emptyChatTitle => 'الرسايل هنا متشفرة من طرف لطرف 🔒';
  @override
  String get emptyChatHint => 'محدش غيركم يقدر يقراها — ولا حتى السيرفر';
  @override
  String get cannotDecrypt => '🔒 مش قادرين نفك الرسالة دي على الجهاز ده';
  @override
  String get fileTooLarge => 'الملف أكبر من 50 ميجا';
  @override
  String savedTo(String path) => 'اتحفظ في: $path';
  @override
  String get resend => 'إعادة الإرسال';
  @override
  String get reply => 'رد';
  @override
  String get copy => 'نسخ';
  @override
  String get copied => 'اتنسخت';
  @override
  String get whoRead => 'مين قرا؟';
  @override
  String get deleteForEveryone => 'امسح عند الكل';
  @override
  String readBy(int count) => 'قرأها ($count)';
  @override
  String deliveredTo(int count) => 'وصلته بس ($count)';
  @override
  String willRemindYou(String when) => 'هفكرك $when ⏰';
  @override
  String get liveTyping => 'شوف وهو بيكتب';
  @override
  String get liveTypingOn => 'شغّلت "شوف وهو بيكتب" 👀 — هتشتغل لما الطرف التاني يشغلها كمان';
  @override
  String get liveTypingOff => 'قفلت "شوف وهو بيكتب"';
  @override
  String typingNow(String name) => '👀 $name بيكتب دلوقتي:';

  // --------------- Message composer ---------------
  @override
  String get writeMessage => 'اكتب رسالة';
  @override
  String replyTo(String name) => 'رد على $name';
  @override
  String get yourself => 'نفسك';
  @override
  String get attachments => 'مرفقات';
  @override
  String get camera => 'كاميرا';
  @override
  String get microphoneNeeded => 'محتاجين إذن المايك';

  // --------------- Message at a place ---------------
  @override
  String get geoExplain => 'الرسالة هتوصل مقفولة، وماتتفتحش غير لما يوصل المكان ده.';
  @override
  String get placeName => 'اسم المكان (مثلًا: الشغل)';
  @override
  String get pasteLocation => 'الصق لينك جوجل ماب أو الإحداثيات';
  @override
  String get myLocation => 'موقعي الحالي';
  @override
  String get noCoordinates => 'مش لاقيين إحداثيات في اللي كتبته';
  @override
  String cannotGetLocation(Object error) => 'مش قادرين نجيب موقعك: $error';
  @override
  String allowedDistance(int meters) => 'المسافة المسموحة: $meters متر';
  @override
  String metersShort(Object meters) => '$meters م';
  @override
  String get sendLocked => 'ابعتها مقفولة';
  @override
  String get turnOnGps => 'شغّل الـ GPS الأول';
  @override
  String get locationNeeded => 'محتاجين إذن الموقع علشان نفتح الرسالة';
  @override
  String get opensThereForThem => 'هتتفتح عنده لما يوصل المكان';
  @override
  String get opensWhenYouArrive => 'هتتفتح لما توصل المكان';
  @override
  String get iArrived => 'أنا وصلت — افتحها';

  // --------------- Time capsule ---------------
  @override
  String get capsuleExplain => 'هتوصل دلوقتي وتبان مقفولة بعدّاد، وماتتفتحش قبل ميعادها — حتى لو غيّر ساعة موبايله.';
  @override
  String get messageToFuture => 'اكتب رسالة للمستقبل...';
  @override
  String get inOneHour => 'بعد ساعة';
  @override
  String get inOneWeek => 'بعد أسبوع';
  @override
  String get inOneYear => 'بعد سنة';
  @override
  String get change => 'غيّر';
  @override
  String get lockAndSend => 'اقفلها وابعتها';
  @override
  String get opensInTimeForThem => 'هتتفتح عنده في الميعاد';
  @override
  String get timeReached => 'جه ميعادها! 🎉';
  @override
  String timeLeft(String countdown) => 'فاضل $countdown';
  @override
  String get open => 'افتحها';

  // --------------- Why a locked message did not open ---------------
  @override
  String get unlockTooEarly => 'لسه ميعادها ماجاش ⏳';
  @override
  String get unlockNeedsLocation => 'محتاجين موقعك علشان نفتحها';
  @override
  String unlockTooFar(Object meters) => 'لسه فاضلك $meters متر توصل للمكان 📍';
  @override
  String get unlockFailed => 'مش قادرين نفتح الرسالة دلوقتي';

  // --------------- Shared note ---------------
  @override
  String get noteTitleHint => 'العنوان (مثلًا: طلبات البيت)';
  @override
  String get create => 'اعملها';
  @override
  String get noteExplain => 'ورقة لايف — كله يكتب فيها في نفس اللحظة';
  @override
  String get openNote => 'افتح الورقة';
  @override
  String get noteKeyMissing => 'مش قادرين نفك مفتاح الورقة على الجهاز ده';
  @override
  String notSent(Object error) => 'ماتبعتش: $error';
  @override
  String noteStatus(int done, int total) => '$done من $total خلصوا · لايف 🔴 · متشفرة 🔒';
  @override
  String get addFirstItem => 'ضيف أول بند تحت 👇';
  @override
  String get newItem => 'بند جديد...';

  // --------------- Reply later ---------------
  @override
  String get remindMeWhen => '⏰ فكّرني أرد إمتى؟';
  @override
  String get tonightAt9 => 'الليلة 9:00';
  @override
  String get tomorrowAt9 => 'بكرة الصبح 9:00';
  @override
  String get inThreeDays => 'بعد 3 أيام';
  @override
  String get noReminders => 'مفيش رسايل مستنياك 🎉';
  @override
  String get noRemindersHint => 'دوس مطوّل على أي رسالة واختار "ارد بعدين"';
  @override
  String get didYouReply => 'رديت؟';
  @override
  String get notYet => 'لسه';
  @override
  String get yesDone => 'آه خلاص';

  // --------------- Tone check ---------------
  @override
  String get waitASecond => '🤔 استنى ثانية';
  @override
  String toneWarning(Object reason) => 'الرسالة دي ممكن تتفهم أقسى من اللي تقصده.\n$reason';
  @override
  String get calmerWording => 'صياغة أهدى:';
  @override
  String get sendCalmer => 'ابعت الصياغة الأهدى';
  @override
  String get sendAsIs => 'ابعتها زي ما هي';
  @override
  String get editMyself => 'هعدّلها بنفسي';

  // --------------- Chat and group info ---------------
  @override
  String get groupInfo => 'معلومات الجروب';
  @override
  String get chatInfo => 'معلومات الشات';
  @override
  String memberCount(int count) => '$count عضو';
  @override
  String get muted => 'الإشعارات مكتومة';
  @override
  String get mute => 'كتم الإشعارات';
  @override
  String get eightHours => '8 ساعات';
  @override
  String get oneWeek => 'أسبوع';
  @override
  String get always => 'على طول';
  @override
  String get unmute => 'إلغاء الكتم';
  @override
  String get safetyNumber => 'بصمة الأمان (التشفير)';
  @override
  String get safetyNumberHint => 'قارنوا الرقم ده على موبايلاتكم للتأكد إن مفيش حد في النص';
  @override
  String get safetyNumberTitle => '🔐 بصمة الأمان';
  @override
  String get members => 'الأعضاء';
  @override
  String get owner => 'المالك';
  @override
  String get admin => 'أدمن';
  @override
  String get removeAdmin => 'شيل الأدمن';
  @override
  String get makeAdmin => 'خليه أدمن';
  @override
  String get removeFromGroup => 'شيله من الجروب';
  @override
  String get leaveGroup => 'اخرج من الجروب';
  @override
  String get encryptedFooter => '🔒 الرسايل والميديا متشفرة من طرف لطرف';
  @override
  String get addMember => 'ضيف عضو';
  @override
  String get username => 'اسم المستخدم';

  // --------------- Settings ---------------
  @override
  String get name => 'الاسم';
  @override
  String get about => 'نبذة';
  @override
  String get demoProfileFixed => 'اسم وصورة حسابات التجربة ثابتين. اعمل حساب باسمك علشان تغيّرهم';
  @override
  String get showOnline => 'إظهار "متصل" و"آخر ظهور"';
  @override
  String get showOnlineHint => 'لو قفلتها مش هتظهر متصل لحد';
  @override
  String get toneCheck => 'فحص النبرة قبل الإرسال';
  @override
  String get toneCheckHint => 'ينبهك لو رسالتك ممكن تتفهم عصبية ويقترح صياغة أهدى';
  @override
  String get encryption => 'التشفير';
  @override
  String get encryptionHint => 'كل الرسايل والصور والفويس متشفرة من طرف لطرف (X25519 + AES-256-GCM). '
      'المفتاح الخاص محفوظ في المخزن الآمن للموبايل بس.';
  @override
  String get signOut => 'تسجيل خروج';

  // --------------- Safety and account ---------------
  @override
  String get block => 'حظر';
  @override
  String get unblock => 'إلغاء الحظر';
  @override
  String get blockHint => 'مش هيقدر يبعتلك تاني، ورسايله في الجروبات مش هتظهرلك. ومش هيوصله إنك حظرته.';
  @override
  String get blocked => 'محظور';
  @override
  String get blockedPeople => 'الأشخاص المحظورين';
  @override
  String get noBlockedPeople => 'مفيش حد محظور عندك';
  @override
  String get chatBlockedByMe => 'إنت حاظر الشخص ده. الغي الحظر علشان تكتبله تاني.';
  @override
  String get demoCannotBlock => 'حسابات التجربة مشتركة بين كل الناس، فمينفعش تحظر منها. اعمل حساب باسمك علشان تجرّب';
  @override
  String get report => 'إبلاغ';
  @override
  String get reportMessage => 'الإبلاغ عن الرسالة';
  @override
  String get reportWhy => 'إيه المشكلة؟';
  @override
  String get reportSpam => 'سبام أو نصب';
  @override
  String get reportAbuse => 'مضايقة أو كراهية';
  @override
  String get reportIllegal => 'محتوى غير قانوني أو عنيف';
  @override
  String get reportOther => 'حاجة تانية';
  @override
  String get reportSharesText => 'نسخة من الرسالة دي هتتبعت مع البلاغ علشان الفريق يقدر يقراها.';
  @override
  String get reportSent => 'شكرًا، البلاغ وصلنا وهنراجعه';
  @override
  String get deleteAccount => 'مسح حسابي';
  @override
  String get deleteAccountWarning =>
      'بروفايلك ورسايلك وصورك وشاتاتك هيتمسحوا نهائيًا، وعند الناس اللي كلمتهم كمان. ومفيش رجوع في الخطوة دي.';
  @override
  String get deleteForGood => 'امسح نهائيًا';
  @override
  String get demoCannotDelete => 'حسابات التجربة مينفعش تتمسح. اعمل حساب باسمك علشان تجرّب';
  @override
  String get privacyPolicy => 'الخصوصية والشروط';
  @override
  String get agreeToTerms => 'بإنشاء الحساب إنت موافق على سياسة الخصوصية والشروط. المحتوى المسيء ممنوع.';
}
