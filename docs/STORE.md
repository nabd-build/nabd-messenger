# Store listing text

Written from what the app does, with no claim above the levels in
`docs/STATUS.md`. Anything not proven there is not in this text.

## English

**Name:** Nabd

**Short description (57 characters):**
Private messaging. No phone number, no email, no sign-up.

**Full description:**

Nabd is a messenger that asks for nothing.

No phone number. No email address. No account to create, no code to wait for. On
first launch Nabd makes a key on your phone and shows you twelve words to write
down. Those words are the only way to restore your identity, and nobody else has
a copy of them.

What it does today:
- One-to-one messages, end to end encrypted on the device before they leave it.
- Groups, with replies, reactions, edits, deletes, typing indicators and read
  receipts.
- Voice notes and photo or file attachments.
- Capsules: a message that stays sealed until a time you choose, or until the
  recipient is within a short distance of a place you choose.
- Tone Guard: an optional check that warns you before an angry message leaves,
  and holds it for thirty seconds so you can change your mind.
- A second PIN that opens a separate, empty space if you are ever forced to
  unlock your phone.
- Search, backup and restore from your twelve words.
- A self test in Settings that sends one message through your own phone, so you
  can see the app working on the device you are holding, with nobody else
  involved.

What it does not do yet, and the app will tell you the same thing:
- Voice and video calls are not built.
- Offline mesh delivery is a queue, not a radio: two phones cannot yet hand a
  message to each other without a relay.
- iOS has not been built or tested.

Privacy, in plain terms:
- No analytics, no advertising, no trackers, no third-party SDKs that collect
  anything.
- Messages are encrypted on your phone. The relay that forwards them holds
  ciphertext and nothing it can read, and it deletes what it holds when it
  expires.
- Your chats live in an encrypted database on your phone. Deleting a chat deletes
  it there.
- The self test is the honest measure of what works: if it passes on your phone,
  the whole path works on your phone.

Nabd is free and open source. The source, the test suite and a status page that
lists what is proven and what is not are all in the repository.

**Category:** Communication

**Contact email:** (the address published with the repository)

## العربية

**الاسم:** نبض

**الوصف القصير (٤٧ حرفاً):**
مراسلة خاصة: بلا رقم هاتف، بلا بريد، بلا تسجيل.

**الوصف الكامل:**

نبض مراسل لا يطلب منك شيئاً.

لا رقم هاتف، لا بريد إلكتروني، لا حساب تُنشئه ولا رمز تنتظره. عند أول تشغيل
يُنشئ نبض مفتاحاً على هاتفك ويعرض عليك اثنتي عشرة كلمة تكتبها. هذه الكلمات هي
الطريق الوحيد لاستعادة هويتك، ولا يملك أحد غيرك نسخة منها.

ما يفعله اليوم:
- رسائل فردية مشفّرة من طرف إلى طرف على الهاتف قبل أن تغادره.
- مجموعات، مع الردود والتفاعلات والتعديل والحذف ومؤشر الكتابة وإشعارات القراءة.
- رسائل صوتية ومرفقات صور وملفات.
- الكبسولات: رسالة تبقى مغلقة حتى وقت تختاره، أو حتى يقترب المستلم من مكان
  تختاره.
- حارس النبرة: فحص اختياري ينبّهك قبل أن تُرسل رسالة غاضبة، ويحتفظ بها ثلاثين
  ثانية حتى تراجع نفسك.
- رمز سري ثانٍ يفتح مساحة منفصلة فارغة إذا أُجبرت على فتح هاتفك.
- البحث والنسخ الاحتياطي والاستعادة بكلماتك الاثنتي عشرة.
- اختبار ذاتي في الإعدادات يمرّر رسالة واحدة عبر هاتفك، لترى التطبيق يعمل على
  الجهاز الذي تحمله دون أن يشاركك أحد.

ما لا يفعله بعد، والتطبيق يقول لك الشيء نفسه:
- المكالمات الصوتية والمرئية غير مبنية.
- التسليم دون اتصال بالشبكة طابور لا لاسلكي: لا يمكن بعد لهاتفين أن يتسليما
  رسالة دون خادم.
- نظام iOS لم يُبنَ ولم يُختبر.

الخصوصية بكلمات واضحة:
- لا تحليلات، لا إعلانات، لا متتبعات، ولا حزم طرف ثالث تجمع شيئاً.
- الرسائل مشفّرة على هاتفك. الخادم الذي يمرّرها يحمل نصاً مشفّراً لا يستطيع
  قراءته، ويمحو ما يحمله عند انتهاء مدته.
- محادثاتك في قاعدة بيانات مشفّرة على هاتفك. حذف المحادثة يحذفها هناك.
- الاختبار الذاتي هو المقياس الصادق: إذا نجح على هاتفك، فالمسار كامل يعمل على
  هاتفك.

نبض مجاني ومفتوح المصدر. الشيفرة والاختبارات وصفحة حالة تبيّن ما هو مُثبت وما
ليس كذلك، كلها في المستودع.
