# zill: WireGuard + klaxon يعتمدون على أسماء الكلاسات (JNI / reflection)
-keep class kotlin.Metadata { *; }
-keep class kotlin.reflect.** { *; }
-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod
-keepclasseswithmembernames class * { native <methods>; }
-dontwarn kotlin.reflect.**
# Room/WorkManager (google_mobile_ads) ينشئ قاعدة البيانات بالـreflection
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.** { *; }
-keep class androidx.room.** { *; }
-dontwarn androidx.room.**

# sing-box libbox (gomobile)
-keep class io.nekohasekai.libbox.** { *; }
-keep class go.** { *; }
-dontwarn io.nekohasekai.libbox.**
