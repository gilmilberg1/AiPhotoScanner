# Code shrinking only removes code nothing uses. Names stay as they are, so
# anything found by name at run time (JNI, Flutter, WorkManager) still works.
-dontobfuscate
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod
# ONNX Runtime's native code calls back into these classes by name.
-keep class ai.onnxruntime.** { *; }
# The app's own code: method channels, workers, services and receivers.
-keep class local.photosearch.app.** { *; }
-dontwarn ai.onnxruntime.**
-dontwarn com.google.android.play.core.**
