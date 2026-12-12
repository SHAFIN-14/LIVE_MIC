package com.livemic.live_mic

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tanh

/**
 * Real-time zero-allocation DSP processor running inside the urgent audio thread.
 *
 * Processing pipeline:
 * 1. DC offset removal (~15 Hz 1-pole HPF)
 * 2. 90 Hz 2nd-order Butterworth High-Pass Filter (cuts handling rumble & low boom)
 * 3. Smooth soft-knee Noise Gate (active when Noise Suppression is enabled)
 * 4. Adaptive Anti-Feedback Notch Filters + Runaway Loop Guard (when Anti-Feedback is enabled)
 * 5. Smoothed Preamp Gain + Mute fade + C1-smooth Soft-Knee Brickwall Limiter
 */
class AudioDspProcessor {
    @Volatile var gain: Float = 1.0f
    @Volatile var muted: Boolean = false
    @Volatile var noiseSuppressionEnabled: Boolean = true
    @Volatile var antiFeedbackEnabled: Boolean = true

    private var sampleRate: Int = 48000

    // DC blocker state
    private var dcPrevX: Float = 0f
    private var dcPrevY: Float = 0f

    // 90 Hz Butterworth HPF coefficients & state (Direct Form II Transposed)
    private var hpB0: Float = 1f
    private var hpB1: Float = 0f
    private var hpB2: Float = 0f
    private var hpA1: Float = 0f
    private var hpA2: Float = 0f
    private var hpZ1: Float = 0f
    private var hpZ2: Float = 0f

    // Smooth noise gate state
    private var env: Float = 0f
    private var gateGain: Float = 1f
    private var envAttackCoeff: Float = 0f
    private var envReleaseCoeff: Float = 0f
    private var gateAttackCoeff: Float = 0f
    private var gateReleaseCoeff: Float = 0f

    // Smoothed gain & mute ramp
    private var currentGain: Float = 1f
    private var gainRampCoeff: Float = 0f

    // Anti-feedback loop energy guard
    private var sustainedEnergy: Float = 0f
    private var feedbackDuckGain: Float = 1f

    // 256-point FFT howling detector (pre-allocated)
    private val fftSize = 256
    private val fftRing = FloatArray(fftSize)
    private var fftWriteIdx = 0
    private val fftReal = FloatArray(fftSize)
    private val fftImag = FloatArray(fftSize)
    private val fftMag = FloatArray(fftSize / 2)
    private val hannWindow = FloatArray(fftSize)
    private val bitRev = IntArray(fftSize)
    private val cosTable = FloatArray(fftSize / 2)
    private val sinTable = FloatArray(fftSize / 2)

    private var candidateBin = -1
    private var candidateHits = 0
    private var feedbackHoldFrames = 0

    // Two adaptive peaking-cut notch filters
    private val notchFreqs = floatArrayOf(0f, 0f)
    private val notchDepthDb = floatArrayOf(0f, 0f)
    private val notchB0 = floatArrayOf(1f, 1f)
    private val notchB1 = floatArrayOf(0f, 0f)
    private val notchB2 = floatArrayOf(0f, 0f)
    private val notchA1 = floatArrayOf(0f, 0f)
    private val notchA2 = floatArrayOf(0f, 0f)
    private val notchZ1 = floatArrayOf(0f, 0f)
    private val notchZ2 = floatArrayOf(0f, 0f)
    private var nextNotchSlot = 0

    // Telemetry snapshot from last processed block
    var lastInputRms: Float = 0f
        private set
    var lastInputPeak: Float = 0f
        private set
    var lastOutputLevel: Float = 0f
        private set
    var lastDbfs: Float = -60f
        private set
    var lastLimiterActive: Boolean = false
        private set
    var lastFeedbackDetected: Boolean = false
        private set

    init {
        initFftTables()
        reset(48000)
    }

    private fun initFftTables() {
        var bits = 0
        var n = fftSize
        while (n > 1) {
            bits++
            n = n shr 1
        }
        for (i in 0 until fftSize) {
            hannWindow[i] = (0.5 * (1.0 - cos(2.0 * PI * i / (fftSize - 1)))).toFloat()
            var rev = 0
            var x = i
            for (b in 0 until bits) {
                rev = (rev shl 1) or (x and 1)
                x = x shr 1
            }
            bitRev[i] = rev
        }
        for (k in 0 until fftSize / 2) {
            val angle = -2.0 * PI * k / fftSize
            cosTable[k] = cos(angle).toFloat()
            sinTable[k] = sin(angle).toFloat()
        }
    }

