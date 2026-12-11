# Getting Nabd on Google Play

Everything here is either something the build does itself or a step only the
account holder can run in Play Console. Costs and requirements are quoted from
Google's own pages, with the URL next to each.

## What the store requires, and where the app stands

| Requirement | What Google says | Where Nabd stands |
| --- | --- | --- |
| Target API level | New apps and app updates must target Android 16 (API 36) from 31 August 2026 | Already there: the shipped build declares `targetSdkVersion 36` |
| 64-bit | Apps with native code must ship a 64-bit build | `arm64-v8a` is built and shipped, alongside `armeabi-v7a` |
| Format | Play accepts Android App Bundles, not plain APKs | `play-bundle.yml` builds and verifies a signed `.aab` |
| Minimum SDK | No floor from Google; the libraries set it | `minSdk 24` (Android 7.0), which is 99.5% of active devices and the floor AndroidX requires since July 2026 |

Sources: <https://developer.android.com/google/play/requirements/target-sdk>,
<https://apilevels.com/>.

## What the bundle does to the signing key

Play App Signing holds the key that signs what users install. What we upload is
signed with an **upload key**, and that is the role our keystore takes on from
the first upload onwards.

- Nothing about the key changes before the first upload. It must be the same key
  on every upload forever, which is why its backup matters twice now.
- The certificate users see will be Google's, not ours. `91:CA:59:33:...` stops
  being the signature on installed copies.
- A build installed from Play cannot be updated by a sideloaded APK, and the
  reverse is also true. A phone carrying a sideloaded build has to uninstall once
  before installing from Play. After that, updates are Play's job.
- If the upload key is ever lost, Play can reset it through account recovery.
  That is a slower, riskier path than having the backup, not a substitute.

## Steps only the account holder can do

In order. Nothing here is done by an agent.

1. **Play Console account.** US$25 one-time registration fee, paid by credit or
   debit card (no prepaid cards), a Google account, identity verification with
   name and address, and a phone number. Source:
   <https://support.google.com/googleplay/android-developer/answer/6112435>
2. **Account type: personal.** Personal accounts created after 13 November 2023
   must run a closed test with at least 12 testers opted in continuously for 14
   days before production access is granted. Source:
   <https://support.google.com/googleplay/android-developer/answer/14151465>
   An organization account avoids the tester rule but needs a D-U-N-S number.
3. **Accept Play App Signing.** Free. This is where the upload key gets bound.
4. **App setup**, all free: content rating questionnaire, target audience, ads
   declaration (Nabd has none), data safety form, privacy policy URL, app access
   instructions ("no account or login; messaging needs two devices").
5. **Internal testing upload** of the `.aab`, then the closed test with 12
   testers for 14 days, then apply for production.

## Data safety, from what the code actually does

The relay stores, for each identity: the identity public key, its prekey bundle,
a session token hash, and envelopes and blobs with a creation time and an expiry.
It never sees plaintext, contacts, message history, or anything about the device.

- Collected: message content is **encrypted on the device** before it leaves;
  the relay holds ciphertext plus the sender and recipient identity keys and
  timestamps.
- Not collected: name, email, phone number, contacts, location history, usage
  analytics, advertising identifiers, crash logs. There is no analytics SDK, no
  ad SDK and no tracker in the build.
- Location: used only when a place capsule is created, and only to compute the
  distance on the receiving device; not sent to the relay as a location.
- Sharing: nothing is shared with third parties.
- Deletion: deleting a chat deletes it locally; envelopes expire from the relay
  automatically (TTL), and nothing on the relay survives its expiry.
- Security: content is encrypted in transit and end to end; the local database is
  encrypted with SQLCipher.

## Policy points to state plainly, not to hide

- **Duress PIN and the decoy space.** Play's Deceptive Behavior policy looks at
  features that hide what an app is doing. Nabd's decoy is described in the store
  listing and in the app itself, as a safety feature for someone forced to unlock
  a phone. The listing will say so in one sentence rather than leave a reviewer to
  discover it.
- **Location permission.** Used for place-locked capsules only. The listing says
  what it is for and the app asks only when the feature is used.
- **Encrypted messaging.** Allowed, but the listing must not claim a security
  guarantee the app cannot keep. Levels in `docs/STATUS.md` are the ceiling for
  what the listing may say.

## What the build produces

- `play-bundle.yml`: signed `.aab`, `jarsigner -verify` clean, both ABIs carrying
  `libapp.so` and `libsqlcipher.so`, uploaded as a workflow artifact.
- `release.yml`: signed per-ABI and universal APKs for the people who install
  outside Play, on the same key.

Levels: the bundle job is L2 once it has run green in Actions (it proves the
artifact is buildable, signed and complete, not that Play accepts it). Nothing in
this document is L3 until the app is installed from Play on a real phone.
