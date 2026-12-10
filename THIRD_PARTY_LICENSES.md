# Third-party licenses

Nabd itself is Apache-2.0. It depends only on free and open-source software.
This list is generated from `app/pubspec.lock` and `server/go.sum`; the license
of each project is named, and the full text ships with the package.

## Flutter client (Dart)

- `args`
- `async`
- `boolean_selector`
- `characters`
- `clock`
- `code_assets`
- `collection`
- `crypto`
- `cryptography`
- `cupertino_icons`
- `cupertino_ui`
- `fake_async`
- `ffi`
- `ffi_leak_tracker`
- `file`
- `fixnum`
- `flutter_lints`
- `flutter_riverpod`
- `flutter_secure_storage`
- `flutter_secure_storage_darwin`
- `flutter_secure_storage_linux`
- `flutter_secure_storage_platform_interface`
- `flutter_secure_storage_web`
- `flutter_secure_storage_windows`
- `hooks`
- `http`
- `http_parser`
- `intl`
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
- `objective_c`
- `package_config`
- `path`
- `path_provider`
- `path_provider_android`
- `path_provider_foundation`
- `path_provider_linux`
- `path_provider_platform_interface`
- `path_provider_windows`
- `platform`
- `plugin_platform_interface`
- `pub_semver`
- `qr`
- `qr_flutter`
- `record_use`
- `riverpod`
- `shared_preferences`
- `shared_preferences_android`
- `shared_preferences_foundation`
- `shared_preferences_linux`
- `shared_preferences_platform_interface`
- `shared_preferences_web`
- `shared_preferences_windows`
- `source_span`
- `sqflite_common`
- `sqflite_sqlcipher`
- `stack_trace`
- `state_notifier`
- `stream_channel`
- `string_scanner`
- `synchronized`
- `term_glyph`
- `test_api`
- `typed_data`
- `uuid`
- `vector_math`
- `vm_service`
- `web`
- `web_socket`
- `web_socket_channel`
- `win32`
- `xdg_directories`
- `yaml`

Each package above is under a permissive license (Apache-2.0, BSD-3-Clause, MIT
or similar) as declared in its own `LICENSE` file. The notable ones:

- `cryptography` - Apache-2.0. ChaCha20-Poly1305, HKDF, Ed25519, X25519.
- `crypto` - BSD-3-Clause. SHA-256.
- `sqflite_sqlcipher` - BSD-2-Clause wrapper around SQLCipher (BSD-style, Zetetic).
- `flutter_riverpod` - MIT.
- `web_socket_channel` - BSD-3-Clause.

## Relay server (Go)

- `modernc.org/sqlite` - BSD-3-Clause. Pure-Go SQLite, no CGO.
- `github.com/gorilla/websocket` - BSD-2-Clause.

The full text of every dependency's license is available from the module cache
(`go mod download -x`) and from pub.dev for the Dart packages. CI installs from
`pubspec.lock` and `go.sum`, so the set is reproducible.
