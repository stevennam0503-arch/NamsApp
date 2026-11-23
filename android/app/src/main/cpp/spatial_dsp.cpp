#include <jni.h>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>

namespace {

constexpr int kNumCombs = 8;
constexpr int kNumAllpass = 4;
constexpr float kFixedGain = 0.015f;
constexpr float kScaleWet = 3.0f;
constexpr float kScaleDamp = 0.4f;
constexpr float kScaleRoom = 0.28f;
constexpr float kOffsetRoom = 0.7f;
constexpr float kAllpassFeedback = 0.5f;
constexpr int kStereoSpread44k = 23;
constexpr float kInv32768 = 1.0f / 32768.0f;
constexpr float kInvSqrt2 = 0.70710678f;

constexpr int kItdBufSize = 128;
constexpr int kItdMask = kItdBufSize - 1;
constexpr int kErBufSize = 4096;
constexpr int kErMask = kErBufSize - 1;

constexpr int kCombTunings44k[kNumCombs] = {
    1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617,
};
constexpr int kAllpassTunings44k[kNumAllpass] = {
    556, 441, 341, 225,
};

inline float flushDenormal(float v) noexcept {
    return (std::fabs(v) < 1e-20f) ? 0.0f : v;
}

inline float softLimit(float x) noexcept {
    const float ax = std::fabs(x);
    if (ax <= 0.94f) return x;
    const float excess = ax - 0.94f;
    const float limited = 0.94f + 0.06f * (excess / (0.06f + excess));
    return (x >= 0.0f) ? limited : -limited;
}

inline int16_t floatToPcm16(float x) noexcept {
    const float scaled = x * 32767.0f;
    const int v = static_cast<int>(scaled >= 0.0f ? (scaled + 0.5f) : (scaled - 0.5f));
    if (v > 32767) return 32767;
    if (v < -32768) return -32768;
    return static_cast<int16_t>(v);
}

inline float readFractionalDelay(
    const float* __restrict buf,
    int writeIdx,
    float delaySamples
) noexcept {
    const float d = std::clamp(delaySamples, 0.0f, static_cast<float>(kItdBufSize - 3));
    const int intD = static_cast<int>(d);
    const float frac = d - static_cast<float>(intD);
    const int idx0 = (writeIdx - intD) & kItdMask;
    const int idx1 = (writeIdx - intD - 1) & kItdMask;
    return buf[idx0] + (buf[idx1] - buf[idx0]) * frac;
}

struct SpatialDspCore {
    int configuredRate = 0;

    // Flat contiguous delay memory for Jezar's Freeverb (superior L1 cache locality).
    std::vector<float> combMemL;
    std::vector<float> combMemR;
    std::vector<float> apMemL;
    std::vector<float> apMemR;

    int combOffL[kNumCombs] = {};
    int combLenL[kNumCombs] = {};
    int combIdxL[kNumCombs] = {};
    float combStoreL[kNumCombs] = {};

    int combOffR[kNumCombs] = {};
    int combLenR[kNumCombs] = {};
    int combIdxR[kNumCombs] = {};
    float combStoreR[kNumCombs] = {};

    int apOffL[kNumAllpass] = {};
    int apLenL[kNumAllpass] = {};
    int apIdxL[kNumAllpass] = {};

    int apOffR[kNumAllpass] = {};
    int apLenR[kNumAllpass] = {};
    int apIdxR[kNumAllpass] = {};

    // Per-ear Biquad Direct Form II Transposed state (Head-Shadow / Live Space LPF).
    float z1L = 0.0f;
    float z2L = 0.0f;
    float z1R = 0.0f;
    float z2R = 0.0f;

    // Studio Binaural & 6-Direction Hyper-3D state:
    // 1. Complementary Bass-Anchor crossovers (120 Hz standard / 85 Hz Hyper-3D).
    float bassLpL = 0.0f;
    float bassLpR = 0.0f;
    float bassAlpha = 0.01559f;
    float hyperBassAlpha = 0.01106f;

    // 2. Woodworth ITD fractional delay lines (0..0.85 ms).
    float itdBufL[kItdBufSize] = {};
    float itdBufR[kItdBufSize] = {};
    int itdWriteIdx = 0;

    // 3. Dual-stage KEMAR Pinna HRTF Peaking/Notch Biquads (Pinna1 + Pinna2).
    float p1z1L = 0.0f, p1z2L = 0.0f, p1z1R = 0.0f, p1z2R = 0.0f;
    float p2z1L = 0.0f, p2z2L = 0.0f, p2z1R = 0.0f, p2z2R = 0.0f;

