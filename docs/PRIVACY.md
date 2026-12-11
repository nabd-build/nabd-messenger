# Privacy policy

Nabd is a messenger that keeps as little as possible, and this page says exactly
what that means. It describes the app as it is built today.

Last updated: 10 December 2026.

## What stays on your phone

Your identity keys, your twelve recovery words, your contacts, your chats,
attachments, voice notes and capsules all live in an encrypted database on your
device. They are not uploaded anywhere. If you uninstall the app, they are gone
unless you made a backup.

## What the relay receives

Nabd sends messages through a relay so a phone can reach another phone when the
two are not online at the same time. For each message the relay holds:

- the encrypted message itself, which it cannot read;
- the sender's and the recipient's public identity keys;
- a message identifier, a creation time and an expiry time.

It also holds, for each identity, the public prekey bundle other people need to
start a conversation, and a hashed session token.

That is all. The relay does not receive your name, your phone number, your email
address, your contacts, your location history, your message history, or any
identifier for your device. Envelopes and attachments are deleted when their
expiry passes, and the relay keeps no copy afterwards.

## What we never collect

- No analytics, no usage statistics, no crash reporting service.
- No advertising and no advertising identifier.
- No trackers and no third-party SDKs that collect data.
- No account, so there is nothing to sign up for and nothing to breach.

## Location

Location is used in one feature only: place capsules, where a message stays
sealed until the recipient is near a place you chose. The distance is calculated
on the receiving phone. The relay is never sent your location.

## Permissions, and why each exists

- Internet and network state: to reach the relay.
- Notifications: to tell you a message arrived.
- Microphone: to record a voice note, only while you are recording one.
- Camera: to scan a contact's code, only when you open the scanner.
- Location: for place capsules, only when you use one.

## Children

Nabd is not directed at children under 13 and collects no personal information
from anyone.

## Your control

Deleting a chat deletes it from your phone. Uninstalling the app removes
everything it stored. Messages you already sent may still be held by the relay
until their expiry passes, and by the recipient's phone, which is how any
messenger works.

## Open source

The app, the relay and the tests are public. Anyone can check these statements
against the code.

## Contact

Open an issue in the repository: <https://github.com/nabd-build/nabd-messenger>

---

# سياسة الخصوصية

نبض مراسل يحتفظ بأقل ما يمكن، وهذه الصفحة تقول بالضبط ماذا يعني ذلك. وهي تصف
التطبيق كما هو مبني اليوم.

آخر تحديث: ١٠ ديسمبر ٢٠٢٦.

## ما يبقى على هاتفك

مفاتيح هويتك، وكلماتك الاثنتا عشرة، وجهات اتصالك، ومحادثاتك، ومرفقاتك،
ورسائلك الصوتية، وكبسولاتك: كلها في قاعدة بيانات مشفّرة على جهازك، ولا تُرفع إلى
أي مكان. إن حذفت التطبيق اختفت، إلا إذا كنت قد أخذت نسخة احتياطية.

## ما يستقبله الخادم

يرسل نبض الرسائل عبر خادم حتى يصل هاتف إلى هاتف آخر وهما غير متصلين في الوقت
نفسه. ولكل رسالة يحتفظ الخادم بما يلي:

- الرسالة المشفّرة نفسها، ولا يستطيع قراءتها؛
- مفاتيح الهوية العلنية للمرسل والمستلم؛
- معرّف الرسالة ووقت إنشائها ووقت انتهاء صلاحيتها.

ويحتفظ أيضاً، لكل هوية، بحزمة المفاتيح العلنية التي يحتاجها الآخرون لبدء
محادثة، وبرمز جلسة مُجزّأ.

هذا كل شيء. لا يستقبل الخادم اسمك، ولا رقم هاتفك، ولا بريدك، ولا جهات اتصالك،
ولا سجل مواقعك، ولا سجل محادثاتك، ولا أي معرّف لجهازك. وتُحذف الرسائل والمرفقات
عند انتهاء صلاحيتها، ولا يحتفظ الخادم بنسخة بعد ذلك.

## ما لا نجمعه أبداً

- لا تحليلات، ولا إحصاءات استخدام، ولا خدمة لتقارير الأعطال.
- لا إعلانات ولا معرّف إعلاني.
- لا متتبعات ولا حزم طرف ثالث تجمع بيانات.
- لا حساب، فلا شيء للتسجيل ولا شيء يُخترق.

## الموقع

يُستخدم الموقع في ميزة واحدة: كبسولات المكان، حيث تبقى الرسالة مغلقة حتى يقترب
المستلم من مكان اخترته. وتُحسب المسافة على هاتف المستلم، ولا يُرسل موقعك إلى
الخادم أبداً.

## الأذونات وسبب كل واحد منها

- الإنترنت وحالة الشبكة: للوصول إلى الخادم.
- الإشعارات: لإخبارك بوصول رسالة.
- الميكروفون: لتسجيل رسالة صوتية، أثناء التسجيل فقط.
- الكاميرا: لمسح رمز جهة اتصال، عند فتح الماسح فقط.
- الموقع: لكبسولات المكان، عند استخدامها فقط.

## الأطفال

نبض غير موجّه إلى من هم دون الثالثة عشرة، ولا يجمع معلومات شخصية من أي أحد.

## تحكّمك

حذف المحادثة يحذفها من هاتفك، وحذف التطبيق يزيل كل ما خزّنه. أما الرسائل التي
أرسلتها فقد تبقى على الخادم حتى انتهاء صلاحيتها، وعلى هاتف المستلم، وهكذا يعمل
أي مراسل.

## مفتوح المصدر

التطبيق والخادم والاختبارات علنية، ويمكن لأي أحد التحقق من هذه العبارات في
الشيفرة.

## التواصل

افتح مسألة في المستودع: <https://github.com/nabd-build/nabd-messenger>
