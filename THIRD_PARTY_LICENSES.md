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
