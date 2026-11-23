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

    // Studio Binaural & Hyper-3D state:
    // 1. Complementary 120 Hz Bass-Anchor & 4.2 kHz Air-Halo crossovers.
    float bassLpL = 0.0f;
    float bassLpR = 0.0f;
    float bassAlpha = 0.01559f;
    float hyperBassAlpha = 0.01430f;
    float airLpL = 0.0f;
    float airLpR = 0.0f;
    float airAlpha = 0.4229f;

    // 2. Woodworth ITD fractional delay lines (main body + independent Air halo).
    float itdBufL[kItdBufSize] = {};
    float itdBufR[kItdBufSize] = {};
    int itdWriteIdx = 0;
    float airItdBufL[kItdBufSize] = {};
    float airItdBufR[kItdBufSize] = {};
    int airItdWriteIdx = 0;

    // 3. Blauert Pinna elevation / front-back Peaking EQ state.
    float pz1L = 0.0f;
    float pz2L = 0.0f;
    float pz1R = 0.0f;
    float pz2R = 0.0f;

    // 4. 8-Tap Directional Early Reflections (4 taps in Standard 8D, all 8 in Hyper-3D).
    float erBufL[kErBufSize] = {};
    float erBufR[kErBufSize] = {};
    int erWriteIdx = 0;
    float erLpL = 0.0f;
    float erLpR = 0.0f;
    float erAirAlpha = 0.57f;
    int erTapL[8] = {350, 658, 1013, 1406, 293, 542, 1618, 2107};
    int erTapR[8] = {427, 725, 1118, 1522, 341, 610, 1694, 2213};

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
        hyperBassAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 110.0 / static_cast<double>(sampleRate)));
        airAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 4200.0 / static_cast<double>(sampleRate)));
        erAirAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 6500.0 / static_cast<double>(sampleRate)));

        // Taps 0..3: Standard Studio ER; Taps 4..7: Extra deep cinema concert-hall ER for Hyper-3D.
        constexpr double kErMsL[8] = {7.3, 13.7, 21.1, 29.3, 6.1, 11.3, 33.7, 43.9};
        constexpr double kErMsR[8] = {8.9, 15.1, 23.3, 31.7, 7.1, 12.7, 35.3, 46.1};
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
        z1L = 0.0f;
        z2L = 0.0f;
        z1R = 0.0f;
        z2R = 0.0f;
        bassLpL = 0.0f;
        bassLpR = 0.0f;
        airLpL = 0.0f;
        airLpR = 0.0f;
        pz1L = 0.0f;
        pz2L = 0.0f;
        pz1R = 0.0f;
        pz2R = 0.0f;
        erLpL = 0.0f;
        erLpR = 0.0f;
        itdWriteIdx = 0;
        airItdWriteIdx = 0;
        erWriteIdx = 0;
        std::memset(itdBufL, 0, sizeof(itdBufL));
        std::memset(itdBufR, 0, sizeof(itdBufR));
        std::memset(airItdBufL, 0, sizeof(airItdBufL));
        std::memset(airItdBufR, 0, sizeof(airItdBufR));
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

    // DspMode: 0 = Live Space, 1 = Standard True Binaural 8D, 2 = Hyper-3D ("Đổi gió")
    template <bool IsFloat, bool IsMono, int DspMode, bool RunFreeverb>
    void processLoop(
        const uint8_t* __restrict inPtr,
        uint8_t* __restrict outPtr,
        int frames,
        float b0L, float b1L, float b2L, float a1L, float a2L,
        float b0R, float b1R, float b2R, float a1R, float a2R,
        float pb0, float pb1, float pb2, float pa1, float pa2,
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
        float startAirPanL, float airPanLStep,
        float startAirPanR, float airPanRStep,
        float startAirItdL, float airItdLStep,
        float startAirItdR, float airItdRStep,
        float feedback, float damp1, float damp2,
        float wet1, float wet2
    ) noexcept {
        float lz1L = z1L;
        float lz2L = z2L;
        float lz1R = z1R;
        float lz2R = z2R;

        float lbassLpL = bassLpL;
        float lbassLpR = bassLpR;
        const float lbassAlpha = (DspMode == 2) ? hyperBassAlpha : bassAlpha;
        float lairLpL = airLpL;
        float lairLpR = airLpR;
        const float lairAlpha = airAlpha;

        float lpz1L = pz1L;
        float lpz2L = pz2L;
        float lpz1R = pz1R;
        float lpz2R = pz2R;

        float lerLpL = erLpL;
        float lerLpR = erLpR;
        const float lerAirAlpha = erAirAlpha;
        int lItdW = itdWriteIdx;
        int lAirItdW = airItdWriteIdx;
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
        float airPL = startAirPanL;
        float airPR = startAirPanR;
        float airItdL = startAirItdL;
        float airItdR = startAirItdR;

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
                // "ĐỔI GIÓ" FULL-TOPPING 3-BAND HYPER-BINAURAL 3D ENGINE
                // =====================================================================
                // 1. Complementary 3-Band Split (<110 Hz Sub | 110 Hz-4.2 kHz Body | >4.2 kHz Air)
                lbassLpL += lbassAlpha * (inL - lbassLpL);
                lbassLpR += lbassAlpha * (inR - lbassLpR);
                const float aboveBassL = inL - lbassLpL;
                const float aboveBassR = inR - lbassLpR;

                lairLpL += lairAlpha * (aboveBassL - lairLpL);
                lairLpR += lairAlpha * (aboveBassR - lairLpR);
                const float bodyL = lairLpL;
                const float bodyR = lairLpR;
                const float airL = aboveBassL - lairLpL;
                const float airR = aboveBassR - lairLpR;

                // Band 1: Rock-solid Chest-Anchored Sub-Bass (+1.3 dB warm foundation, steady gain).
                const float bassCenter = 0.5f * (lbassLpL + lbassLpR);
                const float anchBassL =
                    (lbassLpL + (bassCenter - lbassLpL) * 0.88f) * kInvSqrt2 * bassGain * 1.15f;
                const float anchBassR =
                    (lbassLpR + (bassCenter - lbassLpR) * 0.88f) * kInvSqrt2 * bassGain * 1.15f;

                // Band 2: Main Vocal/Instrument Body on Living 3D Helix (M/S bloom + extreme ILD/ITD/Head-Shadow).
                const float midB = 0.5f * (bodyL + bodyR);
                const float sideB = 0.5f * (bodyL - bodyR) * sideScale;
                const float panBodyL = (midB + sideB) * pL * gain;
                const float panBodyR = (midB - sideB) * pR * gain;

                itdBufL[lItdW] = panBodyL;
                itdBufR[lItdW] = panBodyR;
                const float delBodyL = readFractionalDelay(itdBufL, lItdW, itdL);
                const float delBodyR = readFractionalDelay(itdBufR, lItdW, itdR);
                lItdW = (lItdW + 1) & kItdMask;

                const float yL = b0L * delBodyL + lz1L;
                lz1L = b1L * delBodyL - a1L * yL + lz2L;
                lz2L = b2L * delBodyL - a2L * yL;

                const float yR = b0R * delBodyR + lz1R;
                lz1R = b1R * delBodyR - a1R * yR + lz2R;
                lz2R = b2R * delBodyR - a2R * yR;

                const float shBodyL = delBodyL + (yL - delBodyL) * bqWetL;
                const float shBodyR = delBodyR + (yR - delBodyR) * bqWetR;

                // Band 3: Independent Counter-Orbiting Overhead Air Halo (> 4.2 kHz shimmer & breath).
                const float midA = 0.5f * (airL + airR);
                const float sideA = 0.5f * (airL - airR) * 1.25f;
                const float panAirL = (midA + sideA) * airPL * bassGain * 1.20f;
                const float panAirR = (midA - sideA) * airPR * bassGain * 1.20f;

                airItdBufL[lAirItdW] = panAirL;
                airItdBufR[lAirItdW] = panAirR;
                const float delAirL = readFractionalDelay(airItdBufL, lAirItdW, airItdL);
                const float delAirR = readFractionalDelay(airItdBufR, lAirItdW, airItdR);
                lAirItdW = (lAirItdW + 1) & kItdMask;

                const float upperL = shBodyL + delAirL;
                const float upperR = shBodyR + delAirR;

                // Blauert Dual-Range Pinna Cue (Overhead +4.5 dB @ 8.2 kHz / Rear -5.0 dB @ 2.8 kHz).
                const float pinL = pb0 * upperL + lpz1L;
                lpz1L = pb1 * upperL - pa1 * pinL + lpz2L;
                lpz2L = pb2 * upperL - pa2 * pinL;

                const float pinR = pb0 * upperR + lpz1R;
                lpz1R = pb1 * upperR - pa1 * pinR + lpz2R;
                lpz2R = pb2 * upperR - pa2 * pinR;

                // 8-Tap Asymmetric 3D Cinema Early Reflections (6.1 - 46.1 ms, cross-walled).
                erBufL[lErW] = pinL;
                erBufR[lErW] = pinR;
                float erOutL = 0.0f;
                float erOutR = 0.0f;
                if (erWet > 1e-4f) {
                    const float rawErL =
                        erBufL[(lErW - erL4) & kErMask] * 0.34f +
                        erBufL[(lErW - erL0) & kErMask] * -0.30f +
                        erBufR[(lErW - erL5) & kErMask] * 0.27f +
                        erBufR[(lErW - erL1) & kErMask] * -0.24f +
                        erBufL[(lErW - erL2) & kErMask] * 0.21f +
                        erBufR[(lErW - erL3) & kErMask] * -0.18f +
                        erBufL[(lErW - erL6) & kErMask] * 0.15f +
                        erBufR[(lErW - erL7) & kErMask] * -0.12f;
                    const float rawErR =
                        erBufR[(lErW - erR4) & kErMask] * 0.34f +
                        erBufR[(lErW - erR0) & kErMask] * -0.30f +
                        erBufL[(lErW - erR5) & kErMask] * 0.27f +
                        erBufL[(lErW - erR1) & kErMask] * -0.24f +
                        erBufR[(lErW - erR2) & kErMask] * 0.21f +
                        erBufL[(lErW - erR3) & kErMask] * -0.18f +
                        erBufR[(lErW - erR6) & kErMask] * 0.15f +
                        erBufL[(lErW - erR7) & kErMask] * -0.12f;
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

                const float pinL = pb0 * shL + lpz1L;
                lpz1L = pb1 * shL - pa1 * pinL + lpz2L;
                lpz2L = pb2 * shL - pa2 * pinL;

                const float pinR = pb0 * shR + lpz1R;
                lpz1R = pb1 * shR - pa1 * pinR + lpz2R;
                lpz2R = pb2 * shR - pa2 * pinR;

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

            // Jezar's Freeverb (8 parallel LP-comb + 4 series allpass per channel).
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

                const float revOutL = apL * wet1 + apR * wet2;
                const float revOutR = apR * wet1 + apL * wet2;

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
                airPL += airPanLStep;
                airPR += airPanRStep;
                airItdL += airItdLStep;
                airItdR += airItdRStep;
            }
        }

        z1L = flushDenormal(lz1L);
        z2L = flushDenormal(lz2L);
        z1R = flushDenormal(lz1R);
        z2R = flushDenormal(lz2R);
        if constexpr (DspMode >= 1) {
            bassLpL = flushDenormal(lbassLpL);
            bassLpR = flushDenormal(lbassLpR);
            pz1L = flushDenormal(lpz1L);
            pz2L = flushDenormal(lpz2L);
            pz1R = flushDenormal(lpz1R);
            pz2R = flushDenormal(lpz2R);
            erLpL = flushDenormal(lerLpL);
            erLpR = flushDenormal(lerLpR);
            itdWriteIdx = lItdW;
            erWriteIdx = lErW;
        }
        if constexpr (DspMode == 2) {
            airLpL = flushDenormal(lairLpL);
            airLpR = flushDenormal(lairLpR);
            airItdWriteIdx = lAirItdW;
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
        float pb0, float pb1, float pb2, float pa1, float pa2,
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
        float startAirPanL, float airPanLStep,
        float startAirPanR, float airPanRStep,
        float startAirItdL, float airItdLStep,
        float startAirItdR, float airItdRStep,
        float feedback, float damp1, float damp2,
        float wet1, float wet2
    ) noexcept {
        if (dspMode == 2) {
            if (runFreeverb) {
                processLoop<IsFloat, IsMono, 2, true>(
                    inPtr, outPtr, frames,
                    b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                    pb0, pb1, pb2, pa1, pa2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBassGain, bassGainStep,
                    startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                    startRvWet, rvWetStep, startSideScale, sideScaleStep,
                    startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                    startAirPanL, airPanLStep, startAirPanR, airPanRStep,
                    startAirItdL, airItdLStep, startAirItdR, airItdRStep,
                    feedback, damp1, damp2, wet1, wet2);
            } else {
                processLoop<IsFloat, IsMono, 2, false>(
                    inPtr, outPtr, frames,
                    b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                    pb0, pb1, pb2, pa1, pa2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBassGain, bassGainStep,
                    startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                    startRvWet, rvWetStep, startSideScale, sideScaleStep,
                    startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                    startAirPanL, airPanLStep, startAirPanR, airPanRStep,
                    startAirItdL, airItdLStep, startAirItdR, airItdRStep,
                    feedback, damp1, damp2, wet1, wet2);
            }
        } else if (dspMode == 1) {
            if (runFreeverb) {
                processLoop<IsFloat, IsMono, 1, true>(
                    inPtr, outPtr, frames,
                    b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                    pb0, pb1, pb2, pa1, pa2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBassGain, bassGainStep,
                    startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                    startRvWet, rvWetStep, startSideScale, sideScaleStep,
                    startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                    startAirPanL, airPanLStep, startAirPanR, airPanRStep,
                    startAirItdL, airItdLStep, startAirItdR, airItdRStep,
                    feedback, damp1, damp2, wet1, wet2);
            } else {
                processLoop<IsFloat, IsMono, 1, false>(
                    inPtr, outPtr, frames,
                    b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                    pb0, pb1, pb2, pa1, pa2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBassGain, bassGainStep,
                    startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                    startRvWet, rvWetStep, startSideScale, sideScaleStep,
                    startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                    startAirPanL, airPanLStep, startAirPanR, airPanRStep,
                    startAirItdL, airItdLStep, startAirItdR, airItdRStep,
                    feedback, damp1, damp2, wet1, wet2);
            }
        } else {
            if (runFreeverb) {
                processLoop<IsFloat, IsMono, 0, true>(
                    inPtr, outPtr, frames,
                    b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                    pb0, pb1, pb2, pa1, pa2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBassGain, bassGainStep,
                    startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                    startRvWet, rvWetStep, startSideScale, sideScaleStep,
                    startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                    startAirPanL, airPanLStep, startAirPanR, airPanRStep,
                    startAirItdL, airItdLStep, startAirItdR, airItdRStep,
                    feedback, damp1, damp2, wet1, wet2);
            } else {
                processLoop<IsFloat, IsMono, 0, false>(
                    inPtr, outPtr, frames,
                    b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                    pb0, pb1, pb2, pa1, pa2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBassGain, bassGainStep,
                    startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                    startRvWet, rvWetStep, startSideScale, sideScaleStep,
                    startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                    startAirPanL, airPanLStep, startAirPanR, airPanRStep,
                    startAirItdL, airItdLStep, startAirItdR, airItdRStep,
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
    jfloat pb0,
    jfloat pb1,
    jfloat pb2,
    jfloat pa1,
    jfloat pa2,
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
    jfloat startAirPanL,
    jfloat airPanLStep,
    jfloat startAirPanR,
    jfloat airPanRStep,
    jfloat startAirItdL,
    jfloat airItdLStep,
    jfloat startAirItdR,
    jfloat airItdRStep,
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
                pb0, pb1, pb2, pa1, pa2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                startAirPanL, airPanLStep, startAirPanR, airPanRStep,
                startAirItdL, airItdLStep, startAirItdR, airItdRStep,
                feedback, damp1, damp2, wet1, wet2);
        } else {
            core->dispatchModeAndReverb<true, false>(
                mode, runFreeverb, inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                pb0, pb1, pb2, pa1, pa2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                startAirPanL, airPanLStep, startAirPanR, airPanRStep,
                startAirItdL, airItdLStep, startAirItdR, airItdRStep,
                feedback, damp1, damp2, wet1, wet2);
        }
    } else {
        if (isMono) {
            core->dispatchModeAndReverb<false, true>(
                mode, runFreeverb, inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                pb0, pb1, pb2, pa1, pa2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                startAirPanL, airPanLStep, startAirPanR, airPanRStep,
                startAirItdL, airItdLStep, startAirItdR, airItdRStep,
                feedback, damp1, damp2, wet1, wet2);
        } else {
            core->dispatchModeAndReverb<false, false>(
                mode, runFreeverb, inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                pb0, pb1, pb2, pa1, pa2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                startAirPanL, airPanLStep, startAirPanR, airPanRStep,
                startAirItdL, airItdLStep, startAirItdR, airItdRStep,
                feedback, damp1, damp2, wet1, wet2);
        }
    }
}

}  // extern "C"
