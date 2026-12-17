# zill: WireGuard + klaxon يعتمدون على أسماء الكلاسات (JNI / reflection)
-keep class com.wireguard.** { *; }
-keep class billion.group.wireguard_flutter.** { *; }
-keep class com.beust.klaxon.** { *; }
-keep class kotlin.Metadata { *; }
-keep class kotlin.reflect.** { *; }
-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod
-keepclasseswithmembernames class * { native <methods>; }
-dontwarn com.wireguard.**
-dontwarn com.beust.klaxon.**
-dontwarn kotlin.reflect.**
# Room/WorkManager (google_mobile_ads) ينشئ قاعدة البيانات بالـreflection
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.** { *; }
-keep class androidx.room.** { *; }
-dontwarn androidx.room.**
