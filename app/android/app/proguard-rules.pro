# Nabd keeps its release build small without breaking the plugins it uses.
-keep class io.flutter.** { *; }
-keep class net.sqlcipher.** { *; }
-keep class com.google.android.gms.** { *; }
-dontwarn org.bouncycastle.**
