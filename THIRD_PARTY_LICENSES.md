# Third-party licenses

Nabd itself is Apache-2.0. It depends only on free and open-source software.
This list is generated from `app/pubspec.lock` and `server/go.sum`; the license
of each project is named, and the full text ships with the package.

## Flutter client (Dart)

- `android_file_picker`
- `args`
- `async`
- `boolean_selector`
- `characters`
- `clock`
- `code_assets`
- `collection`
- `cross_file`
- `crypto`
- `cryptography`
- `cupertino_icons`
- `cupertino_ui`
- `dbus`
- `fake_async`
- `ffi`
- `ffi_leak_tracker`
- `file`
- `file_picker`
- `file_picker_darwin`
- `file_picker_linux`
- `file_picker_platform_interface`
- `file_picker_web`
- `fixnum`
- `flutter`
- `flutter_driver`
- `flutter_lints`
- `flutter_local_notifications`
- `flutter_local_notifications_linux`
- `flutter_local_notifications_platform_interface`
- `flutter_local_notifications_web`
- `flutter_local_notifications_windows`
- `flutter_localizations`
- `flutter_riverpod`
- `flutter_secure_storage`
- `flutter_secure_storage_darwin`
- `flutter_secure_storage_linux`
- `flutter_secure_storage_platform_interface`
- `flutter_secure_storage_web`
- `flutter_secure_storage_windows`
- `flutter_test`
- `flutter_web_plugins`
- `geolocator`
- `geolocator_android`
- `geolocator_apple`
- `geolocator_linux`
- `geolocator_platform_interface`
- `geolocator_web`
- `geolocator_windows`
- `fuchsia_remote_debug_protocol`
- `glob`
- `hooks`
- `http`
- `http_parser`
- `integration_test`
- `intl`
- `just_audio`
- `jni`
- `jni_flutter`
- `jni_util`
- `leak_tracker`
- `leak_tracker_flutter_testing`
- `leak_tracker_testing`
- `lints`
- `listen`
- `logging`
- `matcher`
- `material_color_utilities`
- `material_ui`
- `meta`
- `native_toolchain_c`
- `objective_c`
- `package_config`
- `path`
- `path_provider`
- `path_provider_android`
- `path_provider_foundation`
- `path_provider_linux`
- `path_provider_platform_interface`
- `path_provider_windows`
- `petitparser`
- `platform`
- `plugin_platform_interface`
- `process`
- `pub_semver`
- `qr`
- `qr_flutter`
- `record`
- `record_use`
- `riverpod`
- `shared_preferences`
- `shared_preferences_android`
- `shared_preferences_foundation`
- `shared_preferences_linux`
- `shared_preferences_platform_interface`
- `shared_preferences_web`
- `shared_preferences_windows`
- `sky_engine`
- `source_span`
- `sqflite_common`
- `sqflite_common_ffi`
- `sqflite_sqlcipher`
- `sqlite3`
- `stack_trace`
- `state_notifier`
- `stream_channel`
- `string_scanner`
- `sync_http`
- `synchronized`
- `term_glyph`
- `test_api`
- `timezone`
- `typed_data`
- `uuid`
- `vector_math`
- `vm_service`
- `web`
- `web_socket`
- `web_socket_channel`
- `webdriver`
- `win32`
- `windows_file_picker`
- `xdg_directories`
- `xml`
- `yaml`

## Relay server (Go)

- `modernc.org/sqlite` - BSD-3-Clause. Pure-Go SQLite, no CGO.
- `github.com/gorilla/websocket` - BSD-2-Clause.

The full text of every dependency's license is available from the module cache
(`go mod download -x`) and from pub.dev for the Dart packages. CI installs from
`pubspec.lock` and `go.sum`, so the set is reproducible.

## Added for voice notes

- `record` 7.2.0 - BSD-3-Clause. Microphone capture.
- `just_audio` 0.10.6 - MIT. Playback of a decrypted note.
- `record_android`, `record_ios`, `record_linux`, `record_macos`, `record_platform_interface`, `record_web`, `record_windows` - BSD-3-Clause. Platform implementations of `record`.
- `audio_session`, `just_audio_platform_interface`, `just_audio_web` - MIT. Playback plumbing pulled in by `just_audio`.

## Added for place-locked capsules

