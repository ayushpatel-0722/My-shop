# Flutter & Plugin Release R8/ProGuard Rules

# Keep Flutter wrapper classes
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# Strip verbose/debug/info Android logs in release builds
-assumenosideeffects class android.util.Log {
    public static boolean isLoggable(java.lang.String, int);
    public static int v(...);
    public static int d(...);
    public static int i(...);
}

# Play Core / Deferred components (optional Flutter dependency)
-dontwarn com.google.android.play.core.**

# Google Sign-In / Play Services / Firebase
-keepattributes *Annotation*
-keepattributes Signature,InnerClasses,EnclosingMethod
-dontwarn com.google.firebase.**
-dontwarn com.google.android.gms.**

# Mobile Scanner / MLKit / CameraX
-keep class com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**
