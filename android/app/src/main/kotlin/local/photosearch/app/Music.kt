package local.photosearch.app

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer

/** Soft background music for the full-screen stories; one track, looping. */
object Music {
    private var player: MediaPlayer? = null
    private var playing: String? = null

    @Synchronized fun set(ctx: Context, asset: String?, on: Boolean) {
        if (!on || asset == null) { stop(); return }
        if (playing == asset && player != null) { player?.start(); return }
        stop()
        try {
            val fd = ctx.assets.openFd("flutter_assets/$asset")
            val p = MediaPlayer()
            p.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
            )
            p.setDataSource(fd.fileDescriptor, fd.startOffset, fd.length)
            fd.close()
            p.isLooping = true
            p.setVolume(0.55f, 0.55f)
            p.prepare()
            p.start()
            player = p
            playing = asset
        } catch (e: Exception) {
            stop()
        }
    }

    @Synchronized fun stop() {
        try { player?.stop() } catch (_: Exception) {}
        player?.release()
        player = null
        playing = null
    }
}