- `geolocator` 14.2.0 - MIT. One position fix, asked for only when a place capsule needs it.
- `geolocator_android` 5.3.0, `geolocator_apple` 2.5.0, `geolocator_linux` 0.3.0, `geolocator_web` 4.2.0, `geolocator_windows` 0.3.0 - MIT. Platform implementations of `geolocator`.
- `geolocator_platform_interface` 4.5.0 - MIT. Shared interface for the implementations above.

## Added for the Arabic face the app ships

- **Noto Kufi Arabic** Regular and SemiBold, from the Noto fonts project
  (https://github.com/notofonts/arabic), bundled as `app/assets/fonts/`.
  Copyright 2010, 2012-2020 Google Inc., 2015-2020 Google LLC. Licensed under
  the SIL Open Font License, Version 1.1. The full text of that licence is at
  https://openfontlicense.org/open-font-license-official-text/ and is
  reproduced below.

```
SIL OPEN FONT LICENSE Version 1.1 - 26 February 2007

PREAMBLE
The goals of the Open Font License (OFL) are to stimulate worldwide
development of collaborative font projects, to support the font creation
efforts of academic and linguistic communities, and to provide a free and open
framework in which fonts may be shared and improved in partnership with
others.

The OFL allows the licensed fonts to be used, studied, modified and
redistributed freely as long as they are not sold by themselves. The fonts,
including any derivative works, can be bundled, embedded, redistributed and/or
sold with any software provided that any reserved names are not used by
derivative works. The fonts and derivatives, however, cannot be released under
any other type of license. The requirement for fonts to remain under this
license does not apply to any document created using the fonts or their
derivatives.

DEFINITIONS
"Font Software" refers to the set of files released by the Copyright Holder(s)
under this license and clearly marked as such. This may include source files,
build scripts and documentation.

"Reserved Font Name" refers to any names specified as such after the copyright
statement(s).

"Original Version" refers to the collection of Font Software components as
distributed by the Copyright Holder(s).

"Modified Version" refers to any derivative made by adding to, deleting, or
substituting -- in part or in whole -- any of the components of the Original
Version, by changing formats or by porting the Font Software to a new
environment.

"Author" refers to any designer, engineer, programmer, technical writer or
other person who contributed to the Font Software.

PERMISSION & CONDITIONS
Permission is hereby granted, free of charge, to any person obtaining a copy of
the Font Software, to use, study, copy, merge, embed, modify, redistribute, and
sell modified and unmodified copies of the Font Software, subject to the
following conditions:

1) Neither the Font Software nor any of its individual components, in Original
or Modified Versions, may be sold by itself.

2) Original or Modified Versions of the Font Software may be bundled,
redistributed and/or sold with any software, provided that each copy contains
the above copyright notice and this license. These can be included either as
stand-alone text files, human-readable headers or in the appropriate
machine-readable metadata fields within text or binary files as long as those
fields can be easily viewed by the user.

3) No Modified Version of the Font Software may use the Reserved Font Name(s)
unless explicit written permission is granted by the corresponding Copyright
Holder. This restriction only applies to the primary font name as presented to
the users.

4) The name(s) of the Copyright Holder(s) or the Author(s) of the Font Software
shall not be used to promote, endorse or advertise any Modified Version, except
to acknowledge the contribution(s) of the Copyright Holder(s) and the Author(s)
or with their explicit written permission.

5) The Font Software, modified or unmodified, in part or in whole, must be
distributed entirely under this license, and must not be distributed under any
other license. The requirement for fonts to remain under this license does not
apply to any document created using the Font Software.

TERMINATION
This license becomes null and void if any of the above conditions are not met.

DISCLAIMER
THE FONT SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO ANY WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT OF COPYRIGHT, PATENT,
TRADEMARK, OR OTHER RIGHT. IN NO EVENT SHALL THE COPYRIGHT HOLDER BE LIABLE FOR
ANY CLAIM, DAMAGES OR OTHER LIABILITY, INCLUDING ANY GENERAL, SPECIAL,
INDIRECT, INCIDENTAL, OR CONSEQUENTIAL DAMAGES, WHETHER IN AN ACTION OF
CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF THE USE OR INABILITY TO USE
THE FONT SOFTWARE OR FROM OTHER DEALINGS IN THE FONT SOFTWARE.
```