    fun reset(newSampleRate: Int) {
        sampleRate = max(8000, newSampleRate)
        dcPrevX = 0f
        dcPrevY = 0f
        hpZ1 = 0f
        hpZ2 = 0f
        env = 0f
        gateGain = 1f
        currentGain = if (muted) 0f else gain
        sustainedEnergy = 0f
        feedbackDuckGain = 1f
        fftWriteIdx = 0
        candidateBin = -1
        candidateHits = 0
        feedbackHoldFrames = 0

        for (s in 0..1) {
            notchFreqs[s] = 0f
            notchDepthDb[s] = 0f
            notchB0[s] = 1f
            notchB1[s] = 0f
            notchB2[s] = 0f
            notchA1[s] = 0f
            notchA2[s] = 0f
            notchZ1[s] = 0f
            notchZ2[s] = 0f
        }

        // Compute 90 Hz 2nd-order Butterworth HPF
        val f0 = 90.0
        val q = 0.70710678
        val w0 = 2.0 * PI * f0 / sampleRate
        val cosW0 = cos(w0)
        val alpha = sin(w0) / (2.0 * q)
        val a0 = 1.0 + alpha
        hpB0 = ((1.0 + cosW0) / 2.0 / a0).toFloat()
        hpB1 = (-(1.0 + cosW0) / a0).toFloat()
        hpB2 = ((1.0 + cosW0) / 2.0 / a0).toFloat()
        hpA1 = (-2.0 * cosW0 / a0).toFloat()
        hpA2 = ((1.0 - alpha) / a0).toFloat()

        // Envelope & gate time constants
        envAttackCoeff = expCoeff(4f)
        envReleaseCoeff = expCoeff(85f)
        gateAttackCoeff = expCoeff(5f)
        gateReleaseCoeff = expCoeff(140f)
        gainRampCoeff = expCoeff(8f)
    }

    private fun expCoeff(timeMs: Float): Float {
        val samples = max(1f, (timeMs / 1000f) * sampleRate)
        return kotlin.math.exp(-1.0 / samples).toFloat()
    }

