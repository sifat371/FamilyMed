package com.familymed.familymed

import android.app.Activity
import android.content.Intent
import android.speech.tts.TextToSpeech
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/** Reads a text aloud with the phone's own voice, and opens the phone's "send with" list. */
class PhoneActions(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private var voice: TextToSpeech? = null
    private var ready = false
    private val waiting = mutableListOf<() -> Unit>()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canSpeak" -> whenReady {
                result.success(ready && locale(call.arguments as String) != null)
            }
            "speak" -> whenReady {
                val locale = locale(call.argument<String>("language")!!)
                if (ready && locale != null) {
                    voice?.language = locale
                    voice?.setSpeechRate(0.85f)
                    voice?.speak(call.argument<String>("text"), TextToSpeech.QUEUE_FLUSH, null, "medicine")
                }
                result.success(null)
            }
            "stop" -> {
                voice?.stop()
                result.success(null)
            }
            "sendText" -> {
                val send = Intent(Intent.ACTION_SEND)
                    .setType("text/plain")
                    .putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                activity.startActivity(Intent.createChooser(send, null))
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun close() {
        voice?.shutdown()
        voice = null
    }

    /** The voice starts in the background; questions asked meanwhile wait for it. */
    private fun whenReady(action: () -> Unit) {
        if (voice != null && waiting.isEmpty()) return action()
        waiting += action
        if (voice != null) return
        voice = TextToSpeech(activity.applicationContext) { status ->
            activity.runOnUiThread {
                ready = status == TextToSpeech.SUCCESS
                val asked = waiting.toList()
                waiting.clear()
                asked.forEach { it() }
            }
        }
    }

    private fun locale(language: String): Locale? {
        val wanted = if (language == "bn") {
            listOf(Locale("bn", "BD"), Locale("bn", "IN"))
        } else {
            listOf(Locale.UK, Locale.US)
        }
        return wanted.firstOrNull {
            (voice?.isLanguageAvailable(it) ?: TextToSpeech.LANG_NOT_SUPPORTED) >=
                TextToSpeech.LANG_AVAILABLE
        }
    }
}
