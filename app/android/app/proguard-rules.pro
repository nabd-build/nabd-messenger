# Nabd keeps its release build small without breaking the plugins it uses.

-keep class io.flutter.** { *; }
-keep class net.sqlcipher.** { *; }
-keep class com.google.android.gms.** { *; }
-dontwarn org.bouncycastle.**

# Flutter's embedding references Play Core for deferred components even when the
# app does not use them. R8 reports those as missing classes and fails the
# release build, so they are warned away rather than kept.
-dontwarn com.google.android.play.core.**
-dontwarn io.flutter.embedding.engine.deferredcomponents.**