    fun processBlock(samples: ShortArray, count: Int) {
        if (count <= 0) return

        val nsEnabled = noiseSuppressionEnabled
        val afEnabled = antiFeedbackEnabled
        val targetGain = if (muted) 0f else gain.coerceIn(0f, 3.0f)

        var sumInSq = 0.0
        var maxInPeak = 0f
        var maxOutLevel = 0f
        var limiterTriggered = false

        val gateThreshold = 0.0065f // ~ -43.7 dBFS
        val gateFloor = 0.07f       // -23 dB gentle floor instead of abrupt cut

        for (i in 0 until count) {
            val raw = samples[i] * (1f / 32768f)
            val absRaw = abs(raw)
            if (absRaw > maxInPeak) maxInPeak = absRaw
            sumInSq += (raw * raw).toDouble()

            // 1. DC Offset Blocker
            val dcOut = raw - dcPrevX + 0.996f * dcPrevY
            dcPrevX = raw
            dcPrevY = dcOut

            // 2. 90 Hz High-Pass Filter (active for NS or Anti-Feedback)
            var x = if (nsEnabled || afEnabled) {
                val y = hpB0 * dcOut + hpZ1
                hpZ1 = hpB1 * dcOut - hpA1 * y + hpZ2
                hpZ2 = hpB2 * dcOut - hpA2 * y
                y
            } else {
                dcOut
            }

            // 3. Smooth Soft-Knee Noise Gate
            val absX = abs(x)
            val envCoeff = if (absX > env) envAttackCoeff else envReleaseCoeff
            env = envCoeff * env + (1f - envCoeff) * absX

            if (nsEnabled) {
                val targetGate = if (env >= gateThreshold) {
                    1.0f
                } else {
                    val ratio = (env / gateThreshold).coerceIn(0f, 1f)
                    gateFloor + (1f - gateFloor) * ratio * ratio
                }
                val gCoeff = if (targetGate > gateGain) gateAttackCoeff else gateReleaseCoeff
                gateGain = gCoeff * gateGain + (1f - gCoeff) * targetGate
                x *= gateGain
            } else {
                gateGain = 1f
            }

            // 4. Adaptive Anti-Feedback Notch Filters & Loop Guard
            if (afEnabled) {
                if (notchDepthDb[0] < -0.5f) {
                    val y0 = notchB0[0] * x + notchZ1[0]
                    notchZ1[0] = notchB1[0] * x - notchA1[0] * y0 + notchZ2[0]
                    notchZ2[0] = notchB2[0] * x - notchA2[0] * y0
                    x = y0
                }
                if (notchDepthDb[1] < -0.5f) {
                    val y1 = notchB0[1] * x + notchZ1[1]
                    notchZ1[1] = notchB1[1] * x - notchA1[1] * y1 + notchZ2[1]
                    notchZ2[1] = notchB2[1] * x - notchA2[1] * y1
                    x = y1
                }

                // Feed FFT howling detector ring
                fftRing[fftWriteIdx] = x
                fftWriteIdx++
                if (fftWriteIdx >= fftSize) {
                    fftWriteIdx = 0
                    analyzeHowlingFrame()
                }
            } else {
                feedbackDuckGain = 1f
                feedbackHoldFrames = 0
            }

            // 5. Smooth Preamp Gain & Feedback Ducking
            currentGain = gainRampCoeff * currentGain + (1f - gainRampCoeff) * targetGain
            var amplified = x * currentGain * (if (afEnabled) feedbackDuckGain else 1f)

            // Adaptive runaway loop energy guard (only ducks extreme sustained saturation)
            if (afEnabled && !muted) {
                val absAmp = abs(amplified)
                sustainedEnergy = 0.9992f * sustainedEnergy + 0.0008f * absAmp
                if (sustainedEnergy > 0.42f) {
                    feedbackDuckGain = max(0.35f, feedbackDuckGain - 0.0015f)
                    feedbackHoldFrames = 30
                } else if (feedbackDuckGain < 1.0f) {
                    feedbackDuckGain = min(1.0f, feedbackDuckGain + 0.00004f)
                }
            }

            // 6. C1-Smooth Soft-Knee Brickwall Limiter (T=0.82, max=0.99)
            val absAmp = abs(amplified)
            if (absAmp > maxOutLevel) maxOutLevel = absAmp
            if (absAmp > 0.82f) {
                limiterTriggered = true
                val threshold = 0.82f
                val headroom = 0.17f
                val excess = (absAmp - threshold) / headroom
                val limited = threshold + headroom * tanh(excess.toDouble()).toFloat()
                amplified = if (amplified >= 0f) limited else -limited
            }

            val pcm = (amplified * 32767f).toInt().coerceIn(-32767, 32767)
            samples[i] = pcm.toShort()
        }

        // Decay adaptive notches gently when howling subsides
        if (afEnabled) {
            val blockSec = count.toFloat() / sampleRate
            for (s in 0..1) {
                if (notchDepthDb[s] < 0f) {
                    notchDepthDb[s] = min(0f, notchDepthDb[s] + 2.5f * blockSec)
                    if (notchDepthDb[s] >= -0.25f) {
                        notchDepthDb[s] = 0f
                        notchFreqs[s] = 0f
                    } else {
                        updateNotchCoefficients(s)
                    }
                }
            }
            if (feedbackHoldFrames > 0) feedbackHoldFrames--
        } else {
            for (s in 0..1) {
                notchDepthDb[s] = 0f
                notchFreqs[s] = 0f
            }
        }

        val rms = sqrt(sumInSq / count).toFloat().coerceIn(0f, 1f)
        val db = if (rms > 1e-6f) (20.0 * log10(rms.toDouble())).toFloat().coerceIn(-60f, 0f) else -60f

        lastInputRms = rms
        lastInputPeak = maxInPeak.coerceIn(0f, 1f)
        lastOutputLevel = maxOutLevel.coerceIn(0f, 1f)
        lastDbfs = db
        lastLimiterActive = limiterTriggered
        lastFeedbackDetected = afEnabled && (
            feedbackHoldFrames > 0 ||
            notchDepthDb[0] < -3f ||
            notchDepthDb[1] < -3f ||
            feedbackDuckGain < 0.92f
        )
    }

