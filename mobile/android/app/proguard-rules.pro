# flutter_local_notifications stores scheduled reminders as JSON via Gson, so
# the classes and generic signatures it reflects on must survive shrinking.
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-keepattributes Signature,*Annotation*,EnclosingMethod

# google_mlkit_text_recognition references optional script-specific recognizer
# packages that the app does not bundle. Latin text recognition is what is used.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
-keep class com.google.mlkit.vision.text.** { *; }

# ML Kit finds its start-up registrars by name in the manifest and creates them
# by reflection. Without their constructors the release app crashes on launch,
# which no debug build or unit test shows.
-keep class * implements com.google.firebase.components.ComponentRegistrar {
    <init>();
}
