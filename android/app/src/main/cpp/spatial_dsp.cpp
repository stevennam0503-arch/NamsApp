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
constexpr int kGhostBufSize = 2048;
constexpr int kGhostMask = kGhostBufSize - 1;
constexpr int kDopplerBufSize = 2048;
constexpr int kDopplerMask = kDopplerBufSize - 1;
constexpr int kMirageBufSize = 16384;
constexpr int kMirageMask = kMirageBufSize - 1;
constexpr int kShardBufSize = 32768;
constexpr int kShardMask = kShardBufSize - 1;
constexpr int kXtcBufSize = 64;
constexpr int kXtcMask = kXtcBufSize - 1;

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

inline float readGhostFractionalDelay(
    const float* __restrict buf,
    int writeIdx,
    float delaySamples
) noexcept {
    const float d = std::clamp(delaySamples, 1.0f, static_cast<float>(kGhostBufSize - 3));
    const int intD = static_cast<int>(d);
    const float frac = d - static_cast<float>(intD);
    const int idx0 = (writeIdx - intD) & kGhostMask;
    const int idx1 = (writeIdx - intD - 1) & kGhostMask;
    return buf[idx0] + (buf[idx1] - buf[idx0]) * frac;
}

inline float readDopplerFractionalDelay(
    const float* __restrict buf,
    int writeIdx,
    float delaySamples
) noexcept {
    const float d = std::clamp(delaySamples, 0.0f, static_cast<float>(kDopplerBufSize - 3));
    const int intD = static_cast<int>(d);
    const float frac = d - static_cast<float>(intD);
    const int idx0 = (writeIdx - intD) & kDopplerMask;
    const int idx1 = (writeIdx - intD - 1) & kDopplerMask;
    return buf[idx0] + (buf[idx1] - buf[idx0]) * frac;
}