    // 4. Directional Early Reflections (4-tap studio box + short floor/ceiling bounce taps).
    float erBufL[kErBufSize] = {};
    float erBufR[kErBufSize] = {};
    int erWriteIdx = 0;
    float erLpL = 0.0f;
    float erLpR = 0.0f;
    float erAirAlpha = 0.57f;
    // Standard taps 0..3; Hyper-3D directional floor/ceiling/rear taps 4..7.
    int erTapL[8] = {350, 658, 1013, 1406, 216, 394, 710, 1066};
    int erTapR[8] = {427, 725, 1118, 1522, 240, 422, 768, 1152};

    void configure(int sampleRate) {
        if (sampleRate <= 0) return;
        if (configuredRate == sampleRate && !combMemL.empty()) return;

        const double scale = static_cast<double>(sampleRate) / 44100.0;
        const int spread = std::max(1, static_cast<int>(std::lround(kStereoSpread44k * scale)));

        int totalCombL = 0;
        int totalCombR = 0;
        for (int i = 0; i < kNumCombs; ++i) {
            const int lenL = std::max(16, static_cast<int>(std::lround(kCombTunings44k[i] * scale)));
            const int lenR = lenL + spread;
            combOffL[i] = totalCombL;
            combLenL[i] = lenL;
            totalCombL += lenL;

            combOffR[i] = totalCombR;
            combLenR[i] = lenR;
            totalCombR += lenR;
        }

        int totalApL = 0;
        int totalApR = 0;
        for (int i = 0; i < kNumAllpass; ++i) {
            const int lenL = std::max(16, static_cast<int>(std::lround(kAllpassTunings44k[i] * scale)));
            const int lenR = lenL + spread;
            apOffL[i] = totalApL;
            apLenL[i] = lenL;
            totalApL += lenL;

            apOffR[i] = totalApR;
            apLenR[i] = lenR;
            totalApR += lenR;
        }

        combMemL.assign(static_cast<size_t>(totalCombL), 0.0f);
        combMemR.assign(static_cast<size_t>(totalCombR), 0.0f);
        apMemL.assign(static_cast<size_t>(totalApL), 0.0f);
        apMemR.assign(static_cast<size_t>(totalApR), 0.0f);

        constexpr double kTwoPi = 6.283185307179586;
        bassAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 120.0 / static_cast<double>(sampleRate)));
        hyperBassAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 85.0 / static_cast<double>(sampleRate)));
        erAirAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 6500.0 / static_cast<double>(sampleRate)));

        // 0..3: Standard Binaural 8D taps; 4..7: Crisp short floor(4.5ms)/ceiling(14.8ms)/rear(22.2ms) reflections.
        constexpr double kErMsL[8] = {7.3, 13.7, 21.1, 29.3, 4.5, 8.2, 14.8, 22.2};
        constexpr double kErMsR[8] = {8.9, 15.1, 23.3, 31.7, 5.0, 8.8, 16.0, 24.0};
        for (int i = 0; i < 8; ++i) {
            erTapL[i] = std::clamp(
                static_cast<int>(std::lround(kErMsL[i] * 0.001 * sampleRate)),
                1,
                kErBufSize - 2
            );
            erTapR[i] = std::clamp(
                static_cast<int>(std::lround(kErMsR[i] * 0.001 * sampleRate)),
                1,
                kErBufSize - 2
            );
        }

        configuredRate = sampleRate;
        clear();
    }

    void clear() noexcept {
        z1L = z2L = z1R = z2R = 0.0f;
        p1z1L = p1z2L = p1z1R = p1z2R = 0.0f;
        p2z1L = p2z2L = p2z1R = p2z2R = 0.0f;
        bassLpL = bassLpR = 0.0f;
        erLpL = erLpR = 0.0f;
        itdWriteIdx = 0;
        erWriteIdx = 0;
        std::memset(itdBufL, 0, sizeof(itdBufL));
        std::memset(itdBufR, 0, sizeof(itdBufR));
        std::memset(erBufL, 0, sizeof(erBufL));
        std::memset(erBufR, 0, sizeof(erBufR));
        if (!combMemL.empty()) {
            std::memset(combMemL.data(), 0, combMemL.size() * sizeof(float));
            std::memset(combMemR.data(), 0, combMemR.size() * sizeof(float));
        }
        if (!apMemL.empty()) {
            std::memset(apMemL.data(), 0, apMemL.size() * sizeof(float));
            std::memset(apMemR.data(), 0, apMemR.size() * sizeof(float));
        }
        for (int i = 0; i < kNumCombs; ++i) {
            combIdxL[i] = 0;
            combIdxR[i] = 0;
            combStoreL[i] = 0.0f;
            combStoreR[i] = 0.0f;
        }
        for (int i = 0; i < kNumAllpass; ++i) {
            apIdxL[i] = 0;
            apIdxR[i] = 0;
        }
    }

    // DspMode: 0 = Live Space, 1 = Standard True Binaural 8D, 2 = 6-Direction Spherical Hyper-3D ("Đổi gió")
    template <bool IsFloat, bool IsMono, int DspMode, bool RunFreeverb>
    void processLoop(
        const uint8_t* __restrict inPtr,
        uint8_t* __restrict outPtr,
        int frames,
        float b0L, float b1L, float b2L, float a1L, float a2L,
        float b0R, float b1R, float b2R, float a1R, float a2R,
        float p1b0, float p1b1, float p1b2, float p1a1, float p1a2,
        float p2b0, float p2b1, float p2b2, float p2a1, float p2a2,
        float startBlend, float blendStep,
        float startPanL, float panLStep,
        float startPanR, float panRStep,
        float startGain, float gainStep,
        float startBassGain, float bassGainStep,
        float startBqWetL, float bqWetLStep,
        float startBqWetR, float bqWetRStep,
        float startRvWet, float rvWetStep,
        float startSideScale, float sideScaleStep,
        float startItdL, float itdLStep,
        float startItdR, float itdRStep,
        float startErWet, float erWetStep,
        float feedback, float damp1, float damp2,
        float wet1, float wet2
    ) noexcept {
        float lz1L = z1L, lz2L = z2L, lz1R = z1R, lz2R = z2R;
        float lp1z1L = p1z1L, lp1z2L = p1z2L, lp1z1R = p1z1R, lp1z2R = p1z2R;
        float lp2z1L = p2z1L, lp2z2L = p2z2L, lp2z1R = p2z1R, lp2z2R = p2z2R;

        float lbassLpL = bassLpL;
        float lbassLpR = bassLpR;
        const float lbassAlpha = (DspMode == 2) ? hyperBassAlpha : bassAlpha;

        float lerLpL = erLpL;
        float lerLpR = erLpR;
        const float lerAirAlpha = erAirAlpha;
        int lItdW = itdWriteIdx;
        int lErW = erWriteIdx;

        const int erL0 = erTapL[0], erL1 = erTapL[1], erL2 = erTapL[2], erL3 = erTapL[3];
        const int erL4 = erTapL[4], erL5 = erTapL[5], erL6 = erTapL[6], erL7 = erTapL[7];
        const int erR0 = erTapR[0], erR1 = erTapR[1], erR2 = erTapR[2], erR3 = erTapR[3];
        const int erR4 = erTapR[4], erR5 = erTapR[5], erR6 = erTapR[6], erR7 = erTapR[7];

        float blend = startBlend;
        float pL = startPanL;
        float pR = startPanR;
        float gain = startGain;
        float bassGain = startBassGain;
        float bqWetL = startBqWetL;
        float bqWetR = startBqWetR;
        float rvWet = startRvWet;
        float sideScale = startSideScale;
        float itdL = startItdL;
        float itdR = startItdR;
        float erWet = startErWet;

        float* __restrict cMemL = combMemL.data();
        float* __restrict cMemR = combMemR.data();
        float* __restrict aMemL = apMemL.data();
        float* __restrict aMemR = apMemR.data();

        const auto* __restrict in16 = reinterpret_cast<const int16_t*>(inPtr);
        auto* __restrict out16 = reinterpret_cast<int16_t*>(outPtr);
        const auto* __restrict inF = reinterpret_cast<const float*>(inPtr);
        auto* __restrict outF = reinterpret_cast<float*>(outPtr);

        for (int f = 0; f < frames; ++f) {
            float inL;
            float inR;
            if constexpr (IsFloat) {
                if constexpr (IsMono) {
                    inL = inF[f];
                    inR = inL;
                } else {
                    inL = inF[f * 2];
                    inR = inF[f * 2 + 1];
                }
            } else {
                if constexpr (IsMono) {
                    inL = static_cast<float>(in16[f]) * kInv32768;
                    inR = inL;
                } else {
                    inL = static_cast<float>(in16[f * 2]) * kInv32768;
                    inR = static_cast<float>(in16[f * 2 + 1]) * kInv32768;
                }
            }

            float directL;
            float directR;
            float revFeedL;
            float revFeedR;

            if constexpr (DspMode == 2) {
                // =====================================================================
                // "ĐỔI GIÓ" v2 — 6-DIRECTION FULL-SPHERE VIRTUAL-BARBERSHOP HRTF
                // All directional audio (>85 Hz) moves as ONE laser-sharp 3D point!
                // =====================================================================
                // 1. Sub-bass (< 85 Hz): 55% anchored center + 45% sweeping, weighted by elevation
                //    (lighter when soaring overhead, heavier when diving under feet!).
                lbassLpL += lbassAlpha * (inL - lbassLpL);
                lbassLpR += lbassAlpha * (inR - lbassLpR);
                const float dirInL = inL - lbassLpL;
                const float dirInR = inR - lbassLpR;

                const float bassMono = 0.5f * (lbassLpL + lbassLpR);
                const float anchSubL = bassMono * kInvSqrt2 * bassGain;
                const float anchSubR = bassMono * kInvSqrt2 * bassGain;
                const float sweepSubL = bassMono * pL * bassGain;
                const float sweepSubR = bassMono * pR * bassGain;
                const float finalSubL = anchSubL * 0.55f + sweepSubL * 0.45f;
                const float finalSubR = anchSubR * 0.55f + sweepSubR * 0.45f;

                // 2. Coherent Mid/Side Stage Projection:
                //    Blooms 1.25x wide in front, converges to tight point-source (0.20) beside each ear
                //    so the ENTIRE mix physically moves to the target earlobe without stranding instruments!
                const float midD = 0.5f * (dirInL + dirInR);
                const float sideD = 0.5f * (dirInL - dirInR) * sideScale;
                const float panLIn = (midD + sideD) * pL * gain;
                const float panRIn = (midD - sideD) * pR * gain;

                // 3. Near-Field Extreme Woodworth ITD (up to 0.82ms on far ear).
                itdBufL[lItdW] = panLIn;
                itdBufR[lItdW] = panRIn;
                const float delL = readFractionalDelay(itdBufL, lItdW, itdL);
                const float delR = readFractionalDelay(itdBufR, lItdW, itdR);
                lItdW = (lItdW + 1) & kItdMask;

                // 4. Extreme Asymmetric Per-Ear Skull Shadow (18 kHz near ear vs ~1.05 kHz far ear!).
                const float yL = b0L * delL + lz1L;
                lz1L = b1L * delL - a1L * yL + lz2L;
                lz2L = b2L * delL - a2L * yL;

                const float yR = b0R * delR + lz1R;
                lz1R = b1R * delR - a1R * yR + lz2R;
                lz2R = b2R * delR - a2R * yR;

                const float shL = delL + (yL - delL) * bqWetL;
                const float shR = delR + (yR - delR) * bqWetR;

                // 5. Dual-Stage KEMAR Pinna HRTF (Pinna1 + Pinna2 cascaded):
                //    Front (+2.5dB@3.2k / +1.5dB@10k), Behind (-7dB@2.5k / -4.5dB@7.5k),
                //    Above (-7.5dB@5.2k / +6.5dB@9k), Below (+5.5dB@380Hz / -7.5dB@7.2k)!
                const float p1L = p1b0 * shL + lp1z1L;
                lp1z1L = p1b1 * shL - p1a1 * p1L + lp1z2L;
                lp1z2L = p1b2 * shL - p1a2 * p1L;

                const float p1R = p1b0 * shR + lp1z1R;
                lp1z1R = p1b1 * shR - p1a1 * p1R + lp1z2R;
                lp1z2R = p1b2 * shR - p1a2 * p1R;

                const float pinL = p2b0 * p1L + lp2z1L;
                lp2z1L = p2b1 * p1L - p2a1 * pinL + lp2z2L;
                lp2z2L = p2b2 * p1L - p2a2 * pinL;

                const float pinR = p2b0 * p1R + lp2z1R;
                lp2z1R = p2b1 * p1R - p2a1 * pinR + lp2z2R;
                lp2z2R = p2b2 * p1R - p2a2 * pinR;

                // 6. Crisp Directional Floor/Ceiling/Rear Early Reflections (NO opposite-ear smear!).
                erBufL[lErW] = pinL;
                erBufR[lErW] = pinR;
                float erOutL = 0.0f;
                float erOutR = 0.0f;
                if (erWet > 1e-4f) {
                    const float rawErL =
                        erBufL[(lErW - erL4) & kErMask] * 0.44f +
                        erBufL[(lErW - erL5) & kErMask] * -0.34f +
                        erBufL[(lErW - erL6) & kErMask] * 0.28f +
                        erBufR[(lErW - erL7) & kErMask] * -0.18f;
                    const float rawErR =
                        erBufR[(lErW - erR4) & kErMask] * 0.44f +
                        erBufR[(lErW - erR5) & kErMask] * -0.34f +
                        erBufR[(lErW - erR6) & kErMask] * 0.28f +
                        erBufL[(lErW - erR7) & kErMask] * -0.18f;
                    lerLpL += lerAirAlpha * (rawErL - lerLpL);
                    lerLpR += lerAirAlpha * (rawErR - lerLpR);
                    erOutL = lerLpL * erWet;
                    erOutR = lerLpR * erWet;
                }
                lErW = (lErW + 1) & kErMask;

                directL = pinL + finalSubL + erOutL;
                directR = pinR + finalSubR + erOutR;
                revFeedL = pinL;
                revFeedR = pinR;
            } else if constexpr (DspMode == 1) {
                // =====================================================================
                // STANDARD STUDIO TRUE BINAURAL 8D (5 smooth fatigue-free patterns)
                // =====================================================================
                lbassLpL += lbassAlpha * (inL - lbassLpL);
                lbassLpR += lbassAlpha * (inR - lbassLpR);
                const float highL = inL - lbassLpL;
                const float highR = inR - lbassLpR;
                const float bassCenter = 0.5f * (lbassLpL + lbassLpR);
                const float anchBassL = (lbassLpL + (bassCenter - lbassLpL) * 0.80f) * kInvSqrt2 * gain;
                const float anchBassR = (lbassLpR + (bassCenter - lbassLpR) * 0.80f) * kInvSqrt2 * gain;

                const float midH = 0.5f * (highL + highR);
                const float sideH = 0.5f * (highL - highR) * sideScale;
                const float panLIn = (midH + sideH) * pL * gain;
                const float panRIn = (midH - sideH) * pR * gain;

                itdBufL[lItdW] = panLIn;
                itdBufR[lItdW] = panRIn;
                const float delL = readFractionalDelay(itdBufL, lItdW, itdL);
                const float delR = readFractionalDelay(itdBufR, lItdW, itdR);
                lItdW = (lItdW + 1) & kItdMask;

                const float yL = b0L * delL + lz1L;
                lz1L = b1L * delL - a1L * yL + lz2L;
                lz2L = b2L * delL - a2L * yL;

                const float yR = b0R * delR + lz1R;
                lz1R = b1R * delR - a1R * yR + lz2R;
                lz2R = b2R * delR - a2R * yR;

                const float shL = delL + (yL - delL) * bqWetL;
                const float shR = delR + (yR - delR) * bqWetR;

                const float pinL = p1b0 * shL + lp1z1L;
                lp1z1L = p1b1 * shL - p1a1 * pinL + lp1z2L;
                lp1z2L = p1b2 * shL - p1a2 * pinL;

                const float pinR = p1b0 * shR + lp1z1R;
                lp1z1R = p1b1 * shR - p1a1 * pinR + lp1z2R;
                lp1z2R = p1b2 * shR - p1a2 * pinR;

                erBufL[lErW] = pinL;
                erBufR[lErW] = pinR;
                float erOutL = 0.0f;
                float erOutR = 0.0f;
                if (erWet > 1e-4f) {
                    const float rawErL =
                        erBufL[(lErW - erL0) & kErMask] * 0.46f +
                        erBufR[(lErW - erL1) & kErMask] * -0.34f +
                        erBufL[(lErW - erL2) & kErMask] * 0.26f +
                        erBufR[(lErW - erL3) & kErMask] * -0.20f;
                    const float rawErR =
                        erBufR[(lErW - erR0) & kErMask] * 0.46f +
                        erBufL[(lErW - erR1) & kErMask] * -0.34f +
                        erBufR[(lErW - erR2) & kErMask] * 0.26f +
                        erBufL[(lErW - erR3) & kErMask] * -0.20f;
                    lerLpL += lerAirAlpha * (rawErL - lerLpL);
                    lerLpR += lerAirAlpha * (rawErR - lerLpR);
                    erOutL = lerLpL * erWet;
                    erOutR = lerLpR * erWet;
                }
                lErW = (lErW + 1) & kErMask;

                directL = pinL + anchBassL + erOutL;
                directR = pinR + anchBassR + erOutR;
                revFeedL = pinL;
                revFeedR = pinR;
            } else {
                // Live Space exact path (untouched acoustic signature).
                const float xL = inL * pL * gain;
                const float xR = inR * pR * gain;

                const float yL = b0L * xL + lz1L;
                lz1L = b1L * xL - a1L * yL + lz2L;
                lz2L = b2L * xL - a2L * yL;

                const float yR = b0R * xR + lz1R;
                lz1R = b1R * xR - a1R * yR + lz2R;
                lz2R = b2R * xR - a2R * yR;

                directL = xL + (yL - xL) * bqWetL;
                directR = xR + (yR - xR) * bqWetR;
                revFeedL = directL;
                revFeedR = directR;
            }

            // Jezar's Freeverb (in MODE_HYPER_3D, panned cleanly toward source so opposite ear stays whisper-quiet!).
            float procL;
            float procR;
            if constexpr (RunFreeverb) {
                const float revIn = (revFeedL + revFeedR) * kFixedGain;
                float accL = 0.0f;
                float accR = 0.0f;

                for (int c = 0; c < kNumCombs; ++c) {
                    float* __restrict bufL = cMemL + combOffL[c];
                    int idxL = combIdxL[c];
                    const float outCombL = bufL[idxL];
                    const float storeL = outCombL * damp2 + combStoreL[c] * damp1;
                    combStoreL[c] = storeL;
                    bufL[idxL] = revIn + storeL * feedback;
                    if (++idxL >= combLenL[c]) idxL = 0;
                    combIdxL[c] = idxL;
                    accL += outCombL;

                    float* __restrict bufR = cMemR + combOffR[c];
                    int idxR = combIdxR[c];
                    const float outCombR = bufR[idxR];
                    const float storeR = outCombR * damp2 + combStoreR[c] * damp1;
                    combStoreR[c] = storeR;
                    bufR[idxR] = revIn + storeR * feedback;
                    if (++idxR >= combLenR[c]) idxR = 0;
                    combIdxR[c] = idxR;
                    accR += outCombR;
                }

                float apL = accL;
                float apR = accR;
                for (int a = 0; a < kNumAllpass; ++a) {
                    float* __restrict bufL = aMemL + apOffL[a];
                    int idxL = apIdxL[a];
                    const float bufOutL = bufL[idxL];
                    bufL[idxL] = apL + bufOutL * kAllpassFeedback;
                    apL = bufOutL - apL;
                    if (++idxL >= apLenL[a]) idxL = 0;
                    apIdxL[a] = idxL;

                    float* __restrict bufR = aMemR + apOffR[a];
                    int idxR = apIdxR[a];
                    const float bufOutR = bufR[idxR];
                    bufR[idxR] = apR + bufOutR * kAllpassFeedback;
                    apR = bufOutR - apR;
                    if (++idxR >= apLenR[a]) idxR = 0;
                    apIdxR[a] = idxR;
                }

                float revOutL = apL * wet1 + apR * wet2;
                float revOutR = apR * wet1 + apL * wet2;
                if constexpr (DspMode == 2) {
                    // Directional reverb return prevents mono wash from flooding the silent far ear!
                    revOutL *= (0.25f + 0.75f * pL);
                    revOutR *= (0.25f + 0.75f * pR);
                }

                procL = directL + (revOutL - directL) * rvWet;
                procR = directR + (revOutR - directR) * rvWet;
            } else {
                procL = directL;
                procR = directR;
            }

            // Master dry/wet blend + transparent soft limiter.
            const float finalL = softLimit(inL + (procL - inL) * blend);
            const float finalR = softLimit(inR + (procR - inR) * blend);

            if constexpr (IsFloat) {
                outF[f * 2] = finalL;
                outF[f * 2 + 1] = finalR;
            } else {
                out16[f * 2] = floatToPcm16(finalL);
                out16[f * 2 + 1] = floatToPcm16(finalR);
            }

            blend += blendStep;
            pL += panLStep;
            pR += panRStep;
            gain += gainStep;
            bqWetL += bqWetLStep;
            bqWetR += bqWetRStep;
            rvWet += rvWetStep;
            if constexpr (DspMode >= 1) {
                sideScale += sideScaleStep;
                itdL += itdLStep;
                itdR += itdRStep;
                erWet += erWetStep;
            }
            if constexpr (DspMode == 2) {
                bassGain += bassGainStep;
            }
        }

        z1L = flushDenormal(lz1L);
        z2L = flushDenormal(lz2L);
        z1R = flushDenormal(lz1R);
        z2R = flushDenormal(lz2R);
        if constexpr (DspMode >= 1) {
            bassLpL = flushDenormal(lbassLpL);
            bassLpR = flushDenormal(lbassLpR);
            p1z1L = flushDenormal(lp1z1L);
            p1z2L = flushDenormal(lp1z2L);
            p1z1R = flushDenormal(lp1z1R);
            p1z2R = flushDenormal(lp1z2R);
            erLpL = flushDenormal(lerLpL);
            erLpR = flushDenormal(lerLpR);
            itdWriteIdx = lItdW;
            erWriteIdx = lErW;
        }
        if constexpr (DspMode == 2) {
            p2z1L = flushDenormal(lp2z1L);
            p2z2L = flushDenormal(lp2z2L);
            p2z1R = flushDenormal(lp2z1R);
            p2z2R = flushDenormal(lp2z2R);
        }
        if constexpr (RunFreeverb) {
            for (int c = 0; c < kNumCombs; ++c) {
                combStoreL[c] = flushDenormal(combStoreL[c]);
                combStoreR[c] = flushDenormal(combStoreR[c]);
            }
        }
    }

    template <bool IsFloat, bool IsMono>
    void dispatchModeAndReverb(
        int dspMode,
        bool runFreeverb,
        const uint8_t* __restrict inPtr,
        uint8_t* __restrict outPtr,
        int frames,
        float b0L, float b1L, float b2L, float a1L, float a2L,
        float b0R, float b1R, float b2R, float a1R, float a2R,
        float p1b0, float p1b1, float p1b2, float p1a1, float p1a2,
        float p2b0, float p2b1, float p2b2, float p2a1, float p2a2,
        float startBlend, float blendStep,
        float startPanL, float panLStep,
        float startPanR, float panRStep,
        float startGain, float gainStep,
        float startBassGain, float bassGainStep,
        float startBqWetL, float bqWetLStep,
        float startBqWetR, float bqWetRStep,
        float startRvWet, float rvWetStep,
        float startSideScale, float sideScaleStep,
        float startItdL, float itdLStep,
        float startItdR, float itdRStep,
        float startErWet, float erWetStep,
        float feedback, float damp1, float damp2,
        float wet1, float wet2
    ) noexcept {
        if (dspMode == 2) {
            if (runFreeverb) {
                processLoop<IsFloat, IsMono, 2, true>(
                    inPtr, outPtr, frames,
                    b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                    p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBassGain, bassGainStep,
                    startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                    startRvWet, rvWetStep, startSideScale, sideScaleStep,
                    startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                    feedback, damp1, damp2, wet1, wet2);
            } else {
                processLoop<IsFloat, IsMono, 2, false>(
                    inPtr, outPtr, frames,
                    b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                    p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBassGain, bassGainStep,
                    startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                    startRvWet, rvWetStep, startSideScale, sideScaleStep,
                    startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                    feedback, damp1, damp2, wet1, wet2);
            }
        } else if (dspMode == 1) {
            if (runFreeverb) {
                processLoop<IsFloat, IsMono, 1, true>(
                    inPtr, outPtr, frames,
                    b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                    p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBassGain, bassGainStep,
                    startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                    startRvWet, rvWetStep, startSideScale, sideScaleStep,
                    startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                    feedback, damp1, damp2, wet1, wet2);
            } else {
                processLoop<IsFloat, IsMono, 1, false>(
                    inPtr, outPtr, frames,
                    b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                    p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBassGain, bassGainStep,
                    startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                    startRvWet, rvWetStep, startSideScale, sideScaleStep,
                    startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                    feedback, damp1, damp2, wet1, wet2);
            }
        } else {
            if (runFreeverb) {
                processLoop<IsFloat, IsMono, 0, true>(
                    inPtr, outPtr, frames,
                    b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                    p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBassGain, bassGainStep,
                    startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                    startRvWet, rvWetStep, startSideScale, sideScaleStep,
                    startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                    feedback, damp1, damp2, wet1, wet2);
            } else {
                processLoop<IsFloat, IsMono, 0, false>(
                    inPtr, outPtr, frames,
                    b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                    p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBassGain, bassGainStep,
                    startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                    startRvWet, rvWetStep, startSideScale, sideScaleStep,
                    startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                    feedback, damp1, damp2, wet1, wet2);
            }
        }
    }
};

}  // namespace

