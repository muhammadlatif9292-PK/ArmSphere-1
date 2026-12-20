# ArmSphere Production Proguard & R8 Configuration

# Flutter Framework & Plugins
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# AndroidX Biometric & Security (local_auth)
-keep class androidx.biometric.** { *; }
-keep class androidx.security.crypto.** { *; }

# Stripe Android SDK
-dontwarn com.stripe.android.**
-keep class com.stripe.android.** { *; }

# Core Desugaring & JSON Serialization
-keepattributes *Annotation*
-keepattributes Signature
-keepattributes InnerClasses
-keepattributes EnclosingMethod

# Google Tink & Secure Storage
-keep class com.google.crypto.tink.** { *; }
-dontwarn com.google.crypto.tink.**
-dontwarn okhttp3.**
-dontwarn okio.**

# Play Core & Flutter Deferred Components (SplitCompat)
-dontwarn com.google.android.play.core.**

# Mobile Scanner (AndroidX CameraX & Google ML Kit Barcode Scanning)
-keep class androidx.camera.** { *; }
-dontwarn androidx.camera.**
-keep class com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**
-keep class com.google.android.gms.internal.mlkit_vision_barcode.** { *; }
-dontwarn com.google.android.gms.internal.mlkit_vision_barcode.**
-keep class com.google.mlkit.vision.text.** { *; }
-dontwarn com.google.mlkit.vision.text.**
-keep class com.google.android.gms.internal.mlkit_vision_text_common.** { *; }
-dontwarn com.google.android.gms.internal.mlkit_vision_text_common.**

# Permission Handler & Mobile Scanner Plugin Bridges
-keep class com.baseflow.permissionhandler.** { *; }
-dontwarn com.baseflow.permissionhandler.**
-keep class dev.steenbakker.mobile_scanner.** { *; }
-dontwarn dev.steenbakker.mobile_scanner.**
