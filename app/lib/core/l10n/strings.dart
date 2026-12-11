// Translations: English, Arabic and French.
//
// Written by hand rather than generated, so the app has no build step for text
// and every string is visible in one place. Arabic is the default for the app's
// first user, English is the fallback for a missing key.
import 'package:material_ui/material_ui.dart';

/// One language's strings.
class L10n {
  const L10n(this.code);

  /// ISO language code: 'en', 'ar' or 'fr'.
  final String code;

  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('en'),
    Locale('fr'),
  ];

  static const Map<String, Map<String, String>> _strings = <String, Map<String, String>>{
    'en': <String, String>{
      'appName': 'Nabd',
      'tagline': 'Private by design. Yours by default.',
      'onboardingTitle': 'Your identity lives on this device',
      'onboardingBody':
          'No phone number. No email. Nabd creates a key on your phone and shows you twelve words to write down. Those words are the only way to restore your account.',
      'createIdentity': 'Create my identity',
      'restoreIdentity': 'Restore from words',
      'recoveryTitle': 'Write these twelve words down',
      'recoveryBody': 'Anyone with these words can read your messages. Nobody else can reset them for you.',
      'recoveryConfirm': 'I wrote them down',
      'restoreTitle': 'Enter your twelve words',
      'restoreAction': 'Restore',
      'profileTitle': 'What should people call you?',
      'displayName': 'Display name',
      'continueLabel': 'Continue',
      'chats': 'Chats',
      'noChats': 'No conversations yet',
      'noChatsBody': 'Add someone by their Nabd code or invite link to start talking.',
      'addContact': 'Add contact',
      'connectedViaRelay': 'Connected through the relay',
      'notConnected': 'Not connected, tap to retry',
      'newChat': 'New chat',
      'yesterday': 'Yesterday',
      'capsuleLockedUntil': 'Capsule locked, opens {when}',
      'tomorrowAt': 'Tomorrow at {time}',
      'weekdaySun': 'Sunday',
      'weekdayMon': 'Monday',
      'weekdayTue': 'Tuesday',
      'weekdayWed': 'Wednesday',
      'weekdayThu': 'Thursday',
      'weekdayFri': 'Friday',
      'weekdaySat': 'Saturday',
      'addContactHint': 'By code or invite link',
      'addContactOrMore': 'Or a group, your status, a check-in',
      'capsuleOpensIn': 'Capsule, opens in {when}',
      'unitMinutes': 'min',
      'unitHours': 'h',
      'unitDays': 'd',
      'settings': 'Settings',
      'messageHint': 'Message',
      'send': 'Send',
      'typing': 'typing...',
      'deletedMessage': 'This message was deleted',
      'edited': 'edited',
      'you': 'You',
      'relayTitle': 'Relay server',
      'relayBody': 'Nabd delivers messages through a relay you choose. You can run your own.',
      'relayUrl': 'Relay address',
      'relaySave': 'Save and test',
      'relayOk': 'Relay reachable',
      'relayFail': 'Could not reach that relay',
      'relayOkProtocol': 'Relay reachable. Protocol {p}{v}.',
      'relayFailAddress': 'That is not a web address. It has to start with https:// and name a server.',
      'relayFailDns': 'No server at {host}: that name does not exist. Check the spelling.',
      'relayFailTimeout': '{host} did not answer in time. The phone may be offline, or the server may be down.',
      'relayFailTls': 'The secure connection to {host} failed. Its certificate may be wrong or expired.',
      'relayFailHttp': 'Something answered, but not like a Nabd relay (HTTP {status}).',
      'relayFailProtocol': 'This relay speaks protocol {got} and this app speaks {want}, so they cannot talk.',
      'relayFailUnhealthy': 'The relay answered but says it is not healthy, so messages would not be stored.',
      'relayFailNetwork': 'Could not reach the server: {detail}',
      'limitsTitle': 'This relay allows',
      'personas': 'Personas',
      'addPersona': 'Add persona',
      'switchPersona': 'Switch persona',
      'security': 'Security',
      'selfTest': 'Self test',
      'selfTestBody':
          'Runs one message through this phone: the same keys, encryption, relay and database a real chat uses, with a second identity made just for the test and thrown away afterwards. Nobody else is involved.',
      'selfTestNotPerson': 'Self test, not a real person. Nothing here is sent to anyone.',
      'selfTestRun': 'Run the test',
      'selfTestRunning': 'Running...',
      'selfTestOffline':
          'No connection to the relay, so the network stages were skipped. Everything that runs on the phone passed.',
      'selfTestSeconds': 'Finished in {n} seconds.',
      'parkedTitle': 'Messages that could not be read',
      'parkedBody':
          'A message arrived and could not be filed. It is kept on this phone with the reason, not thrown away. Reading it again works once the cause is gone.',
      'parkedCount': '{n} waiting',
      'parkedRetry': 'Try again',
      'parkedNothing': 'Nothing is waiting.',
      'parkedRetried': '{n} filed.',

      'appLock': 'App lock',
      'appLockBody': 'Ask for a PIN or fingerprint when the app opens.',
      'duressPin': 'Duress PIN',
      'duressPinBody': 'A second PIN that opens a decoy space instead of your real chats.',
      'enable': 'Enable',
      'disable': 'Disable',
      'setPin': 'Set a PIN',
      'enterPin': 'Enter your PIN',
      'wrongPin': 'Wrong PIN',
      'unlock': 'Unlock',
      'myCode': 'My Nabd code',
      'myCodeBody': 'Share this code or the QR with someone you want to talk to.',
      'pasteCode': 'Paste a Nabd code',
      'addAction': 'Add',
      'invalidCode': 'That does not look like a Nabd code',
      'contactAdded': 'Contact added',
      'messageRequests': 'Message requests',
      'block': 'Block',
      'unblock': 'Unblock',
      'verify': 'Verify safety number',
      'verified': 'Verified',
      'safetyNumber': 'Safety number',
      'safetyBody': 'Compare these numbers with your contact in person. If they match, nobody is in the middle.',
      'backup': 'Encrypted backup',
      'backupBody': 'Export everything as one encrypted file you keep. No cloud account needed.',
      'backupExport': 'Export backup',
      'backupImport': 'Import backup',
      'disappearing': 'Disappearing messages',
      'off': 'Off',
      'urgent': 'Urgent',
      'important': 'Important',
      'normal': 'Normal',
      'retry': 'Retry',
      'failed': 'Not delivered',
      'online': 'Connected',
      'offline': 'Offline',
      'mesh': 'Nearby',
      'internet': 'Internet',
      'error': 'Something went wrong',
      'cancel': 'Cancel',
      'save': 'Save',
      'delete': 'Delete',
      'deleteForEveryone': 'Delete for everyone',
      'edit': 'Edit',
      'reply': 'Reply',
      'forward': 'Forward',
      'forwarded': 'Forwarded',
      'pickChat': 'Send to',
      'react': 'React',
      'star': 'Star',
      'unstar': 'Unstar',
      'archive': 'Archive',
      'mute': 'Mute',
      'pin': 'Pin',
      'search': 'Search',
      'searchHint': 'Search messages',
      'noResults': 'No messages found',
      'memoryLane': 'Memory Lane',
      'onThisDay': 'On this day',
      'status': 'Status',
      'checkin': 'Safety check-in',
      'capsule': 'Capsule',
      'unlocksIn': 'Unlocks in',
      'locked': 'Locked',
      'settingsLanguage': 'Language',
      'settingsTheme': 'Theme',
      'themeSystem': 'System',
      'themeLight': 'Light',
      'themeDark': 'Dark',
      'about': 'About Nabd',
      'version': 'Version',
      'openSource': 'Free and open source',
      'members': 'members',
      'group': 'Group',
      'newGroup': 'New group',
      'voiceNote': 'Voice note',
      'attachment': 'Attachment',
      'photo': 'Photo',
      'file': 'File',
      'call': 'Call',
      'videoCall': 'Video call',
      'callUnavailable': 'Calls need the WebRTC build; see the README',
      'close': 'Close',
      'ok': 'OK',
      'done': 'Done',
      'copy': 'Copy',
      'copied': 'Copied',
      'emergencyContact': 'Emergency contact',
      'emergencyContactBody': 'Their important messages still get through during quiet hours.',
      'newMessage': 'New message',
      'quietHours': 'Quiet hours',
      'quietHoursBody': 'Outside these hours only urgent messages and your emergency contacts get through.',
      'capsuleHint': 'Type the message first, then choose when it unlocks',
      'capsuleNote': 'The text stays hidden in the app until then. This is a display lock, not time-lock encryption yet.',
      'capsuleGroupUnsupported': 'Capsules work in one-to-one chats for now',
      'capsuleHere': 'Unlock when I am here',
      'capsuleHereAfterDay': 'Unlock after 24 h, and only when I am here',
      'capsuleHereNote': 'Opens within 200 m of this spot. If the app cannot get your location, it stays locked.',
      'capsuleNoLocation': 'Location is off or not allowed, so this capsule cannot be placed here',
      'here': 'Here',
      'toneGuard': 'Tone Guard',
      'toneGuardBody': 'Checks a message on this phone before it is sent and offers to wait or reword when it reads angry. A short rule list, not an AI, and nothing leaves the phone.',
      'toneGuardFlagged': 'This reads angry. Wait 30 seconds, soften the wording, or send it as it is.',
      'toneSendAnyway': 'Send anyway',
      'toneWait': 'Wait 30 s',
      'toneSoften': 'Soften my wording',
      'toneWaiting': 'Sending in 30 s',
      'toneSent': 'Sent',
      'toneSoftened': 'Reworded. Read it, change it, then send.',
      'toneCancelled': 'Not sent',
      'checkinStart': 'Start a check-in',
      'checkinBody': 'If you do not confirm before the deadline, Nabd sends this note to the people you pick.',
      'checkinNote': 'Note',
      'checkinNoteHint': 'Where you are going, what you are doing',
      'checkinWho': 'Who gets the note',
      'checkinConfirmBy': 'Confirm by',
      'checkinSafe': 'I am safe',
      'checkinRunning': 'Running check-ins',
      'checkinNone': 'No check-in running',
      'checkinStarted': 'Check-in started',
      'checkinOverdue': 'deadline passed',
      'checkinNeedContact': 'Add a contact first, so there is someone to send the note to',
      'checkinRelease': "{name}'s safety check-in was not confirmed before {when}. This message was sent automatically by Nabd.",
      'callIncoming': 'Incoming call',
      'callRinging': 'Ringing',
      'callConnecting': 'Connecting',
      'callConnected': 'Connected',
      'callEnded': 'Call ended',
      'callAccept': 'Answer',
      'callDecline': 'Decline',
      'callEnd': 'End',
      'callMute': 'Mute',
      'callUnmute': 'Unmute',
      'callSpeaker': 'Speaker',
      'callClose': 'Close',
      'callReasonMissed': 'No answer',
      'callReasonDeclined': 'Declined',
      'callReasonFailed': 'Could not connect',
      'callReasonHangup': 'Ended',
      'callRowMissed': 'Missed call',
      'callRowUnanswered': 'Call, no answer',
      'callRowOutgoing': 'Outgoing call',
      'callRowIncoming': 'Incoming call',
      'callRowDeclined': 'Call declined',
      'callRowFailed': 'Call failed',
      'callNoTurn': 'Direct connection only. No relay is set, so this call cannot get through a strict mobile network.',
      'callTurnOn': 'A relay is set, so this call can be relayed if a direct path fails.',
      'callMicDenied': 'Nabd needs the microphone to make a call.',
      'callOneAtATime': 'You are already on a call.',
      'min30': '30 minutes',
      'hour1': '1 hour',
      'hour4': '4 hours',
      'hour24': '24 hours',
    },
    'ar': <String, String>{
      'appName': 'نبض',
      'tagline': 'خصوصية بالتصميم. ملكك أنت.',
      'onboardingTitle': 'هويتك كتعيش فهاد الجهاز',
      'onboardingBody':
          'بلا رقم هاتف وبلا إيميل. نبض كيصنع ليك مفتاح فالجهاز وكيعطيك 12 كلمة كتبهم. هاد الكلمات هوما الطريقة الوحيدة باش ترجع حسابك.',
      'createIdentity': 'صايب الهوية ديالي',
      'restoreIdentity': 'رجع من الكلمات',
      'recoveryTitle': 'كتب هاد 12 كلمة',
      'recoveryBody': 'أي واحد عندو هاد الكلمات يقدر يقرا الرسائل ديالك. حتى واحد ما يقدر يعاودهم ليك.',
      'recoveryConfirm': 'كتبتهم',
      'restoreTitle': 'دخل 12 كلمة ديالك',
      'restoreAction': 'رجع',
      'profileTitle': 'شنو بغيتي الناس يعيطو ليك؟',
      'displayName': 'الاسم',
      'continueLabel': 'كمل',
      'chats': 'المحادثات',
      'noChats': 'مازال ما كاين حتى محادثة',
      'noChatsBody': 'زيد شي واحد بكود نبض ديالو ولا بلينك دعوة باش تبداو تهضرو.',
      'addContact': 'زيد واحد',
      'connectedViaRelay': 'متصل عبر السيرفر',
      'notConnected': 'غير متصل، عاود',
      'newChat': 'محادثة جديدة',
      'yesterday': 'أمس',
      'capsuleLockedUntil': 'كبسولة مقفلة، تُفتح {when}',
      'tomorrowAt': 'غداً {time}',
      'weekdaySun': 'الأحد',
      'weekdayMon': 'الاثنين',
      'weekdayTue': 'الثلاثاء',
      'weekdayWed': 'الأربعاء',
      'weekdayThu': 'الخميس',
      'weekdayFri': 'الجمعة',
      'weekdaySat': 'السبت',
      'addContactHint': 'بالكود ولا بالرابط',
      'addContactOrMore': 'ولا مجموعة، الحالة، الطمأنينة',
      'capsuleOpensIn': 'كبسولة، كتحل من بعد {when}',
      'unitMinutes': 'د',
      'unitHours': 'س',
      'unitDays': 'ي',
      'settings': 'الإعدادات',
      'messageHint': 'رسالة',
      'send': 'صيفط',
      'typing': 'كيكتب...',
      'deletedMessage': 'هاد الرسالة تحيدت',
      'edited': 'تبدلت',
      'you': 'نتا',
      'relayTitle': 'سيرفر التوصيل',
      'relayBody': 'نبض كيوصّل الرسائل عبر سيرفر كتختارو نتا. تقدر تشغّل واحد ديالك.',
      'relayUrl': 'عنوان السيرفر',
      'relaySave': 'حفظ وجرب',
      'relayOk': 'السيرفر كيخدم',
      'relayFail': 'ما قدرتش نوصل لهاد السيرفر',
      'relayOkProtocol': 'السيرفر كيخدم. البروتوكول {p}{v}.',
      'relayFailAddress': 'هادشي ماشي عنوان. خاصو يبدا بـ https:// ويكتب فيه سمية السيرفر.',
      'relayFailDns': 'ما كاين حتى سيرفر فـ {host}: هاد الاسم ما كاينش. شوف واش كتبتيه مزيان.',
      'relayFailTimeout': '{host} ما جاوبش ف الوقت. يمكن التيليفون مقطوع على الأنترنت، ولا السيرفر طايح.',
      'relayFailTls': 'الاتصال الآمن مع {host} ما نجحش. يمكن الشهادة خايبة ولا فات وقتها.',
      'relayFailHttp': 'شي حاجة جاوبت، ولكن ماشي بحال سيرفر نبض (HTTP {status}).',
      'relayFailProtocol': 'هاد السيرفر كيهضر بروتوكول {got} والتطبيق كيهضر {want}، ما يقدروش يتفاهمو.',
      'relayFailUnhealthy': 'السيرفر جاوب ولكن كيقول ماشي صحيح، يعني الرسائل ما غاديش تتحفظ.',
      'relayFailNetwork': 'ما قدرتش نوصل للسيرفر: {detail}',
      'limitsTitle': 'هاد السيرفر كيسمح بـ',
      'personas': 'الشخصيات',
      'addPersona': 'زيد شخصية',
      'switchPersona': 'بدل الشخصية',
      'security': 'الأمان',
      'selfTest': 'اختبار ذاتي',
      'selfTestBody':
          'يمرّر رسالة واحدة عبر هذا الهاتف: نفس المفاتيح والتشفير والخادم وقاعدة البيانات التي يستعملها أي محادثة حقيقية، بهوية ثانية تُنشأ للاختبار وحده ثم تُمحى. لا يشارك أحد.',
      'selfTestNotPerson': 'اختبار ذاتي، وليس شخصاً حقيقياً. لا شيء هنا يُرسل إلى أحد.',
      'selfTestRun': 'ابدأ الاختبار',
      'selfTestRunning': 'جارٍ...',
      'selfTestOffline':
          'لا اتصال بالخادم، لذلك تُخطّيت مراحل الشبكة. كل ما يعمل على الهاتف نجح.',
      'selfTestSeconds': 'انتهى في {n} ثانية.',
      'parkedTitle': 'رسائل تعذّر قراءتها',
      'parkedBody':
          'وصلت رسالة وتعذّر حفظها. تُبقى على هذا الهاتف مع سببها، ولا تُرمى. تُقرأ مرة أخرى بعد زوال السبب.',
      'parkedCount': '{n} في الانتظار',
      'parkedRetry': 'أعد المحاولة',
      'parkedNothing': 'لا شيء في الانتظار.',
      'parkedRetried': 'حُفظت {n}.',

      'appLock': 'قفل التطبيق',
      'appLockBody': 'طلب كود ولا بصمة مللي كتحل التطبيق.',
      'duressPin': 'كود الإكراه',
      'duressPinBody': 'كود ثاني كيحل مساحة وهمية بلاصة محادثاتك الحقيقية.',
      'enable': 'شغّل',
      'disable': 'طفي',
      'setPin': 'حط كود',
      'enterPin': 'دخل الكود',
      'wrongPin': 'الكود ماشي صحيح',
      'unlock': 'حل',
      'myCode': 'الكود ديالي فنبض',
      'myCodeBody': 'عطي هاد الكود ولا الQR لشي واحد بغيتي تهضر معاه.',
      'pasteCode': 'لصق كود نبض',
      'addAction': 'زيد',
      'invalidCode': 'هادشي ماشي كود نبض',
      'contactAdded': 'تزاد',
      'messageRequests': 'طلبات الرسائل',
      'block': 'حجب',
      'unblock': 'رفع الحجب',
      'verify': 'تحقق من رقم الأمان',
      'verified': 'متحقق',
      'safetyNumber': 'رقم الأمان',
      'safetyBody': 'قارن هاد الأرقام مع الشخص وجها لوجه. إلا كانو كيف كيف، حتى واحد ما كيتجسس.',
      'backup': 'نسخة احتياطية مشفرة',
      'backupBody': 'صدّر كلشي فملف واحد مشفر كتحفظو عندك. بلا حساب سحابي.',
      'backupExport': 'صدّر',
      'backupImport': 'استورد',
      'disappearing': 'رسائل كتموت',
      'off': 'مطفي',
      'urgent': 'مستعجل',
      'important': 'مهم',
      'normal': 'عادي',
      'retry': 'عاود',
      'failed': 'ما توصلتش',
      'online': 'متصل',
      'offline': 'غير متصل',
      'mesh': 'قريب',
      'internet': 'أنترنت',
      'error': 'وقع شي مشكل',
      'cancel': 'إلغاء',
      'save': 'حفظ',
      'delete': 'حيد',
      'deleteForEveryone': 'حيد للجميع',
      'edit': 'بدل',
      'reply': 'رد',
      'forward': 'حوّل',
      'forwarded': 'تحوّل',
      'pickChat': 'صيفط ل',
      'react': 'تفاعل',
      'star': 'نجمة',
      'unstar': 'حيد النجمة',
      'archive': 'أرشيف',
      'mute': 'سكت',
      'pin': 'ثبّت',
      'search': 'بحث',
      'searchHint': 'قلب فالرسائل',
      'noResults': 'ما لقيت حتى رسالة',
      'memoryLane': 'طريق الذكريات',
      'onThisDay': 'فهاد النهار',
      'status': 'الحالة',
      'checkin': 'تأكيد السلامة',
      'capsule': 'كبسولة',
      'unlocksIn': 'كتحل فـ',
      'locked': 'مقفولة',
      'settingsLanguage': 'اللغة',
      'settingsTheme': 'الثيم',
      'themeSystem': 'النظام',
      'themeLight': 'نهار',
      'themeDark': 'ليل',
      'about': 'على نبض',
      'version': 'الإصدار',
      'openSource': 'مجاني ومفتوح المصدر',
      'members': 'أعضاء',
      'group': 'مجموعة',
      'newGroup': 'مجموعة جديدة',
      'voiceNote': 'رسالة صوتية',
      'attachment': 'مرفق',
      'photo': 'صورة',
      'file': 'ملف',
      'call': 'مكالمة',
      'videoCall': 'مكالمة فيديو',
      'callUnavailable': 'المكالمات كتحتاج نسخة WebRTC، شوف README',
      'close': 'سد',
      'ok': 'صافي',
      'done': 'تم',
      'copy': 'نسخ',
      'copied': 'تنسخ',
      'emergencyContact': 'شخص الطوارئ',
      'emergencyContactBody': 'الرسائل المهمة ديالو كتدوز حتى فساعات الهدوء.',
      'newMessage': 'رسالة جديدة',
      'quietHours': 'ساعات الهدوء',
      'quietHoursBody': 'برا من هاد الساعات، غير الرسائل المستعجلة وناس الطوارئ اللي كيدوزو.',
      'capsuleHint': 'كتب الرسالة اللولة، من بعد ختار فوقاش تتحل',
      'capsuleNote': 'النص كيبقى مخبي فالتطبيق حتى ديك الساعة. هادا قفل فالعرض، ماشي تشفير بالوقت.',
      'capsuleGroupUnsupported': 'الكبسولات دابا غير فالمحادثات الفردية',
      'capsuleHere': 'تتحل ملي تكون هنا',
      'capsuleHereAfterDay': 'تتحل من بعد 24 ساعة، وغير إلا كنت هنا',
      'capsuleHereNote': 'كتتحل فحدود 200 متر من هاد البلاصة. إلا ما قدرش التطبيق يعرف فين نتا، كتبقى مقفولة.',
      'capsuleNoLocation': 'الموقع مطفي ولا مامسمحش بيه، يعني ما نقدرش نحط الكبسولة هنا',
      'here': 'هنا',
      'toneGuard': 'حارس النبرة',
      'toneGuardBody': 'كيشوف الرسالة فهاد التيليفون قبل ما تتصيفط، وكيقترح عليك تنتظر ولا تبدل الكلام إلا بانو فيه غضب. قائمة قواعد قصيرة، ماشي ذكاء اصطناعي، وحتى شي حاجة ما كتخرج من التيليفون.',
      'toneGuardFlagged': 'هاد الكلام فيه غضب. نتظر 30 ثانية، نبدل الكلام، ولا نصيفطو كيف ما هو؟',
      'toneSendAnyway': 'صيفطو كيف ما هو',
      'toneWait': 'تسنى 30 ثانية',
      'toneSoften': 'بدل الكلام',
      'toneWaiting': 'غادي يتصيفط من بعد 30 ثانية',
      'toneSent': 'تصيفط',
      'toneSoftened': 'بدلت الكلام. قراه، عدلو، ومن بعد صيفطو.',
      'toneCancelled': 'ما تصيفطش',
      'checkinStart': 'بدا تأكيد السلامة',
      'checkinBody': 'إلا ما أكدتيش قبل الوقت، نبض كيصيفط هاد الملاحظة للناس اللي كتختاري.',
      'checkinNote': 'ملاحظة',
      'checkinNoteHint': 'فين غادي، شنو كدير',
      'checkinWho': 'شكون كيوصلو',
      'checkinConfirmBy': 'أكّد قبل',
      'checkinSafe': 'أنا بخير',
      'checkinRunning': 'تأكيدات خدامة',
      'checkinNone': 'ما كاين حتى تأكيد',
      'checkinStarted': 'تأكيد السلامة بدا',
      'checkinOverdue': 'فات الوقت',
      'checkinNeedContact': 'زيد واحد فالاتصالات باش يكون شكون كيوصلو',
      'checkinRelease': 'تأكيد السلامة ديال {name} ما تأكدش قبل {when}. هاد الرسالة تصيفطت أوتوماتيكيا من نبض.',
      'callIncoming': 'مكالمة واردة',
      'callRinging': 'كيرن…',
      'callConnecting': 'كيتوصل…',
      'callConnected': 'متصل',
      'callEnded': 'سالات المكالمة',
      'callAccept': 'جاوب',
      'callDecline': 'رفض',
      'callEnd': 'حبس',
      'callMute': 'كتم',
      'callUnmute': 'صوت',
      'callSpeaker': 'مكبر الصوت',
      'callClose': 'سد',
      'callReasonMissed': 'بلا جواب',
      'callReasonDeclined': 'مرفوضة',
      'callReasonFailed': 'ما قدرناش نتوصلو',
      'callReasonHangup': 'سالات',
      'callRowMissed': 'مكالمة فائتة',
      'callRowUnanswered': 'مكالمة بلا جواب',
      'callRowOutgoing': 'مكالمة صادرة',
      'callRowIncoming': 'مكالمة واردة',
      'callRowDeclined': 'مكالمة مرفوضة',
      'callRowFailed': 'مكالمة ما نجحاتش',
      'callNoTurn': 'اتصال مباشر فقط. ما كاينش ريلاي مضبوط، يعني المكالمة ما تقدرش تدوز من شبكة موبايل صعيبة.',
      'callTurnOn': 'كاين ريلاي مضبوط، يعني المكالمة تقدر تدوز منو إلا ما لقاوش طريق مباشر.',
      'callMicDenied': 'نبض محتاج الميكرو باش يعيط.',
      'callOneAtATime': 'عندك مكالمة خدامة دابا.',
      'min30': '30 دقيقة',
      'hour1': 'ساعة',
      'hour4': '4 سويعات',
      'hour24': '24 ساعة',
    },
    'fr': <String, String>{
      'appName': 'Nabd',
      'tagline': 'Prive par conception. A vous, par defaut.',
      'onboardingTitle': 'Votre identite vit sur cet appareil',
      'onboardingBody':
          "Ni numero de telephone, ni e-mail. Nabd cree une cle sur votre telephone et vous montre douze mots a noter. Ces mots sont le seul moyen de restaurer votre compte.",
      'createIdentity': 'Creer mon identite',
      'restoreIdentity': 'Restaurer avec les mots',
      'recoveryTitle': 'Notez ces douze mots',
      'recoveryBody': "Quiconque a ces mots peut lire vos messages. Personne ne peut les reinitialiser pour vous.",
      'recoveryConfirm': 'Je les ai notes',
      'restoreTitle': 'Entrez vos douze mots',
      'restoreAction': 'Restaurer',
      'profileTitle': 'Comment doit-on vous appeler ?',
      'displayName': 'Nom affiche',
      'continueLabel': 'Continuer',
      'chats': 'Discussions',
      'noChats': 'Aucune conversation',
      'noChatsBody': "Ajoutez quelqu'un avec son code Nabd ou un lien d'invitation.",
      'addContact': 'Ajouter un contact',
      'connectedViaRelay': 'Connecté via le relais',
      'notConnected': 'Non connecté, touchez pour réessayer',
      'newChat': 'Nouvelle conversation',
      'yesterday': 'Hier',
      'capsuleLockedUntil': 'Capsule verrouillée, ouvre {when}',
      'tomorrowAt': 'Demain à {time}',
      'weekdaySun': 'dimanche',
      'weekdayMon': 'lundi',
      'weekdayTue': 'mardi',
      'weekdayWed': 'mercredi',
      'weekdayThu': 'jeudi',
      'weekdayFri': 'vendredi',
      'weekdaySat': 'samedi',
      'addContactHint': 'Par code ou lien d invitation',
      'addContactOrMore': 'Ou un groupe, votre statut, un check-in',
      'capsuleOpensIn': 'Capsule, ouvre dans {when}',
      'unitMinutes': 'min',
      'unitHours': 'h',
      'unitDays': 'j',
      'settings': 'Reglages',
      'messageHint': 'Message',
      'send': 'Envoyer',
      'typing': 'ecrit...',
      'deletedMessage': 'Ce message a ete supprime',
      'edited': 'modifie',
      'you': 'Vous',
      'relayTitle': 'Serveur relais',
      'relayBody': 'Nabd achemine les messages via un relais que vous choisissez. Vous pouvez heberger le votre.',
      'relayUrl': 'Adresse du relais',
      'relaySave': 'Enregistrer et tester',
      'relayOk': 'Relais joignable',
      'relayFail': 'Relais injoignable',
      'relayOkProtocol': 'Relais joignable. Protocole {p}{v}.',
      'relayFailAddress': "Ce n'est pas une adresse web. Elle doit commencer par https:// et nommer un serveur.",
      'relayFailDns': "Aucun serveur à {host} : ce nom n'existe pas. Vérifiez l'orthographe.",
      'relayFailTimeout': "{host} n'a pas répondu à temps. Le téléphone est peut-être hors ligne, ou le serveur est en panne.",
      'relayFailTls': 'La connexion sécurisée à {host} a échoué. Son certificat est peut-être faux ou expiré.',
      'relayFailHttp': "Quelque chose a répondu, mais pas comme un relais Nabd (HTTP {status}).",
      'relayFailProtocol': 'Ce relais parle le protocole {got} et cette application parle {want} : ils ne peuvent pas communiquer.',
      'relayFailUnhealthy': "Le relais a répondu mais se dit en mauvaise santé, donc les messages ne seraient pas stockés.",
      'relayFailNetwork': 'Impossible de joindre le serveur : {detail}',
      'limitsTitle': 'Ce relais autorise',
      'personas': 'Personas',
      'addPersona': 'Ajouter un persona',
      'switchPersona': 'Changer de persona',
      'security': 'Securite',
      'selfTest': 'Test automatique',
      'selfTestBody':
          'Fait passer un message par ce telephone : les memes cles, le meme chiffrement, le meme relais et la meme base de donnees qu\'une vraie conversation, avec une seconde identite creee pour le test puis effacee. Personne d\'autre n\'est implique.',
      'selfTestNotPerson': 'Test automatique, pas une vraie personne. Rien ici n\'est envoye a quelqu\'un.',
      'selfTestRun': 'Lancer le test',
      'selfTestRunning': 'En cours...',
      'selfTestOffline':
          'Pas de connexion au relais, les etapes reseau ont donc ete ignorees. Tout ce qui tourne sur le telephone a reussi.',
      'selfTestSeconds': 'Termine en {n} secondes.',
      'parkedTitle': 'Messages illisibles',
      'parkedBody':
          'Un message est arrive et n\'a pas pu etre classe. Il est garde sur ce telephone avec sa raison, pas jete. Il se lit de nouveau quand la cause a disparu.',
      'parkedCount': '{n} en attente',
      'parkedRetry': 'Reessayer',
      'parkedNothing': 'Rien en attente.',
      'parkedRetried': '{n} classes.',

      'appLock': "Verrouillage de l'application",
      'appLockBody': "Demander un code ou une empreinte a l'ouverture.",
      'duressPin': 'Code de contrainte',
      'duressPinBody': 'Un second code qui ouvre un espace leurre au lieu de vos vraies conversations.',
      'enable': 'Activer',
      'disable': 'Desactiver',
      'setPin': 'Definir un code',
      'enterPin': 'Entrez votre code',
      'wrongPin': 'Code incorrect',
      'unlock': 'Deverrouiller',
      'myCode': 'Mon code Nabd',
      'myCodeBody': 'Partagez ce code ou le QR avec la personne a contacter.',
      'pasteCode': 'Coller un code Nabd',
      'addAction': 'Ajouter',
      'invalidCode': "Ce n'est pas un code Nabd",
      'contactAdded': 'Contact ajoute',
      'messageRequests': 'Demandes de messages',
      'block': 'Bloquer',
      'unblock': 'Debloquer',
      'verify': 'Verifier le numero de securite',
      'verified': 'Verifie',
      'safetyNumber': 'Numero de securite',
      'safetyBody': 'Comparez ces chiffres en personne. S\'ils correspondent, personne n\'est au milieu.',
      'backup': 'Sauvegarde chiffree',
      'backupBody': 'Exportez tout dans un fichier chiffre. Aucun compte cloud.',
      'backupExport': 'Exporter',
      'backupImport': 'Importer',
      'disappearing': 'Messages ephemères',
      'off': 'Desactive',
      'urgent': 'Urgent',
      'important': 'Important',
      'normal': 'Normal',
      'retry': 'Reessayer',
      'failed': 'Non livre',
      'online': 'Connecte',
      'offline': 'Hors ligne',
      'mesh': 'A proximite',
      'internet': 'Internet',
      'error': 'Une erreur est survenue',
      'cancel': 'Annuler',
      'save': 'Enregistrer',
      'delete': 'Supprimer',
      'deleteForEveryone': 'Supprimer pour tous',
      'edit': 'Modifier',
      'reply': 'Repondre',
      'forward': 'Transferer',
      'forwarded': 'Transfere',
      'pickChat': 'Envoyer a',
      'react': 'Reagir',
      'star': 'Favori',
      'unstar': 'Retirer',
      'archive': 'Archiver',
      'mute': 'Muet',
      'pin': 'Epingler',
      'search': 'Rechercher',
      'searchHint': 'Rechercher des messages',
      'noResults': 'Aucun message trouve',
      'memoryLane': 'Souvenirs',
      'onThisDay': 'Ce jour-la',
      'status': 'Statut',
      'checkin': 'Point de securite',
      'capsule': 'Capsule',
      'unlocksIn': "S'ouvre dans",
      'locked': 'Verrouille',
      'settingsLanguage': 'Langue',
      'settingsTheme': 'Theme',
      'themeSystem': 'Systeme',
      'themeLight': 'Clair',
      'themeDark': 'Sombre',
      'about': 'A propos de Nabd',
      'version': 'Version',
      'openSource': 'Libre et open source',
      'members': 'membres',
      'group': 'Groupe',
      'newGroup': 'Nouveau groupe',
      'voiceNote': 'Note vocale',
      'attachment': 'Piece jointe',
      'photo': 'Photo',
      'file': 'Fichier',
      'videoCall': 'Appel video',
      'callUnavailable': 'Les appels exigent la version WebRTC, voir le README',
      'close': 'Fermer',
      'ok': 'OK',
      'done': 'Termine',
      'copy': 'Copier',
      'copied': 'Copie',
      'emergencyContact': "Contact d'urgence",
      'emergencyContactBody': 'Leurs messages importants passent même pendant les heures calmes.',
      'newMessage': 'Nouveau message',
      'quietHours': 'Heures calmes',
      'quietHoursBody': "En dehors de ces heures, seuls les messages urgents et vos contacts d'urgence passent.",
      'capsuleHint': "Écrivez le message d'abord, puis choisissez quand il se déverrouille",
      'capsuleNote': "Le texte reste caché dans l'app jusqu'à ce moment. C'est un verrou d'affichage, pas encore du chiffrement à retardement.",
      'capsuleGroupUnsupported': 'Les capsules fonctionnent pour le moment en tête-à-tête',
      'capsuleHere': 'Se déverrouille quand je suis ici',
      'capsuleHereAfterDay': 'Se déverrouille après 24 h, et seulement si je suis ici',
      'capsuleHereNote': "S'ouvre dans un rayon de 200 m autour de ce point. Si l'app n'obtient pas votre position, elle reste verrouillée.",
      'capsuleNoLocation': 'La localisation est désactivée ou refusée : impossible de placer la capsule ici',
      'here': 'Ici',
      'toneGuard': 'Garde-ton',
      'toneGuardBody': "Vérifie un message sur ce téléphone avant l'envoi et propose d'attendre ou de reformuler quand il sonne agacé. Une courte liste de règles, pas une IA, et rien ne quitte le téléphone.",
      'toneGuardFlagged': "Ce message sonne agacé. Attendre 30 secondes, adoucir les mots, ou l'envoyer tel quel ?",
      'toneSendAnyway': 'Envoyer quand même',
      'toneWait': 'Attendre 30 s',
      'toneSoften': 'Adoucir mes mots',
      'toneWaiting': 'Envoi dans 30 s',
      'toneSent': 'Envoyé',
      'toneSoftened': 'Reformulé. Relisez, modifiez, puis envoyez.',
      'toneCancelled': 'Pas envoyé',
      'checkinStart': 'Lancer un check-in de sécurité',
      'checkinBody': "Si vous ne confirmez pas avant l'heure, Nabd envoie cette note aux personnes choisies.",
      'checkinNote': 'Note',
      'checkinNoteHint': 'Où vous allez, ce que vous faites',
      'checkinWho': 'Qui reçoit la note',
      'checkinConfirmBy': 'Confirmer avant',
      'checkinSafe': 'Je suis en sécurité',
      'checkinRunning': 'Check-ins en cours',
      'checkinNone': 'Aucun check-in en cours',
      'checkinStarted': 'Check-in lancé',
      'checkinOverdue': 'délai dépassé',
      'checkinNeedContact': "Ajoutez un contact d'abord, pour avoir quelqu'un à qui envoyer la note",
      'checkinRelease': "Le check-in de {name} n'a pas été confirmé avant {when}. Ce message a été envoyé automatiquement par Nabd.",
      'callIncoming': 'Appel entrant',
      'callRinging': 'Sonnerie',
      'callConnecting': 'Connexion',
      'callConnected': 'En appel',
      'callEnded': 'Appel terminé',
      'callAccept': 'Répondre',
      'callDecline': 'Refuser',
      'callEnd': 'Raccrocher',
      'callMute': 'Muet',
      'callUnmute': 'Micro',
      'callSpeaker': 'Haut-parleur',
      'callClose': 'Fermer',
      'callReasonMissed': 'Sans réponse',
      'callReasonDeclined': 'Refusé',
      'callReasonFailed': 'Connexion impossible',
      'callReasonHangup': 'Terminé',
      'callRowMissed': 'Appel manqué',
      'callRowUnanswered': 'Appel sans réponse',
      'callRowOutgoing': 'Appel sortant',
      'callRowIncoming': 'Appel entrant',
      'callRowDeclined': 'Appel refusé',
      'callRowFailed': 'Appel échoué',
      'callNoTurn': "Connexion directe seulement. Aucun relais n'est configuré : cet appel ne passera pas un réseau mobile strict.",
      'callTurnOn': 'Un relais est configuré : cet appel peut être relayé si la connexion directe échoue.',
      'callMicDenied': 'Nabd a besoin du micro pour appeler.',
      'callOneAtATime': 'Vous êtes déjà en appel.',
      'min30': '30 minutes',
      'hour1': '1 heure',
      'hour4': '4 heures',
      'hour24': '24 heures',
    },
  };

  /// Looks up [key] in this language, falling back to English.
  String t(String key) => _strings[code]?[key] ?? _strings['en']![key] ?? key;

  String get appName => t('appName');
  String get tagline => t('tagline');
  String get onboardingTitle => t('onboardingTitle');
  String get onboardingBody => t('onboardingBody');
  String get createIdentity => t('createIdentity');
  String get restoreIdentity => t('restoreIdentity');
  String get recoveryTitle => t('recoveryTitle');
  String get recoveryBody => t('recoveryBody');
  String get recoveryConfirm => t('recoveryConfirm');
  String get restoreTitle => t('restoreTitle');
  String get restoreAction => t('restoreAction');
  String get profileTitle => t('profileTitle');
  String get displayName => t('displayName');
  String get continueLabel => t('continueLabel');
  String get chats => t('chats');
  String get noChats => t('noChats');
  String get noChatsBody => t('noChatsBody');
  String get addContact => t('addContact');
  String get settings => t('settings');
  String get messageHint => t('messageHint');
  String get send => t('send');
  String get typing => t('typing');
  String get deletedMessage => t('deletedMessage');
  String get edited => t('edited');
  String get you => t('you');
  String get relayTitle => t('relayTitle');
  String get relayBody => t('relayBody');
  String get relayUrl => t('relayUrl');
  String get relaySave => t('relaySave');
  String get connectedViaRelay => t('connectedViaRelay');
  String get notConnected => t('notConnected');
  String get newChat => t('newChat');
  String get yesterday => t('yesterday');
  String capsuleLockedUntil(String when) => t('capsuleLockedUntil').replaceAll('{when}', when);
  String tomorrowAt(String time) => t('tomorrowAt').replaceAll('{time}', time);
  String weekdayName(int weekday) => t(switch (weekday) {
        DateTime.sunday => 'weekdaySun',
        DateTime.monday => 'weekdayMon',
        DateTime.tuesday => 'weekdayTue',
        DateTime.wednesday => 'weekdayWed',
        DateTime.thursday => 'weekdayThu',
        DateTime.friday => 'weekdayFri',
        _ => 'weekdaySat',
      });

  String get addContactHint => t('addContactHint');
  String get addContactOrMore => t('addContactOrMore');
  String capsuleOpensIn(String when) => t('capsuleOpensIn').replaceAll('{when}', when);
  String get unitMinutes => t('unitMinutes');
  String get unitHours => t('unitHours');
  String get unitDays => t('unitDays');

  String get relayOk => t('relayOk');
  String get relayFail => t('relayFail');

  /// What the one-tap relay check says. Every case names what happened in the
  /// terms a person can act on, instead of one grey "could not reach it".
  String relayOkProtocol(String protocol, String version) =>
      t('relayOkProtocol').replaceAll('{p}', protocol).replaceAll('{v}', version);
  String get relayFailAddress => t('relayFailAddress');
  String relayFailDns(String host) => t('relayFailDns').replaceAll('{host}', host);
  String relayFailTimeout(String host) => t('relayFailTimeout').replaceAll('{host}', host);
  String relayFailTls(String host) => t('relayFailTls').replaceAll('{host}', host);
  String relayFailHttp(int status) => t('relayFailHttp').replaceAll('{status}', '$status');
  String relayFailProtocol(int got, int want) =>
      t('relayFailProtocol').replaceAll('{got}', '$got').replaceAll('{want}', '$want');
  String get relayFailUnhealthy => t('relayFailUnhealthy');
  String relayFailNetwork(String detail) => t('relayFailNetwork').replaceAll('{detail}', detail);
  String get limitsTitle => t('limitsTitle');
  String get personas => t('personas');
  String get addPersona => t('addPersona');
  String get switchPersona => t('switchPersona');
  String get security => t('security');
  String get selfTest => t('selfTest');
  String get selfTestBody => t('selfTestBody');
  String get selfTestNotPerson => t('selfTestNotPerson');
  String get selfTestRun => t('selfTestRun');
  String get selfTestRunning => t('selfTestRunning');
  String get selfTestOffline => t('selfTestOffline');
  String selfTestSeconds(int n) => t('selfTestSeconds').replaceAll('{n}', '$n');
  String get parkedTitle => t('parkedTitle');
  String get parkedBody => t('parkedBody');
  String parkedCount(int n) => t('parkedCount').replaceAll('{n}', '$n');
  String get parkedRetry => t('parkedRetry');
  String get parkedNothing => t('parkedNothing');
  String parkedRetried(int n) => t('parkedRetried').replaceAll('{n}', '$n');

  String get appLock => t('appLock');
  String get appLockBody => t('appLockBody');
  String get duressPin => t('duressPin');
  String get duressPinBody => t('duressPinBody');
  String get enable => t('enable');
  String get disable => t('disable');
  String get setPin => t('setPin');
  String get enterPin => t('enterPin');
  String get wrongPin => t('wrongPin');
  String get unlock => t('unlock');
  String get myCode => t('myCode');
  String get myCodeBody => t('myCodeBody');
  String get pasteCode => t('pasteCode');
  String get addAction => t('addAction');
  String get invalidCode => t('invalidCode');
  String get contactAdded => t('contactAdded');
  String get messageRequests => t('messageRequests');
  String get block => t('block');
  String get unblock => t('unblock');
  String get verify => t('verify');
  String get verified => t('verified');
  String get safetyNumber => t('safetyNumber');
  String get safetyBody => t('safetyBody');
  String get backup => t('backup');
  String get backupBody => t('backupBody');
  String get backupExport => t('backupExport');
  String get backupImport => t('backupImport');
  String get disappearing => t('disappearing');
  String get off => t('off');
  String get urgent => t('urgent');
  String get important => t('important');
  String get normal => t('normal');
  String get retry => t('retry');
  String get failed => t('failed');
  String get online => t('online');
  String get offline => t('offline');
  String get mesh => t('mesh');
  String get internet => t('internet');
  String get error => t('error');
  String get cancel => t('cancel');
  String get save => t('save');
  String get delete => t('delete');
  String get deleteForEveryone => t('deleteForEveryone');
  String get edit => t('edit');
  String get reply => t('reply');
  String get forward => t('forward');
  String get forwarded => t('forwarded');
  String get pickChat => t('pickChat');
  String get react => t('react');
  String get star => t('star');
  String get unstar => t('unstar');
  String get archive => t('archive');
  String get mute => t('mute');
  String get pin => t('pin');
  String get search => t('search');
  String get searchHint => t('searchHint');
  String get noResults => t('noResults');
  String get memoryLane => t('memoryLane');
  String get onThisDay => t('onThisDay');
  String get status => t('status');
  String get checkin => t('checkin');
  String get capsule => t('capsule');
  String get unlocksIn => t('unlocksIn');
  String get locked => t('locked');
  String get settingsLanguage => t('settingsLanguage');
  String get settingsTheme => t('settingsTheme');
  String get themeSystem => t('themeSystem');
  String get themeLight => t('themeLight');
  String get themeDark => t('themeDark');
  String get about => t('about');
  String get version => t('version');
  String get openSource => t('openSource');
  String get members => t('members');
  String get group => t('group');
  String get newGroup => t('newGroup');
  String get voiceNote => t('voiceNote');
  String get attachment => t('attachment');
  String get photo => t('photo');
  String get file => t('file');
  String get call => t('call');
  String get videoCall => t('videoCall');
  String get callUnavailable => t('callUnavailable');
  String get close => t('close');
  String get ok => t('ok');
  String get done => t('done');
  String get copy => t('copy');
  String get copied => t('copied');
  String get emergencyContact => t('emergencyContact');
  String get emergencyContactBody => t('emergencyContactBody');
  String get newMessage => t('newMessage');
  String get quietHours => t('quietHours');
  String get quietHoursBody => t('quietHoursBody');
  String get capsuleHint => t('capsuleHint');
  String get capsuleNote => t('capsuleNote');
  String get capsuleGroupUnsupported => t('capsuleGroupUnsupported');
  String get capsuleHere => t('capsuleHere');
  String get capsuleHereAfterDay => t('capsuleHereAfterDay');
  String get capsuleHereNote => t('capsuleHereNote');
  String get capsuleNoLocation => t('capsuleNoLocation');
  String get here => t('here');
  String get toneGuard => t('toneGuard');
  String get toneGuardBody => t('toneGuardBody');
  String get toneGuardFlagged => t('toneGuardFlagged');
  String get toneSendAnyway => t('toneSendAnyway');
  String get toneWait => t('toneWait');
  String get toneSoften => t('toneSoften');
  String get toneWaiting => t('toneWaiting');
  String get toneSent => t('toneSent');
  String get toneSoftened => t('toneSoftened');
  String get toneCancelled => t('toneCancelled');
  String get checkinStart => t('checkinStart');
  String get checkinBody => t('checkinBody');
  String get checkinNote => t('checkinNote');
  String get checkinNoteHint => t('checkinNoteHint');
  String get checkinWho => t('checkinWho');
  String get checkinConfirmBy => t('checkinConfirmBy');
  String get checkinSafe => t('checkinSafe');
  String get checkinRunning => t('checkinRunning');
  String get checkinNone => t('checkinNone');
  String get checkinStarted => t('checkinStarted');
  String get checkinOverdue => t('checkinOverdue');
  String get checkinNeedContact => t('checkinNeedContact');

  /// The one line a released check-in adds under the user's own note.
  String checkinRelease(String name, String when) =>
      t('checkinRelease').replaceAll('{name}', name).replaceAll('{when}', when);

  String get callIncoming => t('callIncoming');
  String get callRinging => t('callRinging');
  String get callConnecting => t('callConnecting');
  String get callConnected => t('callConnected');
  String get callEnded => t('callEnded');
  String get callAccept => t('callAccept');
  String get callDecline => t('callDecline');
  String get callEnd => t('callEnd');
  String get callMute => t('callMute');
  String get callUnmute => t('callUnmute');
  String get callSpeaker => t('callSpeaker');
  String get callClose => t('callClose');
  String get callReasonMissed => t('callReasonMissed');
  String get callReasonDeclined => t('callReasonDeclined');
  String get callReasonFailed => t('callReasonFailed');
  String get callReasonHangup => t('callReasonHangup');
  String get callRowMissed => t('callRowMissed');
  String get callRowUnanswered => t('callRowUnanswered');
  String get callRowOutgoing => t('callRowOutgoing');
  String get callRowIncoming => t('callRowIncoming');
  String get callRowDeclined => t('callRowDeclined');
  String get callRowFailed => t('callRowFailed');
  String get callNoTurn => t('callNoTurn');
  String get callTurnOn => t('callTurnOn');
  String get callMicDenied => t('callMicDenied');
  String get callOneAtATime => t('callOneAtATime');
}
