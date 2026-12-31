package com.pindofuture.pindo_future_mobile

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log

/**
 * The ring and vibration a teacher gets when a student raises a hand.
 *
 * It plays on the call's own path (USAGE_VOICE_COMMUNICATION): the same speaker or headset and the
 * same volume as the students' voices, cancelled from the microphone like them, and without taking
 * the audio focus from the class.
 */
class ClassAlert(private val context: Context) {
    private var player: MediaPlayer? = null

    fun ring() {
        try {
            release()
            val attributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val session = (context.getSystemService(Context.AUDIO_SERVICE) as AudioManager).generateAudioSessionId()
            player = MediaPlayer.create(context, R.raw.hand_raised, attributes, session)?.apply {
                setOnCompletionListener { this@ClassAlert.release() }
                start()
            }
        } catch (e: Exception) {
            Log.w("ClassAlert", "Could not play the raised-hand ring", e)
        }
        vibrate()
    }

    fun release() {
        player?.release()
        player = null
    }

    private fun vibrate() {
        try {
            val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }
            val pattern = longArrayOf(0, 250, 150, 250)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator.vibrate(VibrationEffect.createWaveform(pattern, -1))
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(pattern, -1)
            }
        } catch (e: Exception) {
            Log.w("ClassAlert", "Could not vibrate", e)
        }
    }
}