inline void constantPowerAnglePan(float angleRad, float& outL, float& outR) noexcept {
    // Steep side-focused pan (asin(0.95*sin)) so each Mirage afterimage flashes sharply in its quadrant!
    const float raw = std::sin(angleRad);
    const float pan = std::clamp(std::asin(0.95f * raw) / 1.2532359f, -1.0f, 1.0f);
    const float theta = (pan + 1.0f) * 0.78539816f;
    float l = std::cos(theta);
    float r = std::sin(theta);
    if (l < 0.05f) l = 0.05f;
    if (r < 0.05f) r = 0.05f;
    const float invMag = 1.0f / std::sqrt(l * l + r * r);
    outL = l * invMag;
    outR = r * invMag;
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

    // 5. `fsz` 7-Effect Music-Reactive Director state (Hollow Twin, Abyss Vacuum,
    //    Doppler Counter-Vortex, Beat Gravity, Orbit Shards, Out-of-Head Halo + 5-Band Sensor).
    std::vector<float> ghostBuf;
    std::vector<float> dopplerBufL;
    std::vector<float> dopplerBufR;
    std::vector<float> mirageBuf;
    std::vector<float> shardBuf;
    float xtcBufL[kXtcBufSize] = {};
    float xtcBufR[kXtcBufSize] = {};
    int ghostWriteIdx = 0;
    int dopplerWriteIdx = 0;
    int mirageWriteIdx = 0;
    int shardWriteIdx = 0;
    int xtcWriteIdx = 0;

    // Hollow Twin (dual-rear contrasting singers) state.
    float gvHpLp = 0.0f;
    float gvBpLp = 0.0f;
    float gvHpAlpha = 0.036f;
    float gvBpAlpha = 0.56f;
    float ghostLfoA = 0.0f;
    float ghostLfoB = 1.9f;
    float ghostLfoIncA = 0.000068f;
    float ghostLfoIncB = 0.000093f;
    float ghostBaseL = 600.0f;
    float ghostModL = 77.0f;
    float ghostBaseR = 1272.0f;
    float ghostModR = 101.0f;
    float gApZ1L = 0.0f;
    float gApZ1R = 0.0f;
    float gDarkLpL = 0.0f;
    float gDarkLpR = 0.0f;
    float gDarkAlphaL = 0.39f;
    float gDarkAlphaR = 0.64f;
    float gContraLpL = 0.0f;
    float gContraLpR = 0.0f;
    float gContraAlpha = 0.21f;
    // Dedicated fixed rear-neck KEMAR Pinna notch (-5.5 dB @ 2.5 kHz, Q=1.15) for Hollow Twin.
    float grb0 = 1.0f, grb1 = 0.0f, grb2 = 0.0f, gra1 = 0.0f, gra2 = 0.0f;
    float grz1L = 0.0f, grz2L = 0.0f, grz1R = 0.0f, grz2R = 0.0f;

    // Abyss Vacuum (240 Hz suction HPF) state.
    float abyssHpLpL = 0.0f;
    float abyssHpLpR = 0.0f;
    float abyssHpAlpha = 0.031f;

    // Doppler Counter-Vortex (real variable-delay pitch-glide + counter-orbiting phantom) state.
    float dopBaseSamples = 240.0f;
    float dopModSamples = 86.0f;
    float dopDelayCur = 0.0f;
    float dopDelayAlpha = 0.0026f;
    float mHpLp = 0.0f;
    float mHpAlpha = 0.028f;
    float mLp1 = 0.0f;
    float mAlpha1 = 0.72f;
    int mTapCounter = 6240;

    // Orbit Shards (phrase-gap transient capture + 3-tap ping-pong Left -> Rear -> Right) state.
    float shardHpLp = 0.0f;
    float shardHpAlpha = 0.073f;
    float shardFastEnv = 0.0f;
    float shardSlowEnv = 0.0f;
    float shardFastAlpha = 0.0014f;
    float shardSlowAlpha = 0.00012f;
    float shardGate = 0.0f;
    float shardGateAlpha = 0.0035f;
    int shardHoldSamples = 0;
    int shardRefractorySamples = 0;
    int shardIdleSamples = 0;
    int shardHoldLen = 6960;
    int shardRefractoryLen = 20160;
    int shardIdleLen = 32640;
    int shardTap1 = 8880, shardTap2 = 17760, shardTap3 = 26640;
    float shardLp1 = 0.0f, shardLp2 = 0.0f, shardLp3 = 0.0f;
    float shardAlpha1 = 0.71f, shardAlpha2 = 0.34f, shardAlpha3 = 0.62f;

    // Out-of-Head Halo (Mid-Protected Side RACE + High-Mid Allpass Externalization Aura) state.
    int xtcTap = 11;
    float xtcLpL = 0.0f;
    float xtcLpR = 0.0f;
    float xtcApZ = 0.0f;
    float xtcLpAlpha = 0.37f;
    float xtcMidHpAlpha = 0.10f;

    // 5-Band Raw Input Acoustic Sensor state.
    float sensSubLp = 0.0f;
    float sensVocHpLp = 0.0f;
    float sensVocBp = 0.0f;
    float sensHiLp = 0.0f;
    float sensHiLp2 = 0.0f;
    float sensSubAlpha = 0.019f;
    float sensVocHpAlpha = 0.038f;
    float sensVocLpAlpha = 0.36f;
    float sensHiAlpha = 0.44f;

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
        ghostBuf.assign(static_cast<size_t>(kGhostBufSize), 0.0f);
        dopplerBufL.assign(static_cast<size_t>(kDopplerBufSize), 0.0f);
        dopplerBufR.assign(static_cast<size_t>(kDopplerBufSize), 0.0f);
        mirageBuf.assign(static_cast<size_t>(kMirageBufSize), 0.0f);
        shardBuf.assign(static_cast<size_t>(kShardBufSize), 0.0f);

        constexpr double kTwoPi = 6.283185307179586;
        const double sr = static_cast<double>(sampleRate);
        bassAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 120.0 / sr));
        hyperBassAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 85.0 / sr));
        erAirAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 6500.0 / sr));

        // 1. Hollow Twin coefficients (Haas-free symmetric 18.0ms +/-2.2ms vs 22.5ms +/-2.6ms, warm vs airy).
        gvHpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 260.0 / sr));
        gvBpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 6200.0 / sr));
        ghostLfoIncA = static_cast<float>(kTwoPi * 0.47 / sr);
        ghostLfoIncB = static_cast<float>(kTwoPi * 0.73 / sr);
        ghostBaseL = static_cast<float>(0.0180 * sr);
        ghostModL = static_cast<float>(0.0022 * sr);
        ghostBaseR = static_cast<float>(0.0225 * sr);
        ghostModR = static_cast<float>(0.0026 * sr);
        gDarkAlphaL = static_cast<float>(1.0 - std::exp(-kTwoPi * 4400.0 / sr));
        gDarkAlphaR = static_cast<float>(1.0 - std::exp(-kTwoPi * 6800.0 / sr));
        gContraAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 1800.0 / sr));

        // Fixed rear-neck KEMAR Pinna notch (-5.5 dB @ 2500 Hz, Q = 1.15).
        {
            const double safeFreq = std::clamp(2500.0, 20.0, sr * 0.45);
            const double amp = std::pow(10.0, -5.5 / 40.0);
            const double omega = kTwoPi * safeFreq / sr;
            const double cosW = std::cos(omega);
            const double sinW = std::sin(omega);
            const double alpha = sinW / (2.0 * 1.15);
            const double invA0 = 1.0 / (1.0 + alpha / amp);
            grb0 = static_cast<float>((1.0 + alpha * amp) * invA0);
            grb1 = static_cast<float>((-2.0 * cosW) * invA0);
            grb2 = static_cast<float>((1.0 - alpha * amp) * invA0);
            gra1 = static_cast<float>((-2.0 * cosW) * invA0);
            gra2 = static_cast<float>((1.0 - alpha / amp) * invA0);
        }

        // 2. Abyss Vacuum (195 Hz deep cavern suction HPF).
        abyssHpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 195.0 / sr));

        // 3. Doppler Counter-Vortex (8.0 ms +/- 4.6 ms real +/-55-70c Doppler glide + 115 ms counter-orbit phantom).
        dopBaseSamples = static_cast<float>(0.0080 * sr);
        dopModSamples = static_cast<float>(0.0046 * sr);
        dopDelayAlpha = static_cast<float>(1.0 - std::exp(-1.0 / std::max(1.0, 0.0045 * sr)));
        mHpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 260.0 / sr));
        mAlpha1 = static_cast<float>(1.0 - std::exp(-kTwoPi * 8800.0 / sr));
        mTapCounter = std::clamp(static_cast<int>(std::lround(0.115 * sr)), 1, kMirageBufSize - 2);

        // 4. Orbit Shards (580 Hz crystal HPF, 140 ms burst, 420 ms refractory, 680 ms sustain fallback, 185/370/555 ms ping-pong).
        shardHpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 580.0 / sr));
        shardFastAlpha = static_cast<float>(1.0 - std::exp(-1.0 / std::max(1.0, 0.015 * sr)));
        shardSlowAlpha = static_cast<float>(1.0 - std::exp(-1.0 / std::max(1.0, 0.180 * sr)));
        shardGateAlpha = static_cast<float>(1.0 - std::exp(-1.0 / std::max(1.0, 0.006 * sr)));
        shardHoldLen = std::max(128, static_cast<int>(std::lround(0.140 * sr)));
        shardRefractoryLen = std::max(256, static_cast<int>(std::lround(0.420 * sr)));
        shardIdleLen = std::max(512, static_cast<int>(std::lround(0.680 * sr)));
        shardTap1 = std::clamp(static_cast<int>(std::lround(0.185 * sr)), 1, kShardBufSize - 2);
        shardTap2 = std::clamp(static_cast<int>(std::lround(0.370 * sr)), 1, kShardBufSize - 2);
        shardTap3 = std::clamp(static_cast<int>(std::lround(0.555 * sr)), 1, kShardBufSize - 2);
        shardAlpha1 = static_cast<float>(1.0 - std::exp(-kTwoPi * 9500.0 / sr));
        shardAlpha2 = static_cast<float>(1.0 - std::exp(-kTwoPi * 3200.0 / sr));
        shardAlpha3 = static_cast<float>(1.0 - std::exp(-kTwoPi * 7400.0 / sr));

        // 5. Out-of-Head Halo (Mid-Protected Side RACE 0.24 ms < 3.5 kHz + > 800 Hz Allpass Externalization Aura).
        xtcTap = std::clamp(static_cast<int>(std::lround(0.00024 * sr)), 1, kXtcBufSize - 2);
        xtcLpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 3500.0 / sr));
        xtcMidHpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 800.0 / sr));

        // 6. 5-Band Raw Input Sensor.
        sensSubAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 150.0 / sr));
        sensVocHpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 300.0 / sr));
        sensVocLpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 3400.0 / sr));
        sensHiAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 4500.0 / sr));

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
        ghostWriteIdx = 0;
        dopplerWriteIdx = 0;
        mirageWriteIdx = 0;
        shardWriteIdx = 0;
        xtcWriteIdx = 0;
        gvHpLp = gvBpLp = 0.0f;
        ghostLfoA = 0.0f;
        ghostLfoB = 1.9f;
        gApZ1L = gApZ1R = 0.0f;
        gDarkLpL = gDarkLpR = 0.0f;
        gContraLpL = gContraLpR = 0.0f;
        grz1L = grz2L = grz1R = grz2R = 0.0f;
        abyssHpLpL = abyssHpLpR = 0.0f;
        dopDelayCur = 0.0f;
        mHpLp = mLp1 = 0.0f;
        shardHpLp = 0.0f;
        shardFastEnv = shardSlowEnv = shardGate = 0.0f;
        shardHoldSamples = shardRefractorySamples = shardIdleSamples = 0;
        shardLp1 = shardLp2 = shardLp3 = 0.0f;
        xtcLpL = xtcLpR = xtcApZ = 0.0f;
        sensSubLp = sensVocHpLp = sensVocBp = sensHiLp = sensHiLp2 = 0.0f;
        std::memset(itdBufL, 0, sizeof(itdBufL));
        std::memset(itdBufR, 0, sizeof(itdBufR));
        std::memset(erBufL, 0, sizeof(erBufL));
        std::memset(erBufR, 0, sizeof(erBufR));
        std::memset(xtcBufL, 0, sizeof(xtcBufL));
        std::memset(xtcBufR, 0, sizeof(xtcBufR));
        if (!ghostBuf.empty()) std::memset(ghostBuf.data(), 0, ghostBuf.size() * sizeof(float));
        if (!dopplerBufL.empty()) std::memset(dopplerBufL.data(), 0, dopplerBufL.size() * sizeof(float));
        if (!dopplerBufR.empty()) std::memset(dopplerBufR.data(), 0, dopplerBufR.size() * sizeof(float));
        if (!mirageBuf.empty()) std::memset(mirageBuf.data(), 0, mirageBuf.size() * sizeof(float));
        if (!shardBuf.empty()) std::memset(shardBuf.data(), 0, shardBuf.size() * sizeof(float));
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

    template <bool IsFloat, bool IsMono, bool RunFreeverb>
    void processFszLoop(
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
        float startGhostMix, float ghostMixStep,
        float startAbyssMix, float abyssMixStep,
        float startDopplerMix, float dopplerMixStep,
        float startShardMix, float shardMixStep,
        float startHaloMix, float haloMixStep,
        float orbitPhaseRad, float orbitPhaseStep,
        float feedback, float damp1, float damp2,
        float wet1, float wet2,
        float telemetryOut[5]
    ) noexcept {
        float lz1L = z1L, lz2L = z2L, lz1R = z1R, lz2R = z2R;
        float lp1z1L = p1z1L, lp1z2L = p1z2L, lp1z1R = p1z1R, lp1z2R = p1z2R;
        float lp2z1L = p2z1L, lp2z2L = p2z2L, lp2z1R = p2z1R, lp2z2R = p2z2R;
        float lbassLpL = bassLpL, lbassLpR = bassLpR;
        const float lbassAlpha = hyperBassAlpha;
        float lerLpL = erLpL, lerLpR = erLpR;
        const float lerAirAlpha = erAirAlpha;
        int lItdW = itdWriteIdx;
        int lErW = erWriteIdx;
        int lGhostW = ghostWriteIdx;
        int lDopW = dopplerWriteIdx;
        int lMirageW = mirageWriteIdx;
        int lShardW = shardWriteIdx;
        int lXtcW = xtcWriteIdx;

        const int erL0 = erTapL[0], erL1 = erTapL[1], erL2 = erTapL[2], erL3 = erTapL[3];
        const int erL4 = erTapL[4], erL5 = erTapL[5], erL6 = erTapL[6], erL7 = erTapL[7];
        const int erR0 = erTapR[0], erR1 = erTapR[1], erR2 = erTapR[2], erR3 = erTapR[3];
        const int erR4 = erTapR[4], erR5 = erTapR[5], erR6 = erTapR[6], erR7 = erTapR[7];

        float lgvHpLp = gvHpLp, lgvBpLp = gvBpLp;
        float lGhostLfoA = ghostLfoA, lGhostLfoB = ghostLfoB;
        float lgApZ1L = gApZ1L, lgApZ1R = gApZ1R;
        float lgDarkLpL = gDarkLpL, lgDarkLpR = gDarkLpR;
        float lgContraLpL = gContraLpL, lgContraLpR = gContraLpR;
        float lgrz1L = grz1L, lgrz2L = grz2L, lgrz1R = grz1R, lgrz2R = grz2R;

        float lAbyssHpLpL = abyssHpLpL, lAbyssHpLpR = abyssHpLpR;
        float lDopDelay = dopDelayCur;
        float lmHpLp = mHpLp, lmLp1 = mLp1;
        float lShardHpLp = shardHpLp;
        float lShardFastEnv = shardFastEnv, lShardSlowEnv = shardSlowEnv, lShardGate = shardGate;
        int lShardHold = shardHoldSamples, lShardRefrac = shardRefractorySamples, lShardIdle = shardIdleSamples;
        float lShardLp1 = shardLp1, lShardLp2 = shardLp2, lShardLp3 = shardLp3;
        float lXtcLpL = xtcLpL, lXtcLpR = xtcLpR, lXtcApZ = xtcApZ;

        float lSensSubLp = sensSubLp;
        float lSensVocHpLp = sensVocHpLp;
        float lSensVocBp = sensVocBp;
        float lSensHiLp = sensHiLp;
        float lSensHiLp2 = sensHiLp2;
        float accMidSq = 0.0f, accSideSq = 0.0f, accSubSq = 0.0f, accVocSq = 0.0f, accHiSq = 0.0f;

        const float invFrames = 1.0f / static_cast<float>(std::max(1, frames));
        const float endOrbitPhase = orbitPhaseRad + orbitPhaseStep * static_cast<float>(frames);
        float curOrbitSin = std::sin(orbitPhaseRad);
        const float orbitSinStep = (std::sin(endOrbitPhase) - curOrbitSin) * invFrames;
        float curCPanL, curCPanR, endCPanL, endCPanR;
        constantPowerAnglePan(-orbitPhaseRad + 1.5707963f, curCPanL, curCPanR);
        constantPowerAnglePan(-endOrbitPhase + 1.5707963f, endCPanL, endCPanR);
        const float cPanLStep = (endCPanL - curCPanL) * invFrames;
        const float cPanRStep = (endCPanR - curCPanR) * invFrames;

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
        float ghostMix = startGhostMix;
        float abyssMix = startAbyssMix;
        float dopplerMix = startDopplerMix;
        float shardMix = startShardMix;
        float haloMix = startHaloMix;

        float* __restrict gBuf = ghostBuf.data();
        float* __restrict dBufL = dopplerBufL.data();
        float* __restrict dBufR = dopplerBufR.data();
        float* __restrict mBuf = mirageBuf.data();
        float* __restrict sBuf = shardBuf.data();
        float* __restrict cMemL = combMemL.data();
        float* __restrict cMemR = combMemR.data();
        float* __restrict aMemL = apMemL.data();
        float* __restrict aMemR = apMemR.data();

        const auto* __restrict in16 = reinterpret_cast<const int16_t*>(inPtr);
        auto* __restrict out16 = reinterpret_cast<int16_t*>(outPtr);
        const auto* __restrict inF = reinterpret_cast<const float*>(inPtr);
        auto* __restrict outF = reinterpret_cast<float*>(outPtr);

        constexpr float kTwoPiF = 6.2831853f;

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

            // 1. Raw 5-Band Acoustic Sensor (always measures dry input -> zero feedback loop!).
            const float midRaw = 0.5f * (inL + inR);
            const float sideRaw = 0.5f * (inL - inR);
            lSensSubLp += sensSubAlpha * (midRaw - lSensSubLp);
            lSensVocHpLp += sensVocHpAlpha * (midRaw - lSensVocHpLp);
            lSensVocBp += sensVocLpAlpha * ((midRaw - lSensVocHpLp) - lSensVocBp);
            lSensHiLp += sensHiAlpha * (midRaw - lSensHiLp);
            const float hiStage1 = midRaw - lSensHiLp;
            lSensHiLp2 += sensHiAlpha * (hiStage1 - lSensHiLp2);
            const float hiRaw = hiStage1 - lSensHiLp2;

            accMidSq += midRaw * midRaw;
            accSideSq += sideRaw * sideRaw;
            accSubSq += lSensSubLp * lSensSubLp;
            accVocSq += lSensVocBp * lSensVocBp;
            accHiSq += hiRaw * hiRaw;

            // 2. Sub-bass Anchor (< 85 Hz): 38% center + 62% sweeping (zero ear-suction "ù tai"!).
            lbassLpL += lbassAlpha * (inL - lbassLpL);
            lbassLpR += lbassAlpha * (inR - lbassLpR);
            const float dirInL = inL - lbassLpL;
            const float dirInR = inR - lbassLpR;

            const float bassMono = 0.5f * (lbassLpL + lbassLpR);
            const float anchSubL = bassMono * kInvSqrt2 * bassGain;
            const float anchSubR = bassMono * kInvSqrt2 * bassGain;
            const float sweepSubL = bassMono * pL * bassGain;
            const float sweepSubR = bassMono * pR * bassGain;
            const float finalSubL = anchSubL * 0.38f + sweepSubL * 0.62f;
            const float finalSubR = anchSubR * 0.38f + sweepSubR * 0.62f;

            // 3. HOLLOW TWIN (260 Hz - 6.2 kHz Mid Band -> 94% hollowed center + 2 contrasting rear singers).
            lgvHpLp += gvHpAlpha * (midRaw - lgvHpLp);
            lgvBpLp += gvBpAlpha * ((midRaw - lgvHpLp) - lgvBpLp);
            gBuf[lGhostW] = lgvBpLp;

            float mainL = dirInL;
            float mainR = dirInR;
            float ghostOutL = 0.0f;
            float ghostOutR = 0.0f;
            if (ghostMix > 1e-4f) {
                const float duck = lgvBpLp * (0.94f * ghostMix);
                mainL -= duck;
                mainR -= duck;

                lGhostLfoA += ghostLfoIncA;
                if (lGhostLfoA >= kTwoPiF) lGhostLfoA -= kTwoPiF;
                lGhostLfoB += ghostLfoIncB;
                if (lGhostLfoB >= kTwoPiF) lGhostLfoB -= kTwoPiF;

                const float dL = ghostBaseL + ghostModL * std::sin(lGhostLfoA);
                const float dR = ghostBaseR + ghostModR * std::sin(lGhostLfoB);
                const float rawGL = readGhostFractionalDelay(gBuf, lGhostW, dL);
                const float rawGR = readGhostFractionalDelay(gBuf, lGhostW, dR);

                const float apGL = 0.70f * rawGL + lgApZ1L;
                lgApZ1L = rawGL - 0.70f * apGL;
                const float apGR = -0.70f * rawGR + lgApZ1R;
                lgApZ1R = rawGR + 0.70f * apGR;

                lgDarkLpL += gDarkAlphaL * (apGL - lgDarkLpL);
                lgDarkLpR += gDarkAlphaR * (apGR - lgDarkLpR);

                const float rearGL = grb0 * lgDarkLpL + lgrz1L;
                lgrz1L = grb1 * lgDarkLpL - gra1 * rearGL + lgrz2L;
                lgrz2L = grb2 * lgDarkLpL - gra2 * rearGL;

                const float rearGR = grb0 * lgDarkLpR + lgrz1R;
                lgrz1R = grb1 * lgDarkLpR - gra1 * rearGR + lgrz2R;
                lgrz2R = grb2 * lgDarkLpR - gra2 * rearGR;

                lgContraLpL += gContraAlpha * (rearGL - lgContraLpL);
                lgContraLpR += gContraAlpha * (rearGR - lgContraLpR);

                ghostOutL = (rearGL * 1.03f + lgContraLpR * 0.10f) * ghostMix * gain;
                ghostOutR = (rearGR * 0.93f + lgContraLpL * 0.10f) * ghostMix * gain;
            }
            lGhostW = (lGhostW + 1) & kGhostMask;

            // 4. Primary 6-Direction Binaural Point-Source Path.
            const float midD = 0.5f * (mainL + mainR);
            const float sideD = 0.5f * (mainL - mainR) * sideScale;
            const float panLIn = (midD + sideD) * pL * gain;
            const float panRIn = (midD - sideD) * pR * gain;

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

            const float p1L = p1b0 * shL + lp1z1L;
            lp1z1L = p1b1 * shL - p1a1 * p1L + lp1z2L;
            lp1z2L = p1b2 * shL - p1a2 * p1L;

            const float p1R = p1b0 * shR + lp1z1R;
            lp1z1R = p1b1 * shR - p1a1 * p1R + lp1z2R;
            lp1z2R = p1b2 * shR - p1a2 * p1R;

            float pinL = p2b0 * p1L + lp2z1L;
            lp2z1L = p2b1 * p1L - p2a1 * pinL + lp2z2L;
            lp2z2L = p2b2 * p1L - p2a2 * pinL;

            float pinR = p2b0 * p1R + lp2z1R;
            lp2z1R = p2b1 * p1R - p2a1 * pinR + lp2z2R;
            lp2z2R = p2b2 * p1R - p2a2 * pinR;

            // 5. DOPPLER COUNTER-VORTEX: per-sample smooth +/-55-70c Doppler glide + counter-orbiting phantom!
            dBufL[lDopW] = pinL;
            dBufR[lDopW] = pinR;
            const float dTarget = dopplerMix * (dopBaseSamples - dopModSamples * curOrbitSin);
            lDopDelay += dopDelayAlpha * (dTarget - lDopDelay);
            if (lDopDelay > 0.1f) {
                pinL = readDopplerFractionalDelay(dBufL, lDopW, lDopDelay);
                pinR = readDopplerFractionalDelay(dBufR, lDopW, lDopDelay);
            }
            lDopW = (lDopW + 1) & kDopplerMask;

            const float dirMono = 0.5f * (dirInL + dirInR);
            lmHpLp += mHpAlpha * (dirMono - lmHpLp);
            mBuf[lMirageW] = dirMono - lmHpLp;
            float counterOutL = 0.0f;
            float counterOutR = 0.0f;
            if (dopplerMix > 1e-4f) {
                const float tC = mBuf[(lMirageW - mTapCounter) & kMirageMask];
                lmLp1 += mAlpha1 * (tC - lmLp1);
                counterOutL = lmLp1 * 0.72f * curCPanL * dopplerMix * gain;
                counterOutR = lmLp1 * 0.72f * curCPanR * dopplerMix * gain;
            }
            lMirageW = (lMirageW + 1) & kMirageMask;

            // 6. ORBIT SHARDS: 580 Hz crystal slice bouncing Left -> Behind Neck -> Right (+ sustain fallback)!
            lShardHpLp += shardHpAlpha * (lgvBpLp - lShardHpLp);
            const float shardSrc = lgvBpLp - lShardHpLp;
            const float absVoc = std::fabs(lgvBpLp);
            lShardFastEnv += shardFastAlpha * (absVoc - lShardFastEnv);
            lShardSlowEnv += shardSlowAlpha * (absVoc - lShardSlowEnv);
            if (lShardRefrac > 0) --lShardRefrac;
            if (lShardHold > 0) --lShardHold;
            if (lShardRefrac == 0 && lShardFastEnv > 0.014f) {
                ++lShardIdle;
                if (lShardFastEnv > lShardSlowEnv * 1.10f || lShardIdle >= shardIdleLen) {
                    lShardHold = shardHoldLen;
                    lShardRefrac = shardRefractoryLen;
                    lShardIdle = 0;
                }
            } else if (lShardFastEnv <= 0.014f) {
                lShardIdle = 0;
            }
            const float gateTgt = (lShardHold > 0) ? 1.0f : 0.0f;
            lShardGate += shardGateAlpha * (gateTgt - lShardGate);
            sBuf[lShardW] = shardSrc * lShardGate;

            float shardOutL = 0.0f;
            float shardOutR = 0.0f;
            if (shardMix > 1e-4f) {
                const float s1 = sBuf[(lShardW - shardTap1) & kShardMask];
                const float s2 = sBuf[(lShardW - shardTap2) & kShardMask];
                const float s3 = sBuf[(lShardW - shardTap3) & kShardMask];
                lShardLp1 += shardAlpha1 * (s1 - lShardLp1);
                lShardLp2 += shardAlpha2 * (s2 - lShardLp2);
                lShardLp3 += shardAlpha3 * (s3 - lShardLp3);
                shardOutL = (lShardLp1 * 0.68f * 0.96f + lShardLp2 * 0.56f * 0.56f + lShardLp3 * 0.54f * 0.08f) * shardMix * gain;
                shardOutR = (lShardLp1 * 0.68f * 0.08f + lShardLp2 * 0.56f * 0.56f + lShardLp3 * 0.54f * 0.96f) * shardMix * gain;
            }
            lShardW = (lShardW + 1) & kShardMask;

            // 7. Directional Early Reflections (switches to wider external studio wall taps for HALO!).
            erBufL[lErW] = pinL;
            erBufR[lErW] = pinR;
            float erOutL = 0.0f;
            float erOutR = 0.0f;
            if (erWet > 1e-4f) {
                float rawErL;
                float rawErR;
                if (haloMix > 0.4f) {
                    rawErL =
                        erBufL[(lErW - erL0) & kErMask] * 0.46f +
                        erBufR[(lErW - erL1) & kErMask] * -0.34f +
                        erBufL[(lErW - erL2) & kErMask] * 0.28f +
                        erBufR[(lErW - erL3) & kErMask] * -0.22f;
                    rawErR =
                        erBufR[(lErW - erR0) & kErMask] * 0.46f +
                        erBufL[(lErW - erR1) & kErMask] * -0.34f +
                        erBufR[(lErW - erR2) & kErMask] * 0.28f +
                        erBufL[(lErW - erR3) & kErMask] * -0.22f;
                } else {
                    rawErL =
                        erBufL[(lErW - erL4) & kErMask] * 0.44f +
                        erBufL[(lErW - erL5) & kErMask] * -0.34f +
                        erBufL[(lErW - erL6) & kErMask] * 0.28f +
                        erBufR[(lErW - erL7) & kErMask] * -0.18f;
                    rawErR =
                        erBufR[(lErW - erR4) & kErMask] * 0.44f +
                        erBufR[(lErW - erR5) & kErMask] * -0.34f +
                        erBufR[(lErW - erR6) & kErMask] * 0.28f +
                        erBufL[(lErW - erR7) & kErMask] * -0.18f;
                }
                lerLpL += lerAirAlpha * (rawErL - lerLpL);
                lerLpR += lerAirAlpha * (rawErR - lerLpR);
                erOutL = lerLpL * erWet;
                erOutR = lerLpR * erWet;
            }
            lErW = (lErW + 1) & kErMask;

            float directL = pinL + finalSubL + erOutL + ghostOutL + counterOutL + shardOutL;
            float directR = pinR + finalSubR + erOutR + ghostOutR + counterOutR + shardOutR;

            // 8. ABYSS VACUUM 195 Hz deep cavern suction HPF (pulls chest bass into the black hole!).
            lAbyssHpLpL += abyssHpAlpha * (directL - lAbyssHpLpL);
            lAbyssHpLpR += abyssHpAlpha * (directR - lAbyssHpLpR);
            if (abyssMix > 1e-4f) {
                const float vac = 0.84f * abyssMix;
                directL -= lAbyssHpLpL * vac;
                directR -= lAbyssHpLpR * vac;
            }

            // 9. OUT-OF-HEAD HALO: Mid-Protected Side RACE + High-Mid Allpass Externalization Aura (0% vocal comb!).
            const float hMid = 0.5f * (directL + directR);
            const float hSide = 0.5f * (directL - directR);
            xtcBufL[lXtcW] = hSide;
            lXtcLpR += xtcMidHpAlpha * (hMid - lXtcLpR);
            const float midAir = hMid - lXtcLpR;
            const float apMidAir = 0.60f * midAir + lXtcApZ;
            lXtcApZ = midAir - 0.60f * apMidAir;
            if (haloMix > 1e-4f) {
                const float delSide = xtcBufL[(lXtcW - xtcTap) & kXtcMask];
                lXtcLpL += xtcLpAlpha * (delSide - lXtcLpL);
                const float sideEnh = hSide + (0.58f * haloMix) * lXtcLpL + (0.18f * haloMix) * apMidAir;
                directL = hMid + sideEnh;
                directR = hMid - sideEnh;
            }
            lXtcW = (lXtcW + 1) & kXtcMask;

            // 10. Adaptive Freeverb: source-panned when intimate/dry, blooming wide 360 deg in Abyss!
            float procL;
            float procR;
            if constexpr (RunFreeverb) {
                const float revFeedL = pinL + ghostOutL * 0.40f + counterOutL * 0.25f + shardOutL * 0.35f;
                const float revFeedR = pinR + ghostOutR * 0.40f + counterOutR * 0.25f + shardOutR * 0.35f;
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
                const float voidOpen = std::clamp((rvWet - 0.16f) * 5.0f, 0.0f, 1.0f);
                revOutL *= ((0.25f + 0.75f * pL) * (1.0f - voidOpen) + voidOpen);
                revOutR *= ((0.25f + 0.75f * pR) * (1.0f - voidOpen) + voidOpen);

                procL = directL + (revOutL - directL) * rvWet;
                procR = directR + (revOutR - directR) * rvWet;
            } else {
                procL = directL;
                procR = directR;
            }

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
            bassGain += bassGainStep;
            bqWetL += bqWetLStep;
            bqWetR += bqWetRStep;
            rvWet += rvWetStep;
            sideScale += sideScaleStep;
            itdL += itdLStep;
            itdR += itdRStep;
            erWet += erWetStep;
            ghostMix += ghostMixStep;
            abyssMix += abyssMixStep;
            dopplerMix += dopplerMixStep;
            shardMix += shardMixStep;
            haloMix += haloMixStep;
            curOrbitSin += orbitSinStep;
            curCPanL += cPanLStep;
            curCPanR += cPanRStep;
        }

        z1L = flushDenormal(lz1L); z2L = flushDenormal(lz2L);
        z1R = flushDenormal(lz1R); z2R = flushDenormal(lz2R);
        bassLpL = flushDenormal(lbassLpL); bassLpR = flushDenormal(lbassLpR);
        p1z1L = flushDenormal(lp1z1L); p1z2L = flushDenormal(lp1z2L);
        p1z1R = flushDenormal(lp1z1R); p1z2R = flushDenormal(lp1z2R);
        p2z1L = flushDenormal(lp2z1L); p2z2L = flushDenormal(lp2z2L);
        p2z1R = flushDenormal(lp2z1R); p2z2R = flushDenormal(lp2z2R);
        erLpL = flushDenormal(lerLpL); erLpR = flushDenormal(lerLpR);
        itdWriteIdx = lItdW;
        erWriteIdx = lErW;
        ghostWriteIdx = lGhostW;
        dopplerWriteIdx = lDopW;
        mirageWriteIdx = lMirageW;
        shardWriteIdx = lShardW;
        xtcWriteIdx = lXtcW;
        gvHpLp = flushDenormal(lgvHpLp);
        gvBpLp = flushDenormal(lgvBpLp);
        ghostLfoA = lGhostLfoA;
        ghostLfoB = lGhostLfoB;
        gApZ1L = flushDenormal(lgApZ1L); gApZ1R = flushDenormal(lgApZ1R);
        gDarkLpL = flushDenormal(lgDarkLpL); gDarkLpR = flushDenormal(lgDarkLpR);
        gContraLpL = flushDenormal(lgContraLpL); gContraLpR = flushDenormal(lgContraLpR);
        grz1L = flushDenormal(lgrz1L); grz2L = flushDenormal(lgrz2L);
        grz1R = flushDenormal(lgrz1R); grz2R = flushDenormal(lgrz2R);
        abyssHpLpL = flushDenormal(lAbyssHpLpL); abyssHpLpR = flushDenormal(lAbyssHpLpR);
        dopDelayCur = lDopDelay;
        mHpLp = flushDenormal(lmHpLp); mLp1 = flushDenormal(lmLp1);
        shardHpLp = flushDenormal(lShardHpLp);
        shardFastEnv = flushDenormal(lShardFastEnv); shardSlowEnv = flushDenormal(lShardSlowEnv);
        shardGate = lShardGate; shardHoldSamples = lShardHold; shardRefractorySamples = lShardRefrac; shardIdleSamples = lShardIdle;
        shardLp1 = flushDenormal(lShardLp1); shardLp2 = flushDenormal(lShardLp2); shardLp3 = flushDenormal(lShardLp3);
        xtcLpL = flushDenormal(lXtcLpL); xtcLpR = flushDenormal(lXtcLpR); xtcApZ = flushDenormal(lXtcApZ);
        sensSubLp = flushDenormal(lSensSubLp);
        sensVocHpLp = flushDenormal(lSensVocHpLp);
        sensVocBp = flushDenormal(lSensVocBp);
        sensHiLp = flushDenormal(lSensHiLp);
        sensHiLp2 = flushDenormal(lSensHiLp2);
        if constexpr (RunFreeverb) {
            for (int c = 0; c < kNumCombs; ++c) {
                combStoreL[c] = flushDenormal(combStoreL[c]);
                combStoreR[c] = flushDenormal(combStoreR[c]);
            }
        }

        const float invN = 1.0f / static_cast<float>(std::max(1, frames));
        telemetryOut[0] = std::sqrt(accMidSq * invN);
        telemetryOut[1] = std::sqrt(accSideSq * invN);
        telemetryOut[2] = std::sqrt(accSubSq * invN);
        telemetryOut[3] = std::sqrt(accVocSq * invN);
        telemetryOut[4] = std::sqrt(accHiSq * invN);
    }

    template <bool IsFloat, bool IsMono>
    void dispatchFsz(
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
        float startGhostMix, float ghostMixStep,
        float startAbyssMix, float abyssMixStep,
        float startDopplerMix, float dopplerMixStep,
        float startShardMix, float shardMixStep,
        float startHaloMix, float haloMixStep,
        float orbitPhaseRad, float orbitPhaseStep,
        float feedback, float damp1, float damp2,
        float wet1, float wet2,
        float telemetryOut[5]
    ) noexcept {
        if (runFreeverb) {
            processFszLoop<IsFloat, IsMono, true>(
                inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                startGhostMix, ghostMixStep, startAbyssMix, abyssMixStep,
                startDopplerMix, dopplerMixStep, startShardMix, shardMixStep,
                startHaloMix, haloMixStep, orbitPhaseRad, orbitPhaseStep,
                feedback, damp1, damp2, wet1, wet2, telemetryOut);
        } else {
            processFszLoop<IsFloat, IsMono, false>(
                inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                startGhostMix, ghostMixStep, startAbyssMix, abyssMixStep,
                startDopplerMix, dopplerMixStep, startShardMix, shardMixStep,
                startHaloMix, haloMixStep, orbitPhaseRad, orbitPhaseStep,
                feedback, damp1, damp2, wet1, wet2, telemetryOut);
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

JNIEXPORT void JNICALL
Java_com_example_eight_1d_1pulse_1player_NativeSpatialDsp_nativeProcessFszBlock(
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
    jfloat startGhostMix,
    jfloat ghostMixStep,
    jfloat startAbyssMix,
    jfloat abyssMixStep,
    jfloat startDopplerMix,
    jfloat dopplerMixStep,
    jfloat startShardMix,
    jfloat shardMixStep,
    jfloat startHaloMix,
    jfloat haloMixStep,
    jfloat orbitPhaseRad,
    jfloat orbitPhaseStep,
    jfloat roomSize,
    jfloat damp,
    jfloat width,
    jfloatArray telemetryOut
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
    float telemetry[5] = {0.0f, 0.0f, 0.0f, 0.0f, 0.0f};

    if (isFloatPcm) {
        if (isMono) {
            core->dispatchFsz<true, true>(
                runFreeverb, inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                startGhostMix, ghostMixStep, startAbyssMix, abyssMixStep,
                startDopplerMix, dopplerMixStep, startShardMix, shardMixStep,
                startHaloMix, haloMixStep, orbitPhaseRad, orbitPhaseStep,
                feedback, damp1, damp2, wet1, wet2, telemetry);
        } else {
            core->dispatchFsz<true, false>(
                runFreeverb, inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                startGhostMix, ghostMixStep, startAbyssMix, abyssMixStep,
                startDopplerMix, dopplerMixStep, startShardMix, shardMixStep,
                startHaloMix, haloMixStep, orbitPhaseRad, orbitPhaseStep,
                feedback, damp1, damp2, wet1, wet2, telemetry);
        }
    } else {
        if (isMono) {
            core->dispatchFsz<false, true>(
                runFreeverb, inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                startGhostMix, ghostMixStep, startAbyssMix, abyssMixStep,
                startDopplerMix, dopplerMixStep, startShardMix, shardMixStep,
                startHaloMix, haloMixStep, orbitPhaseRad, orbitPhaseStep,
                feedback, damp1, damp2, wet1, wet2, telemetry);
        } else {
            core->dispatchFsz<false, false>(
                runFreeverb, inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                startGhostMix, ghostMixStep, startAbyssMix, abyssMixStep,
                startDopplerMix, dopplerMixStep, startShardMix, shardMixStep,
                startHaloMix, haloMixStep, orbitPhaseRad, orbitPhaseStep,
                feedback, damp1, damp2, wet1, wet2, telemetry);
        }
    }

    if (telemetryOut != nullptr && env->GetArrayLength(telemetryOut) >= 5) {
        env->SetFloatArrayRegion(telemetryOut, 0, 5, telemetry);
    }
}

}  // extern "C"
