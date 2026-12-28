-dontwarn com.google.mlkit.vision.text.**
-dontwarn com.gemalto.jp2.**
-dontwarn org.bouncycastle.**

# The video library must stay whole, or release builds can lose parts that joining needs.
-keep class androidx.media3.common.** { *; }
-keep class androidx.media3.effect.** { *; }
-keep class androidx.media3.transformer.** { *; }
