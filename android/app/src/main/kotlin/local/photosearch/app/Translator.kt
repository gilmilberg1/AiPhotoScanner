package local.photosearch.app

import com.google.android.gms.tasks.Tasks
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.TranslateRemoteModel
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.TranslatorOptions
import java.util.concurrent.TimeUnit

/**
 * Hebrew to English with Google ML Kit. The language pack (about 30 MB) is
 * downloaded once; after that translation runs on the phone, offline.
 */
object Translator {
    private val client by lazy {
        Translation.getClient(
            TranslatorOptions.Builder()
                .setSourceLanguage(TranslateLanguage.HEBREW)
                .setTargetLanguage(TranslateLanguage.ENGLISH)
                .build()
        )
    }

    /** Starts the one-time download in the background, if needed. */
    fun prepare() {
        try { client.downloadModelIfNeeded(DownloadConditions.Builder().build()) } catch (_: Exception) {}
    }

    /** Blocking; call off the main thread. */
    fun ready(): Boolean = try {
        Tasks.await(
            RemoteModelManager.getInstance()
                .isModelDownloaded(TranslateRemoteModel.Builder(TranslateLanguage.HEBREW).build()),
            5, TimeUnit.SECONDS,
        ) == true
    } catch (_: Exception) { false }

    /** Blocking; call off the main thread. */
    fun translate(text: String): String {
        Tasks.await(client.downloadModelIfNeeded(DownloadConditions.Builder().build()), 90, TimeUnit.SECONDS)
        return Tasks.await(client.translate(text), 20, TimeUnit.SECONDS)
    }
}