    private fun analyzeHowlingFrame() {
        var energy = 0f
        for (i in 0 until fftSize) {
            val v = fftRing[i] * hannWindow[i]
            energy += v * v
            val rev = bitRev[i]
            fftReal[rev] = v
            fftImag[rev] = 0f
        }
        val frameRms = sqrt(energy / fftSize)
        if (frameRms < 0.015f) {
            candidateHits = 0
            return
        }

        // In-place radix-2 Cooley-Tukey FFT
        var step = 1
        while (step < fftSize) {
            val jump = step shl 1
            val tableStep = fftSize / jump
            var group = 0
            while (group < step) {
                val twIdx = group * tableStep
                val wr = cosTable[twIdx]
                val wi = sinTable[twIdx]
                var i = group
                while (i < fftSize) {
                    val j = i + step
                    val tr = wr * fftReal[j] - wi * fftImag[j]
                    val ti = wr * fftImag[j] + wi * fftReal[j]
                    fftReal[j] = fftReal[i] - tr
                    fftImag[j] = fftImag[i] - ti
                    fftReal[i] += tr
                    fftImag[i] += ti
                    i += jump
                }
                group++
            }
            step = jump
        }

        val minBin = max(2, (220f * fftSize / sampleRate).toInt())
        val maxBin = min(fftSize / 2 - 4, (10500f * fftSize / sampleRate).toInt())

        var peakBin = -1
        var peakMag = 0f
        for (k in 1 until fftSize / 2) {
            val mag = sqrt(fftReal[k] * fftReal[k] + fftImag[k] * fftImag[k])
            fftMag[k] = mag
            if (k in minBin..maxBin && mag > peakMag) {
                peakMag = mag
                peakBin = k
            }
        }
        if (peakBin < minBin || peakMag <= 0f) {
            candidateHits = 0
            return
        }

        // Compare peak bin against local neighborhood (excluding immediate 2 bins)
        var neighborSum = 0f
        var neighborCount = 0
        val lo = max(1, peakBin - 7)
        val hi = min(fftSize / 2 - 2, peakBin + 7)
        for (k in lo..hi) {
            if (abs(k - peakBin) >= 3) {
                neighborSum += fftMag[k]
                neighborCount++
            }
        }
        val neighborAvg = if (neighborCount > 0) neighborSum / neighborCount else 1e-6f

        if (peakMag > neighborAvg * 5.2f && peakMag > 0.85f) {
            if (abs(peakBin - candidateBin) <= 1) {
                candidateHits++
            } else {
                candidateBin = peakBin
                candidateHits = 1
            }
            if (candidateHits >= 3) {
                val freq = peakBin.toFloat() * sampleRate / fftSize
                engageNotch(freq)
                feedbackHoldFrames = 45
                candidateHits = 2
            }
        } else {
            candidateHits = 0
        }
    }

    private fun engageNotch(freqHz: Float) {
        // Reuse an existing notch slot if close in frequency
        for (s in 0..1) {
            if (notchFreqs[s] > 0f && abs(notchFreqs[s] - freqHz) < freqHz * 0.12f) {
                notchFreqs[s] = 0.7f * notchFreqs[s] + 0.3f * freqHz
                notchDepthDb[s] = max(-18f, notchDepthDb[s] - 6f)
                updateNotchCoefficients(s)
                return
            }
        }
        val slot = nextNotchSlot
        nextNotchSlot = (nextNotchSlot + 1) and 1
        notchFreqs[slot] = freqHz
        notchDepthDb[slot] = -14f
        notchZ1[slot] = 0f
        notchZ2[slot] = 0f
        updateNotchCoefficients(slot)
    }

    private fun updateNotchCoefficients(slot: Int) {
        val f0 = notchFreqs[slot].toDouble().coerceIn(120.0, sampleRate * 0.45)
        val db = notchDepthDb[slot].toDouble().coerceIn(-18.0, 0.0)
        val a = 10.0.pow(db / 40.0)
        val q = 7.5
        val w0 = 2.0 * PI * f0 / sampleRate
        val cosW0 = cos(w0)
        val alpha = sin(w0) / (2.0 * q)

        val a0 = 1.0 + alpha / a
        notchB0[slot] = ((1.0 + alpha * a) / a0).toFloat()
        notchB1[slot] = ((-2.0 * cosW0) / a0).toFloat()
        notchB2[slot] = ((1.0 - alpha * a) / a0).toFloat()
        notchA1[slot] = ((-2.0 * cosW0) / a0).toFloat()
        notchA2[slot] = ((1.0 - alpha / a) / a0).toFloat()
    }
}
