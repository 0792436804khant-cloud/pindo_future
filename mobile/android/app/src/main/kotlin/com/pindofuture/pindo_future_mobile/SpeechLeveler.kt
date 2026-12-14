package com.pindofuture.pindo_future_mobile

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Brings the teacher's voice to a normal listening level in the recording.
 *
 * The recorder gets the microphone as the device delivers it, before any gain control, and some
 * tablets deliver speech 30 dB too quiet. The gain follows speech only: it holds still between
 * sentences, so it does not pump up the noise of the room. Output has the same length as the input.
 */
internal class SpeechLeveler(private val sampleRate: Int) {
    private val frame = sampleRate / 100

    // High-pass filter: desk bumps and hum must not be amplified, nor counted as speech.
    private val b0: Double
    private val b1: Double
    private val a1: Double
    private val a2: Double
    private var x1 = 0.0
    private var x2 = 0.0
    private var y1 = 0.0
    private var y2 = 0.0

    private var floorDb = Double.NaN
    private var speechDb = Double.NaN
    private var gainDb = 0.0
    private var lastGain = 1.0

    init {
        val w = 2 * PI * HIGH_PASS_HZ / sampleRate
        val alpha = sin(w) / sqrt(2.0)
        val a0 = 1 + alpha
        b0 = (1 + cos(w)) / 2 / a0
        b1 = -(1 + cos(w)) / a0
        a1 = -2 * cos(w) / a0
        a2 = (1 - alpha) / a0
    }

    fun process(input: ShortArray): ShortArray {
        val out = ShortArray(input.size)
        var from = 0
        while (from < input.size) {
            val to = min(from + frame, input.size)
            level(input, out, from, to)
            from = to
        }
        return out
    }

    private fun level(input: ShortArray, out: ShortArray, from: Int, to: Int) {
        val size = to - from
        val samples = DoubleArray(size)
        var energy = 0.0
        var peak = 0.0
        for (i in 0 until size) {
            val x = input[from + i] / 32768.0
            val y = b0 * x + b1 * x1 + b0 * x2 - a1 * y1 - a2 * y2
            x2 = x1
            x1 = x
            y2 = y1
            y1 = y
            samples[i] = y
            energy += y * y
            peak = max(peak, abs(y))
        }
        follow(10 * log10(energy / size + 1e-12), size.toDouble() / sampleRate)

        var gain = 10.0.pow(gainDb / 20)
        if (peak * gain > CEILING) gain = CEILING / peak
        // A short ramp to the new gain, so that a change is never heard as a click.
        val ramp = min(size, sampleRate / 500)
        for (i in 0 until size) {
            val g = if (i < ramp) lastGain + (gain - lastGain) * (i + 1) / ramp else gain
            out[from + i] = (samples[i] * g).coerceIn(-CEILING, CEILING).times(32767).toInt().toShort()
        }
        lastGain = gain
    }

    private fun follow(db: Double, seconds: Double) {
        // Some devices send pure silence between words: that says nothing about the room.
        if (db < DIGITAL_SILENCE_DB) return
        floorDb = when {
            floorDb.isNaN() -> db
            db < floorDb -> floorDb + (db - floorDb) * min(1.0, seconds / 0.1)
            else -> min(db, floorDb + FLOOR_RISE_DB_PER_S * seconds)
        }
        // The room got noisier: give way even when nobody speaks.
        val most = max(0.0, LOUDEST_NOISE_DB - floorDb)
        if (gainDb > most) gainDb = max(most, gainDb - NOISE_DOWN_DB_PER_S * seconds)
        if (db < max(floorDb + SPEECH_OVER_FLOOR_DB, QUIETEST_SPEECH_DB)) return

        speechDb = when {
            speechDb.isNaN() -> db
            db > speechDb -> speechDb + (db - speechDb) * min(1.0, seconds / 0.15)
            else -> speechDb + (db - speechDb) * min(1.0, seconds / 2.5)
        }
        val wanted = min(TARGET_DB - speechDb, most).coerceIn(MIN_GAIN_DB, MAX_GAIN_DB)
        gainDb += (wanted - gainDb).coerceIn(-GAIN_DOWN_DB_PER_S * seconds, GAIN_UP_DB_PER_S * seconds)
    }

    private companion object {
        const val HIGH_PASS_HZ = 90.0
        const val TARGET_DB = -18.0
        const val MIN_GAIN_DB = -6.0
        const val MAX_GAIN_DB = 40.0
        const val LOUDEST_NOISE_DB = -34.0
        const val DIGITAL_SILENCE_DB = -85.0
        const val QUIETEST_SPEECH_DB = -66.0
        const val SPEECH_OVER_FLOOR_DB = 9.0
        const val FLOOR_RISE_DB_PER_S = 2.0
        const val NOISE_DOWN_DB_PER_S = 10.0
        const val GAIN_UP_DB_PER_S = 40.0
        const val GAIN_DOWN_DB_PER_S = 80.0
        const val CEILING = 0.89
    }
}