extern "C" {

JNIEXPORT jlong JNICALL
Java_com_example_eight_1d_1pulse_1player_NativeSpatialDsp_nativeCreate(
    JNIEnv*,
    jobject
) {
    return reinterpret_cast<jlong>(new SpatialDspCore());
}

JNIEXPORT void JNICALL
Java_com_example_eight_1d_1pulse_1player_NativeSpatialDsp_nativeConfigure(
    JNIEnv*,
    jobject,
    jlong handle,
    jint sampleRate
) {
    auto* core = reinterpret_cast<SpatialDspCore*>(handle);
    if (core != nullptr) {
        core->configure(static_cast<int>(sampleRate));
    }
}

JNIEXPORT void JNICALL
Java_com_example_eight_1d_1pulse_1player_NativeSpatialDsp_nativeClear(
    JNIEnv*,
    jobject,
    jlong handle
) {
    auto* core = reinterpret_cast<SpatialDspCore*>(handle);
    if (core != nullptr) {
        core->clear();
    }
}

JNIEXPORT void JNICALL
Java_com_example_eight_1d_1pulse_1player_NativeSpatialDsp_nativeDestroy(
    JNIEnv*,
    jobject,
    jlong handle
) {
    auto* core = reinterpret_cast<SpatialDspCore*>(handle);
    delete core;
}

JNIEXPORT void JNICALL
Java_com_example_eight_1d_1pulse_1player_NativeSpatialDsp_nativeProcessBlock(
    JNIEnv* env,
    jobject,
    jlong handle,
    jobject inputBuffer,
    jint inputOffsetBytes,
    jobject outputBuffer,
    jint outputOffsetBytes,
    jint frames,
    jboolean isFloatPcm,
    jboolean isMono,
    jint dspMode,
    jfloat b0L,
    jfloat b1L,
    jfloat b2L,
    jfloat a1L,
    jfloat a2L,
    jfloat b0R,
    jfloat b1R,
    jfloat b2R,
    jfloat a1R,
    jfloat a2R,
    jfloat p1b0,
    jfloat p1b1,
    jfloat p1b2,
    jfloat p1a1,
    jfloat p1a2,
    jfloat p2b0,
    jfloat p2b1,
    jfloat p2b2,
    jfloat p2a1,
    jfloat p2a2,
    jfloat startBlend,
    jfloat blendStep,
    jfloat startPanL,
    jfloat panLStep,
    jfloat startPanR,
    jfloat panRStep,
    jfloat startGain,
    jfloat gainStep,
    jfloat startBassGain,
    jfloat bassGainStep,
    jfloat startBqWetL,
    jfloat bqWetLStep,
    jfloat startBqWetR,
    jfloat bqWetRStep,
    jfloat startRvWet,
    jfloat rvWetStep,
    jfloat startSideScale,
    jfloat sideScaleStep,
    jfloat startItdL,
    jfloat itdLStep,
    jfloat startItdR,
    jfloat itdRStep,
    jfloat startErWet,
    jfloat erWetStep,
    jfloat roomSize,
    jfloat damp,
    jfloat width
) {
    auto* core = reinterpret_cast<SpatialDspCore*>(handle);
    if (core == nullptr || frames <= 0) return;

    auto* inBase = static_cast<const uint8_t*>(env->GetDirectBufferAddress(inputBuffer));
    auto* outBase = static_cast<uint8_t*>(env->GetDirectBufferAddress(outputBuffer));
    if (inBase == nullptr || outBase == nullptr) return;

    const uint8_t* inPtr = inBase + inputOffsetBytes;
    uint8_t* outPtr = outBase + outputOffsetBytes;

    const float feedback = std::clamp(roomSize * kScaleRoom + kOffsetRoom, 0.0f, 0.985f);
    const float damp1 = std::clamp(damp * kScaleDamp, 0.0f, 0.95f);
    const float damp2 = 1.0f - damp1;
    const float wet1 = kScaleWet * (width * 0.5f + 0.5f);
    const float wet2 = kScaleWet * ((1.0f - width) * 0.5f);

    const float endRvWet = startRvWet + rvWetStep * static_cast<float>(frames);
    const bool runFreeverb = (startRvWet > 1e-4f || endRvWet > 1e-4f);
    const int mode = std::clamp(static_cast<int>(dspMode), 0, 2);

    if (isFloatPcm) {
        if (isMono) {
            core->dispatchModeAndReverb<true, true>(
                mode, runFreeverb, inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                feedback, damp1, damp2, wet1, wet2);
        } else {
            core->dispatchModeAndReverb<true, false>(
                mode, runFreeverb, inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                feedback, damp1, damp2, wet1, wet2);
        }
    } else {
        if (isMono) {
            core->dispatchModeAndReverb<false, true>(
                mode, runFreeverb, inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                feedback, damp1, damp2, wet1, wet2);
        } else {
            core->dispatchModeAndReverb<false, false>(
                mode, runFreeverb, inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                feedback, damp1, damp2, wet1, wet2);
        }
    }
}

}  // extern "C"
