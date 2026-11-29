#include <jni.h>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>

namespace {

// =============================================================================
// Studio-Grade Modulated 8x8 Fast Walsh-Hadamard FDN Reverb Constants
// =============================================================================
constexpr int kFdnChannels = 8;
constexpr int kInDiffStages = 2;
constexpr float kInDiffGain = 0.55f;
constexpr float kInvSqrt8 = 0.35355339f;
constexpr float kInv32768 = 1.0f / 32768.0f;
constexpr float kInvSqrt2 = 0.70710678f;

// Mutually coprime stereo input diffuser delays @ 44.1 kHz (~3.4..8.6 ms)
// Smears sharp transients into silky diffuse clouds before entering the FDN tank.
constexpr int kInDiffL44k[kInDiffStages] = {149, 311};
constexpr int kInDiffR44k[kInDiffStages] = {191, 379};

// 8 mutually coprime prime-length FDN delay lines @ 44.1 kHz (~25..70 ms, ~1.16x log spacing)
// Zero integer harmonic collisions -> maximally smooth echo density.
constexpr int kFdnBase44k[kFdnChannels] = {
    1103, 1277, 1481, 1721, 1997, 2311, 2677, 3089,
};

// Slow irrational-ratio quadrature modulation LFO rates (Hz) -> destroys metallic eigenmodes
// with max pitch excursion < +/-2.5 cents (completely transparent on piano & vocals).
constexpr float kFdnLfoHz[4] = {0.37f, 0.49f, 0.61f, 0.73f};

constexpr int kItdBufSize = 128;
constexpr int kItdMask = kItdBufSize - 1;
constexpr int kErBufSize = 8192;
constexpr int kErMask = kErBufSize - 1;
constexpr int kGhostBufSize = 16384;
constexpr int kGhostMask = kGhostBufSize - 1;
constexpr int kXtcBufSize = 128;
constexpr int kXtcMask = kXtcBufSize - 1;
constexpr int kPitchDecim = 8;
constexpr int kPitchBufSize = 256;
constexpr int kPitchBufMask = kPitchBufSize - 1;
constexpr int kPitchHop = 128; // 128 decimated samples = 1024 audio frames (~21.3 ms @ 48 kHz)

// Krumhansl-Kessler Major & Minor tonal hierarchy profiles (zero-mean normalized for Pearson correlation).
constexpr float kMajProfile[12] = {
    0.720f, -0.453f, -0.097f, -0.425f, 0.159f, 0.077f,
    -0.371f, 0.390f, -0.408f, -0.046f, -0.436f, -0.268f
};
constexpr float kMinProfile[12] = {
    0.722f, -0.354f, -0.107f, 0.442f, -0.378f, -0.104f,
    -0.395f, 0.256f, 0.029f, -0.351f, -0.160f, -0.210f
};

// Diatonic harmony intervals (semitones) indexed by pitch class relative to key root (0..11).
// Outside-scale chromatic degrees map to 0 (sentinel -> safe octave fallback so it NEVER clashes!).
constexpr int kMajUpSt[12]   = {  4,  0,  3,  0,  3,  4,  0,  4,  0,  3,  0,  3 };
constexpr int kMajDownSt[12] = { -5,  0, -5,  0, -4, -5,  0, -3,  0, -4,  0, -4 };
constexpr int kMinUpSt[12]   = {  3,  0,  3,  4,  0,  3,  0,  3,  4,  0,  4,  0 };
constexpr int kMinDownSt[12] = { -5,  0, -4, -3,  0, -5,  0, -4, -3,  0, -3,  0 };

// =============================================================================
// Hardware Flush-To-Zero (RAII) & Bulletproof IEEE-754 Numerical Safety
// Compiled WITHOUT -ffast-math so std::isfinite() is NEVER optimized away!
// =============================================================================
struct ScopedFlushToZero {
#if defined(__aarch64__)
    uint64_t savedFpcr = 0;
    ScopedFlushToZero() noexcept {
        asm volatile("mrs %0, fpcr" : "=r"(savedFpcr));
        const uint64_t next = savedFpcr | (1ULL << 24);
        if (next != savedFpcr) {
            asm volatile("msr fpcr, %0" :: "r"(next));
        }
    }
    ~ScopedFlushToZero() noexcept {
        asm volatile("msr fpcr, %0" :: "r"(savedFpcr));
    }
#elif defined(__arm__) && defined(__VFP_FP__) && !defined(__SOFTFP__)
    uint32_t savedFpscr = 0;
    ScopedFlushToZero() noexcept {
        asm volatile("vmrs %0, fpscr" : "=r"(savedFpscr));
        const uint32_t next = savedFpscr | (1U << 24);
        if (next != savedFpscr) {
            asm volatile("vmsr fpscr, %0" :: "r"(next));
        }
    }
    ~ScopedFlushToZero() noexcept {
        asm volatile("vmsr fpscr, %0" :: "r"(savedFpscr));
    }
#else
    ScopedFlushToZero() noexcept = default;
    ~ScopedFlushToZero() noexcept = default;
#endif
};

inline float sanitizeInput(float x) noexcept {
    if (!std::isfinite(x)) return 0.0f;
    return std::clamp(x, -4.0f, 4.0f);
}

inline float sanitizeState(float v) noexcept {
    if (!std::isfinite(v) || std::fabs(v) < 1e-20f) return 0.0f;
    return std::clamp(v, -16.0f, 16.0f);
}

inline void sanitizeBiquad(float& b0, float& b1, float& b2, float& a1, float& a2) noexcept {
    const bool finite = std::isfinite(b0) && std::isfinite(b1) && std::isfinite(b2) &&
        std::isfinite(a1) && std::isfinite(a2);
    // Jury stability criterion for 2nd-order IIR: |a2| < 1 and |a1| < 1 + a2
    const bool stable = finite &&
        std::fabs(a2) < 0.9999f &&
        std::fabs(a1) < (1.0f + a2 - 1e-4f);
    if (!stable) {
        b0 = 1.0f;
        b1 = 0.0f;
        b2 = 0.0f;
        a1 = 0.0f;
        a2 = 0.0f;
    }
}

inline float softLimit(float x) noexcept {
    if (!std::isfinite(x)) return 0.0f;
    const float ax = std::fabs(x);
    if (ax <= 0.94f) return x;
    const float excess = ax - 0.94f;
    const float limited = 0.94f + 0.06f * (excess / (0.06f + excess));
    return (x >= 0.0f) ? limited : -limited;
}

inline int16_t floatToPcm16(float x) noexcept {
    const float safe = std::isfinite(x) ? x : 0.0f;
    const float scaled = safe * 32767.0f;
    const int v = static_cast<int>(scaled >= 0.0f ? (scaled + 0.5f) : (scaled - 0.5f));
    if (v > 32767) return 32767;
    if (v < -32768) return -32768;
    return static_cast<int16_t>(v);
}

// Fast C1 parabolic sine approximation on phase in [0, 1) -> [-1, 1] (max err < 0.0011, 0 trig calls).
inline float fastSinUnit(float ph) noexcept {
    const float x = ph * 2.0f - 1.0f;
    const float y = 4.0f * x * (1.0f - std::fabs(x));
    return y * (0.775f + 0.225f * std::fabs(y));
}

inline int nextPow2(int v) noexcept {
    int p = 64;
    while (p < v && p < (1 << 20)) p <<= 1;
    return p;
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

struct FdnBlockParams {
    float fbGain[kFdnChannels];
    float dampCoeff;
    float oneMinusDamp;
    float inScale;
    float width;
};

struct SpatialDspCore {
    int configuredRate = 0;

    // Flat contiguous delay memory for Studio Modulated 8x8 Hadamard FDN Reverb.
    std::vector<float> inDiffMemL;
    std::vector<float> inDiffMemR;
    int inDiffOffL[kInDiffStages] = {};
    int inDiffLenL[kInDiffStages] = {};
    int inDiffIdxL[kInDiffStages] = {};
    int inDiffOffR[kInDiffStages] = {};
    int inDiffLenR[kInDiffStages] = {};
    int inDiffIdxR[kInDiffStages] = {};

    std::vector<float> fdnMem;
    int fdnOff[kFdnChannels] = {};
    int fdnMask[kFdnChannels] = {};
    int fdnW[kFdnChannels] = {};
    float fdnBaseDelay[kFdnChannels] = {};
    float fdnStore[kFdnChannels] = {};
    float fdnDcLp[kFdnChannels] = {};
    float fdnHpAlpha = 0.0175f;
    float fdnModDepth = 27.0f;
    float fdnLfoPhase[4] = {0.0f, 0.19f, 0.43f, 0.71f};
    float fdnLfoInc[4] = {};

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

    // 2. Woodworth ITD fractional delay lines (0..0.95 ms).
    float itdBufL[kItdBufSize] = {};
    float itdBufR[kItdBufSize] = {};
    int itdWriteIdx = 0;

    // 3. Dual-stage KEMAR Pinna HRTF Peaking/Notch Biquads (Pinna1 + Pinna2).
    float p1z1L = 0.0f, p1z2L = 0.0f, p1z1R = 0.0f, p1z2R = 0.0f;
    float p2z1L = 0.0f, p2z2L = 0.0f, p2z1R = 0.0f, p2z2R = 0.0f;

    // 4. Real-Room & Directional Early Reflections (10 asymmetric taps per ear:
    //    0..3 = Concert Hall 7..32 ms, 4..7 = Intimate Club/Studio 4.5..24 ms, 8..9 = Open Stage 39..56 ms).
    float erBufL[kErBufSize] = {};
    float erBufR[kErBufSize] = {};
    int erWriteIdx = 0;
    float erLpL = 0.0f;
    float erLpR = 0.0f;
    float erAirAlpha = 0.57f;
    int erTapL[10] = {350, 658, 1013, 1406, 216, 394, 710, 1066, 1896, 2458};
    int erTapR[10] = {427, 725, 1118, 1522, 240, 422, 768, 1152, 2069, 2678};

    // 5. `fsz` 7-Effect Music-Reactive Director + Real-Room Externalization Crossfeed state.
    std::vector<float> ghostBuf;
    float xtcBufL[kXtcBufSize] = {};
    float xtcBufR[kXtcBufSize] = {};
    int ghostWriteIdx = 0;
    int xtcWriteIdx = 0;

    // Shared clean center vocal band (220 Hz - 5.6 kHz) for Ngồi giữa ban nhạc.
    float gvHpLp = 0.0f;
    float gvBpLp = 0.0f;
    float gvHpAlpha = 0.028f;
    float gvBpAlpha = 0.52f;

    // Hát bè v3 (Dense-Mix-Proof Vocal-Purity Diatonic Harmonizer):
    // - 2nd-order 245 Hz HPF + 2-pole 2050 Hz LPF pure vowel core (rejects snare & palm-mute chugs);
    // - Parallel vocal-band Side extractor -> Real-time Wiener Center-Vocal Soft Mask (0.0 floor!);
    // - YIN Harmonicity / Monophonic Voice Purity Gate (ducks distorted polyphonic rock guitar walls!);
    // - Even-period PSOLA Diatonic 3rd/4th + Sidechain-Ducked Call-and-Response with pause purity hold!
    float gVowelHp2 = 0.0f;
    float gVowelHp2Alpha = 0.031f;
    float gVowelLp1 = 0.0f;
    float gVowelLp2 = 0.0f;
    float gVowelAlpha = 0.22f;
    float gSideHp1 = 0.0f;
    float gSideHp2 = 0.0f;
    float gSideLp1 = 0.0f;
    float gSideLp2 = 0.0f;

    float harmBaseUp = 768.0f;
    float harmWinUp = 1728.0f;
    float harmPhUp = 0.0f;
    float harmBaseDn = 960.0f;
    float harmWinDn = 1920.0f;
    float harmPhDn = 0.0f;
    float curRatioUp = 2.0f;
    float tgtRatioUp = 2.0f;
    float curRatioDn = 0.5f;
    float tgtRatioDn = 0.5f;
    float curWinUp = 2688.0f;
    float tgtWinUp = 2688.0f;
    float curWinDn = 3072.0f;
    float tgtWinDn = 3072.0f;
    float curDiatonicMix = 0.0f;
    float tgtDiatonicMix = 0.0f;
    float ratioSmoothAlpha = 0.0005f;
    float replyDelayL = 9360.0f;
    float replyDelayR = 12240.0f;
    float replyModDepth = 96.0f;
    float replyLfoPhase = 0.0f;
    float replyLfoInc = 0.0000079f;
    float gHiHpLp = 0.0f;
    float gHiHpAlpha = 0.037f;
    float gHiLp = 0.0f;
    float gHiLpAlpha = 0.30f;
    float gLoHpLp = 0.0f;
    float gLoHpAlpha = 0.023f;
    float gLoLp = 0.0f;
    float gLoLpAlpha = 0.22f;
    float gApUp1 = 0.0f;
    float gApUp2 = 0.0f;
    float gApDn1 = 0.0f;
    float gApDn2 = 0.0f;
    float vocFastEnv = 0.0f;
    float vocSlowEnv = 0.0f;
    float pastVocEnv = 0.0f;
    float percFastEnv = 0.0f;
    float percSlowEnv = 0.0f;
    float percGate = 1.0f;
    float vocMidEnv = 0.0f;
    float vocSideEnv = 0.0f;
    float clarityGate = 0.0f;
    float replyClarityHold = 0.0f;
    float replyPurityHold = 0.0f;
    float sustainGate = 0.0f;
    float replyGate = 0.0f;
    float vocFastAtkAlpha = 0.0012f;
    float vocFastRelAlpha = 0.00028f;
    float vocSlowAtkAlpha = 0.00007f;
    float vocSlowRelAlpha = 0.00005f;
    float percFastAtkAlpha = 0.010f;
    float percFastRelAlpha = 0.00083f;
    float percSlowAlpha = 0.00046f;
    float percGateAtkAlpha = 0.010f;
    float percGateRelAlpha = 0.00046f;
    float domEnvAlpha = 0.00035f;
    float clarityAtkAlpha = 0.00035f;
    float clarityRelAlpha = 0.00015f;
    float replyHoldAtkAlpha = 0.00070f;
    float replyHoldRelAlpha = 0.000062f;
    float pastEnvAlpha = 0.00046f;
    float gateAtkAlpha = 0.00009f;
    float gateRelAlpha = 0.00013f;
    float replyAtkAlpha = 0.00028f;
    float replyRelAlpha = 0.00074f;

    // 8x-decimated YIN Pitch + 12-bin Chromagram Song Key Tracker (zero heap alloc!).
    float pitchBuf[kPitchBufSize] = {};
    int pitchWriteIdx = 0;
    int pitchDecimCounter = 0;
    int pitchHopCounter = 0;
    float pitchDecimAcc = 0.0f;
    float chromaHist[12] = {};
    float chromaTotal = 0.0f;
    int lockedKeyRoot = 0;
    bool lockedKeyMinor = false;
    float keyConfidence = 0.0f;
    float lastGoodF0Hz = 0.0f;
    float pitchClarity = 0.0f;
    int pitchHoldHops = 0;
    bool hollowTrackerActive = false;

    // Abyss Vacuum (195 Hz suction HPF) state.
    float abyssHpLpL = 0.0f;
    float abyssHpLpR = 0.0f;
    float abyssHpAlpha = 0.025f;

    // Band Surround ("Ngồi giữa ban nhạc"): front-center vocal sheen LP.
    float bandVocLp = 0.0f;
    float bandVocShelfAlpha = 0.30f;

    // Studio Monitors & Live Space Externalization: 0.27 ms head-shadowed Binaural Crossfeed.
    int xtcTap = 13;
    float xtcLpL = 0.0f;
    float xtcLpR = 0.0f;
    float xtcLpAlpha = 0.27f;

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
        if (configuredRate == sampleRate && !fdnMem.empty()) return;

        const double scale = static_cast<double>(sampleRate) / 44100.0;
        const double sr = static_cast<double>(sampleRate);
        constexpr double kTwoPi = 6.283185307179586;

        // 1. Allocate Stereo Input Diffuser Allpasses.
        int totalDiffL = 0;
        int totalDiffR = 0;
        for (int s = 0; s < kInDiffStages; ++s) {
            const int lenL = std::max(16, static_cast<int>(std::lround(kInDiffL44k[s] * scale)) | 1);
            const int lenR = std::max(16, static_cast<int>(std::lround(kInDiffR44k[s] * scale)) | 1);
            inDiffOffL[s] = totalDiffL;
            inDiffLenL[s] = lenL;
            totalDiffL += lenL;

            inDiffOffR[s] = totalDiffR;
            inDiffLenR[s] = lenR;
            totalDiffR += lenR;
        }
        inDiffMemL.assign(static_cast<size_t>(totalDiffL), 0.0f);
        inDiffMemR.assign(static_cast<size_t>(totalDiffR), 0.0f);

        // 2. Allocate Power-of-Two Ring Buffers for 8x8 Modulated Hadamard FDN.
        fdnModDepth = std::max(4.0f, static_cast<float>(0.00058 * sr));
        const int modPad = static_cast<int>(std::ceil(fdnModDepth)) + 8;
        int totalFdn = 0;
        for (int i = 0; i < kFdnChannels; ++i) {
            const int baseInt = std::max(64, static_cast<int>(std::lround(kFdnBase44k[i] * scale)) | 1);
            const int cap = nextPow2(baseInt + modPad);
            fdnOff[i] = totalFdn;
            fdnMask[i] = cap - 1;
            fdnBaseDelay[i] = static_cast<float>(baseInt);
            totalFdn += cap;
        }
        fdnMem.assign(static_cast<size_t>(totalFdn), 0.0f);
        fdnHpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 135.0 / sr));
        for (int k = 0; k < 4; ++k) {
            fdnLfoInc[k] = static_cast<float>(kFdnLfoHz[k] / sr);
        }

        ghostBuf.assign(static_cast<size_t>(kGhostBufSize), 0.0f);

        bassAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 120.0 / sr));
        hyperBassAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 85.0 / sr));
        erAirAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 6000.0 / sr));

        // 3. Center Vocal Band + Hollow Twin v3 Vocal-Purity coefficients.
        gvHpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 220.0 / sr));
        gvBpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 5600.0 / sr));
        gVowelHp2Alpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 245.0 / sr));
        gVowelAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 2050.0 / sr));
        harmBaseUp = static_cast<float>(0.016 * sr);
        harmWinUp = std::max(256.0f, static_cast<float>(0.044 * sr));
        harmBaseDn = static_cast<float>(0.020 * sr);
        harmWinDn = std::max(256.0f, static_cast<float>(0.048 * sr));
        ratioSmoothAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.042 * sr)));
        replyDelayL = std::min(static_cast<float>(0.195 * sr), static_cast<float>(kGhostBufSize - 256));
        replyDelayR = std::min(static_cast<float>(0.255 * sr), static_cast<float>(kGhostBufSize - 256));
        replyModDepth = static_cast<float>(0.0020 * sr);
        replyLfoInc = static_cast<float>(0.38 / sr);
        gHiHpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 290.0 / sr));
        gHiLpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 2700.0 / sr));
        gLoHpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 175.0 / sr));
        gLoLpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 1900.0 / sr));
        vocFastAtkAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.018 * sr)));
        vocFastRelAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.075 * sr)));
        vocSlowAtkAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.280 * sr)));
        vocSlowRelAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.400 * sr)));
        percFastAtkAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.002 * sr)));
        percFastRelAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.024 * sr)));
        percSlowAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.045 * sr)));
        percGateAtkAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.0025 * sr)));
        percGateRelAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.045 * sr)));
        domEnvAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.055 * sr)));
        clarityAtkAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.060 * sr)));
        clarityRelAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.140 * sr)));
        replyHoldAtkAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.030 * sr)));
        replyHoldRelAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.340 * sr)));
        pastEnvAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.045 * sr)));
        gateAtkAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.240 * sr)));
        gateRelAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.160 * sr)));
        replyAtkAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.075 * sr)));
        replyRelAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.028 * sr)));

        // 4. Abyss Vacuum, Band Surround, Studio/Live Crossfeed, 5-Band Sensor.
        abyssHpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 195.0 / sr));
        bandVocShelfAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 2800.0 / sr));
        xtcTap = std::clamp(static_cast<int>(std::lround(0.00027 * sr)), 1, kXtcBufSize - 2);
        xtcLpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 2400.0 / sr));

        sensSubAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 150.0 / sr));
        sensVocHpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 300.0 / sr));
        sensVocLpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 3400.0 / sr));
        sensHiAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 4500.0 / sr));

        // 5. Real-Room & Directional Early Reflection Taps (0..3 Hall, 4..7 Club/Floor/Ceiling, 8..9 Open Stage).
        constexpr double kErMsL[10] = {7.3, 13.7, 21.1, 29.3, 4.5, 8.2, 14.8, 22.2, 39.5, 51.2};
        constexpr double kErMsR[10] = {8.9, 15.1, 23.3, 31.7, 5.0, 8.8, 16.0, 24.0, 43.1, 55.8};
        for (int i = 0; i < 10; ++i) {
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
        xtcWriteIdx = 0;
        gvHpLp = gvBpLp = 0.0f;
        gVowelHp2 = gVowelLp1 = gVowelLp2 = 0.0f;
        gSideHp1 = gSideHp2 = gSideLp1 = gSideLp2 = 0.0f;
        harmPhUp = harmPhDn = replyLfoPhase = 0.0f;
        curRatioUp = tgtRatioUp = 2.0f;
        curRatioDn = tgtRatioDn = 0.5f;
        curWinUp = tgtWinUp = harmWinUp;
        curWinDn = tgtWinDn = harmWinDn;
        curDiatonicMix = tgtDiatonicMix = 0.0f;
        gHiHpLp = gHiLp = gLoHpLp = gLoLp = 0.0f;
        gApUp1 = gApUp2 = gApDn1 = gApDn2 = 0.0f;
        vocFastEnv = vocSlowEnv = pastVocEnv = 0.0f;
        percFastEnv = percSlowEnv = 0.0f;
        percGate = 1.0f;
        vocMidEnv = vocSideEnv = 0.0f;
        clarityGate = 0.0f;
        replyClarityHold = 0.0f;
        replyPurityHold = 0.0f;
        sustainGate = 0.0f;
        replyGate = 0.0f;
        std::memset(pitchBuf, 0, sizeof(pitchBuf));
        std::memset(chromaHist, 0, sizeof(chromaHist));
        pitchWriteIdx = 0;
        pitchDecimCounter = 0;
        pitchHopCounter = 0;
        pitchDecimAcc = 0.0f;
        chromaTotal = 0.0f;
        lockedKeyRoot = 0;
        lockedKeyMinor = false;
        keyConfidence = 0.0f;
        lastGoodF0Hz = 0.0f;
        pitchClarity = 0.0f;
        pitchHoldHops = 0;
        hollowTrackerActive = false;
        abyssHpLpL = abyssHpLpR = 0.0f;
        bandVocLp = 0.0f;
        xtcLpL = xtcLpR = 0.0f;
        sensSubLp = sensVocHpLp = sensVocBp = sensHiLp = sensHiLp2 = 0.0f;
        std::memset(itdBufL, 0, sizeof(itdBufL));
        std::memset(itdBufR, 0, sizeof(itdBufR));
        std::memset(erBufL, 0, sizeof(erBufL));
        std::memset(erBufR, 0, sizeof(erBufR));
        std::memset(xtcBufL, 0, sizeof(xtcBufL));
        std::memset(xtcBufR, 0, sizeof(xtcBufR));
        if (!ghostBuf.empty()) std::memset(ghostBuf.data(), 0, ghostBuf.size() * sizeof(float));
        if (!inDiffMemL.empty()) {
            std::memset(inDiffMemL.data(), 0, inDiffMemL.size() * sizeof(float));
            std::memset(inDiffMemR.data(), 0, inDiffMemR.size() * sizeof(float));
        }
        if (!fdnMem.empty()) {
            std::memset(fdnMem.data(), 0, fdnMem.size() * sizeof(float));
        }
        for (int s = 0; s < kInDiffStages; ++s) {
            inDiffIdxL[s] = 0;
            inDiffIdxR[s] = 0;
        }
        for (int i = 0; i < kFdnChannels; ++i) {
            fdnW[i] = 0;
            fdnStore[i] = 0.0f;
            fdnDcLp[i] = 0.0f;
        }
        fdnLfoPhase[0] = 0.0f;
        fdnLfoPhase[1] = 0.19f;
        fdnLfoPhase[2] = 0.43f;
        fdnLfoPhase[3] = 0.71f;
    }

    void resetHollowTrackerTransientState() noexcept {
        gVowelHp2 = 0.0f;
        gVowelLp1 = 0.0f;
        gVowelLp2 = 0.0f;
        gSideHp1 = gSideHp2 = gSideLp1 = gSideLp2 = 0.0f;
        vocFastEnv = 0.0f;
        vocSlowEnv = 0.0f;
        pastVocEnv = 0.0f;
        percFastEnv = 0.0f;
        percSlowEnv = 0.0f;
        percGate = 1.0f;
        vocMidEnv = 0.0f;
        vocSideEnv = 0.0f;
        clarityGate = 0.0f;
        replyClarityHold = 0.0f;
        replyPurityHold = 0.0f;
        sustainGate = 0.0f;
        replyGate = 0.0f;
        std::memset(pitchBuf, 0, sizeof(pitchBuf));
        pitchWriteIdx = 0;
        pitchDecimCounter = 0;
        pitchHopCounter = 0;
        pitchDecimAcc = 0.0f;
        pitchClarity = 0.0f;
        pitchHoldHops = 0;
        ghostWriteIdx = 0;
        if (!ghostBuf.empty()) {
            std::memset(ghostBuf.data(), 0, ghostBuf.size() * sizeof(float));
        }
    }

    FdnBlockParams computeFdnBlockParams(float roomSize, float damp, float width) const noexcept {
        FdnBlockParams p{};
        const float r = std::isfinite(roomSize) ? std::clamp(roomSize, 0.0f, 1.0f) : 0.5f;
        const float d = std::isfinite(damp) ? std::clamp(damp, 0.0f, 1.0f) : 0.5f;
        const float w = std::isfinite(width) ? std::clamp(width, 0.0f, 1.0f) : 1.0f;

        // Perceptual RT60 curve: 0.45s Nightcore -> 0.8s Studio -> 1.5s Club -> 3.5s Hall -> 4.5..5.2s Abyss/OpenStage!
        const float rt60Sec = 0.28f + 4.90f * std::pow(r, 3.2f);
        const float sr = static_cast<float>(std::max(8000, configuredRate));
        float gSum = 0.0f;
        for (int i = 0; i < kFdnChannels; ++i) {
            const float g = std::clamp(
                std::pow(10.0f, -3.0f * fdnBaseDelay[i] / (rt60Sec * sr)),
                0.15f,
                0.962f
            );
            p.fbGain[i] = g * kInvSqrt8;
            gSum += g;
        }
        const float gAvg = gSum * 0.125f;
        const float energyNorm = std::sqrt(std::max(0.06f, 1.0f - gAvg * gAvg));
        p.inScale = energyNorm * (0.96f + 0.24f * r);
        p.dampCoeff = std::clamp(d * 0.62f, 0.04f, 0.72f);
        p.oneMinusDamp = 1.0f - p.dampCoeff;
        p.width = w;
        return p;
    }

    inline void processFdnSample(
        float inL,
        float inR,
        const FdnBlockParams& p,
        float& outL,
        float& outR
    ) noexcept {
        float* __restrict dMemL = inDiffMemL.data();
        float* __restrict dMemR = inDiffMemR.data();

        // 1. Stereo 2-stage prime-length Allpass Input Diffuser (instant velvet density!).
        float diffL = inL;
        float diffR = inR;
        for (int s = 0; s < kInDiffStages; ++s) {
            float* __restrict bL = dMemL + inDiffOffL[s];
            int iL = inDiffIdxL[s];
            const float zL = bL[iL];
            const float vL = diffL + zL * kInDiffGain;
            bL[iL] = std::clamp(vL, -8.0f, 8.0f);
            diffL = zL - vL * kInDiffGain;
            if (++iL >= inDiffLenL[s]) iL = 0;
            inDiffIdxL[s] = iL;

            float* __restrict bR = dMemR + inDiffOffR[s];
            int iR = inDiffIdxR[s];
            const float zR = bR[iR];
            const float vR = diffR + zR * kInDiffGain;
            bR[iR] = std::clamp(vR, -8.0f, 8.0f);
            diffR = zR - vR * kInDiffGain;
            if (++iR >= inDiffLenR[s]) iR = 0;
            inDiffIdxR[s] = iR;
        }

        // 2. Step 4 quadrature modulation LFOs (0 trig calls per sample!).
        float lfo[kFdnChannels];
        for (int k = 0; k < 4; ++k) {
            float ph = fdnLfoPhase[k] + fdnLfoInc[k];
            if (ph >= 1.0f) ph -= 1.0f;
            fdnLfoPhase[k] = ph;
            lfo[k] = fastSinUnit(ph);
            float phQ = ph + 0.25f;
            if (phQ >= 1.0f) phQ -= 1.0f;
            lfo[k + 4] = fastSinUnit(phQ);
        }

        // 3. Read 8 modulated delay taps + per-line HF damping + warm 135 Hz loop HPF.
        float* __restrict fMem = fdnMem.data();
        float d[kFdnChannels];
        for (int i = 0; i < kFdnChannels; ++i) {
            const float* __restrict line = fMem + fdnOff[i];
            const int mask = fdnMask[i];
            const int wIdx = fdnW[i];
            const float delaySamp = fdnBaseDelay[i] + fdnModDepth * lfo[i];
            const int intD = static_cast<int>(delaySamp);
            const float frac = delaySamp - static_cast<float>(intD);
            const float s0 = line[(wIdx - intD) & mask];
            const float s1 = line[(wIdx - intD - 1) & mask];
            const float raw = s0 + (s1 - s0) * frac;

            const float lp = raw * p.oneMinusDamp + fdnStore[i] * p.dampCoeff;
            fdnStore[i] = lp;
            fdnDcLp[i] += fdnHpAlpha * (lp - fdnDcLp[i]);
            d[i] = lp - fdnDcLp[i] * 0.55f;
        }

        // 4. Orthogonal decorrelated stereo readout (exact IACC ~ 0, lush concert-hall width!).
        const float tapL = (d[0] - d[1] + d[2] - d[3] + d[4] - d[5] + d[6] - d[7]) * kInvSqrt8;
        const float tapR = (d[0] + d[1] - d[2] - d[3] + d[4] + d[5] - d[6] - d[7]) * kInvSqrt8;
        const float revMid = 0.5f * (tapL + tapR);
        const float revSide = 0.5f * (tapL - tapR) * p.width;
        outL = revMid + revSide;
        outR = revMid - revSide;

        // 5. Fast Walsh-Hadamard 8x8 Orthogonal Butterfly (24 adds/subs, 0 multiplies!).
        const float a0 = d[0] + d[1], a1 = d[0] - d[1];
        const float a2 = d[2] + d[3], a3 = d[2] - d[3];
        const float a4 = d[4] + d[5], a5 = d[4] - d[5];
        const float a6 = d[6] + d[7], a7 = d[6] - d[7];

        const float b0 = a0 + a2, b1 = a1 + a3, b2 = a0 - a2, b3 = a1 - a3;
        const float b4 = a4 + a6, b5 = a5 + a7, b6 = a4 - a6, b7 = a5 - a7;

        const float h[kFdnChannels] = {
            b0 + b4, b1 + b5, b2 + b6, b3 + b7,
            b0 - b4, b1 - b5, b2 - b6, b3 - b7,
        };

        // 6. True stereo injection (even = +/-L, odd = +/-R) + passive contractive feedback write.
        const float injL = diffL * p.inScale;
        const float injR = diffR * p.inScale;
        const float inj[kFdnChannels] = {
            injL, injR, -injL, -injR, injL, injR, -injL, -injR,
        };
        for (int i = 0; i < kFdnChannels; ++i) {
            float* __restrict line = fMem + fdnOff[i];
            const int wIdx = fdnW[i];
            const float nextVal = inj[i] + h[i] * p.fbGain[i];
            line[wIdx] = std::isfinite(nextVal) ? std::clamp(nextVal, -8.0f, 8.0f) : 0.0f;
            fdnW[i] = (wIdx + 1) & fdnMask[i];
        }
    }

    void sanitizeFdnStates() noexcept {
        for (int i = 0; i < kFdnChannels; ++i) {
            fdnStore[i] = sanitizeState(fdnStore[i]);
            fdnDcLp[i] = sanitizeState(fdnDcLp[i]);
        }
    }

    /**
     * Runs once every 1024 audio frames (~21.3 ms @ 48 kHz) on the 8x-decimated pure vowel buffer:
     * 1. YIN CMNDF pitch detector (85 Hz..1000 Hz) with parabolic sub-cent interpolation;
     * 2. 12-bin Krumhansl-Kessler Chromagram Major/Minor Song Key lock (~6s sliding memory);
     * 3. Diatonic 3rd/4th harmony target ratios (+3/+4 st UP, -3/-4/-5 st DOWN) with fail-safe
     *    octave fallback (+12/-12 st) whenever key or pitch confidence is low or chromatic;
     * 4. Even-period Pitch-Synchronous Overlap-Add window length (win = 2 * k * T0).
     */
    void analyzePitchAndHarmony() noexcept {
        if (configuredRate <= 0) return;
        const float decSr = static_cast<float>(configuredRate) / static_cast<float>(kPitchDecim);
        const int minLag = std::max(4, static_cast<int>(std::floor(decSr / 1000.0f)));
        const int maxLag = std::min(96, static_cast<int>(std::ceil(decSr / 85.0f)));
        constexpr int kYinW = 128;

        float win[kYinW + 100];
        const int totalNeed = kYinW + maxLag + 2;
        const int startIdx = (pitchWriteIdx - totalNeed) & kPitchBufMask;
        float energy = 0.0f;
        for (int i = 0; i < totalNeed; ++i) {
            const float s = pitchBuf[(startIdx + i) & kPitchBufMask];
            win[i] = s;
            if (i < kYinW) energy += s * s;
        }
        const float rms = std::sqrt(energy / static_cast<float>(kYinW));

        chromaTotal *= 0.9965f;
        for (int i = 0; i < 12; ++i) {
            chromaHist[i] *= 0.9965f;
        }

        if (rms < 0.012f) {
            pitchClarity *= 0.7f;
            if (pitchHoldHops > 0) {
                --pitchHoldHops;
            } else {
                tgtDiatonicMix = 0.0f;
            }
            return;
        }

        float rawDiff[100];
        float cmnd[100];
        rawDiff[0] = 0.0f;
        cmnd[0] = 1.0f;
        float runningSum = 0.0f;
        for (int tau = 1; tau <= maxLag + 1; ++tau) {
            float diff = 0.0f;
            for (int j = 0; j < kYinW; ++j) {
                const float d = win[j] - win[j + tau];
                diff += d * d;
            }
            rawDiff[tau] = diff;
            runningSum += diff;
            cmnd[tau] = (runningSum > 1e-12f) ? (diff * static_cast<float>(tau) / runningSum) : 1.0f;
        }

        int bestTau = -1;
        float bestVal = 1.0f;
        for (int tau = minLag; tau <= maxLag; ++tau) {
            if (cmnd[tau] < 0.24f) {
                while (tau + 1 <= maxLag && cmnd[tau + 1] < cmnd[tau]) {
                    ++tau;
                }
                bestTau = tau;
                bestVal = cmnd[tau];
                break;
            }
        }
        if (bestTau < 0) {
            for (int tau = minLag; tau <= maxLag; ++tau) {
                if (cmnd[tau] < bestVal) {
                    bestVal = cmnd[tau];
                    bestTau = tau;
                }
            }
        }

        const float clarity = std::clamp((0.34f - bestVal) / 0.26f, 0.0f, 1.0f);
        pitchClarity = pitchClarity * 0.45f + clarity * 0.55f;

        if (bestTau < minLag || clarity < 0.35f) {
            if (pitchHoldHops > 0) {
                --pitchHoldHops;
            } else if (pitchClarity < 0.20f) {
                tgtDiatonicMix = 0.0f;
                tgtRatioUp = 2.0f;
                tgtRatioDn = 0.5f;
                tgtWinUp = harmWinUp;
                tgtWinDn = harmWinDn;
            }
            return;
        }

        float tauInterp = static_cast<float>(bestTau);
        if (bestTau > minLag && bestTau < maxLag) {
            const float s0 = rawDiff[bestTau - 1];
            const float s1 = rawDiff[bestTau];
            const float s2 = rawDiff[bestTau + 1];
            if (s1 <= s0 && s1 <= s2) {
                const float denom = 2.0f * (s0 - 2.0f * s1 + s2);
                if (std::fabs(denom) > 1e-9f) {
                    const float delta = std::clamp((s0 - s2) / denom, -0.5f, 0.5f);
                    tauInterp += delta;
                }
            }
        }

        const float f0 = decSr / std::max(tauInterp, 1.0f);
        if (f0 < 85.0f || f0 > 1000.0f) return;
        lastGoodF0Hz = f0;
        pitchHoldHops = 14;

        const float srF = static_cast<float>(configuredRate);
        const float periodSamples = srF / f0;
        const int halfCycles = std::clamp(
            static_cast<int>(std::lround(0.018f * srF / periodSamples)),
            2,
            12
        );
        const float psolaWin = std::clamp(
            2.0f * static_cast<float>(halfCycles) * periodSamples,
            0.020f * srF,
            0.056f * srF
        );
        tgtWinUp = psolaWin;
        tgtWinDn = psolaWin;

        const float midi = 69.0f + 12.0f * std::log2(f0 / 440.0f);
        const int pc = ((static_cast<int>(std::lround(midi)) % 12) + 12) % 12;
        const float weight = clarity * std::min(rms * 4.0f, 1.0f);
        chromaHist[pc] += weight;
        chromaTotal += weight;

        float maxBin = 0.0f;
        float meanChroma = 0.0f;
        for (int i = 0; i < 12; ++i) {
            if (chromaHist[i] > maxBin) maxBin = chromaHist[i];
            meanChroma += chromaHist[i];
        }
        meanChroma /= 12.0f;
        int distinctPcs = 0;
        float chromaVar = 0.0f;
        for (int i = 0; i < 12; ++i) {
            if (maxBin > 1e-6f && chromaHist[i] >= maxBin * 0.14f) ++distinctPcs;
            const float d = chromaHist[i] - meanChroma;
            chromaVar += d * d;
        }

        if (distinctPcs >= 2 && chromaTotal >= 1.4f && chromaVar > 1e-6f) {
            const float invStd = 1.0f / std::sqrt(chromaVar);
            float bestCorr = -2.0f;
            float secondCorr = -2.0f;
            int bestRoot = lockedKeyRoot;
            bool bestMin = lockedKeyMinor;

            for (int r = 0; r < 12; ++r) {
                float dotMaj = 0.0f;
                float dotMin = 0.0f;
                for (int k = 0; k < 12; ++k) {
                    const float c = (chromaHist[(r + k) % 12] - meanChroma) * invStd;
                    dotMaj += c * kMajProfile[k];
                    dotMin += c * kMinProfile[k];
                }
                if (dotMaj > bestCorr) {
                    secondCorr = bestCorr;
                    bestCorr = dotMaj;
                    bestRoot = r;
                    bestMin = false;
                } else if (dotMaj > secondCorr) {
                    secondCorr = dotMaj;
                }
                if (dotMin > bestCorr) {
                    secondCorr = bestCorr;
                    bestCorr = dotMin;
                    bestRoot = r;
                    bestMin = true;
                } else if (dotMin > secondCorr) {
                    secondCorr = dotMin;
                }
            }

            const float margin = bestCorr - secondCorr;
            if (bestCorr > 0.42f && (margin > 0.04f || keyConfidence < 0.35f)) {
                lockedKeyRoot = bestRoot;
                lockedKeyMinor = bestMin;
            }
            const float targetConf = std::clamp((bestCorr - 0.36f) / 0.32f, 0.0f, 1.0f);
            keyConfidence = keyConfidence * 0.70f + targetConf * 0.30f;
        } else {
            keyConfidence *= 0.92f;
        }

        if (keyConfidence >= 0.38f) {
            const int deg = (pc - lockedKeyRoot + 12) % 12;
            const int upSt = lockedKeyMinor ? kMinUpSt[deg] : kMajUpSt[deg];
            const int dnSt = lockedKeyMinor ? kMinDownSt[deg] : kMajDownSt[deg];
            if (upSt != 0 && dnSt != 0) {
                tgtRatioUp = std::pow(2.0f, static_cast<float>(upSt) / 12.0f);
                tgtRatioDn = std::pow(2.0f, static_cast<float>(dnSt) / 12.0f);
                tgtDiatonicMix = 1.0f;
                return;
            }
        }
        tgtRatioUp = 2.0f;
        tgtRatioDn = 0.5f;
        tgtDiatonicMix = 0.0f;
    }

    // DspMode: 0 = Real-Room Live Space, 1 = Standard True Binaural 8D, 2 = 6-Direction Hyper-3D ("Đổi gió")
    template <bool IsFloat, bool IsMono, int DspMode, bool RunReverb>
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
        float roomSize,
        const FdnBlockParams& fdnParams
    ) noexcept {
        sanitizeBiquad(b0L, b1L, b2L, a1L, a2L);
        sanitizeBiquad(b0R, b1R, b2R, a1R, a2R);
        sanitizeBiquad(p1b0, p1b1, p1b2, p1a1, p1a2);
        sanitizeBiquad(p2b0, p2b1, p2b2, p2a1, p2a2);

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
        int lXtcW = xtcWriteIdx;
        float lXtcLpL = xtcLpL;
        float lXtcLpR = xtcLpR;

        const int erL0 = erTapL[0], erL1 = erTapL[1], erL2 = erTapL[2], erL3 = erTapL[3];
        const int erL4 = erTapL[4], erL5 = erTapL[5], erL6 = erTapL[6], erL7 = erTapL[7];
        const int erL8 = erTapL[8], erL9 = erTapL[9];
        const int erR0 = erTapR[0], erR1 = erTapR[1], erR2 = erTapR[2], erR3 = erTapR[3];
        const int erR4 = erTapR[4], erR5 = erTapR[5], erR6 = erTapR[6], erR7 = erTapR[7];
        const int erR8 = erTapR[8], erR9 = erTapR[9];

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

        const auto* __restrict in16 = reinterpret_cast<const int16_t*>(inPtr);
        auto* __restrict out16 = reinterpret_cast<int16_t*>(outPtr);
        const auto* __restrict inF = reinterpret_cast<const float*>(inPtr);
        auto* __restrict outF = reinterpret_cast<float*>(outPtr);

        for (int f = 0; f < frames; ++f) {
            float inL;
            float inR;
            if constexpr (IsFloat) {
                if constexpr (IsMono) {
                    inL = sanitizeInput(inF[f]);
                    inR = inL;
                } else {
                    inL = sanitizeInput(inF[f * 2]);
                    inR = sanitizeInput(inF[f * 2 + 1]);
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
                // =====================================================================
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

                const float midD = 0.5f * (dirInL + dirInR);
                const float sideD = 0.5f * (dirInL - dirInR) * sideScale;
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

                const float pinL = p2b0 * p1L + lp2z1L;
                lp2z1L = p2b1 * p1L - p2a1 * pinL + lp2z2L;
                lp2z2L = p2b2 * p1L - p2a2 * pinL;

                const float pinR = p2b0 * p1R + lp2z1R;
                lp2z1R = p2b1 * p1R - p2a1 * pinR + lp2z2R;
                lp2z2R = p2b2 * p1R - p2a2 * pinR;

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
                // STANDARD STUDIO TRUE BINAURAL 8D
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
                // =====================================================================
                // REAL PHYSICAL ACOUSTIC SPACE (Live Space v2):
                // Biquad Air/Submersion + Subtle Stage Externalization Crossfeed +
                // Room-Adaptive 6-Tap Asymmetric Lateral Early Reflections -> Modulated 8x8 FDN!
                // When erWet == 0 (e.g. Underwater, or Slowed/Nightcore at depth=0): 100% pure dry!
                // =====================================================================
                const float xL = inL * pL * gain;
                const float xR = inR * pR * gain;

                const float yL = b0L * xL + lz1L;
                lz1L = b1L * xL - a1L * yL + lz2L;
                lz2L = b2L * xL - a2L * yL;

                const float yR = b0R * xR + lz1R;
                lz1R = b1R * xR - a1R * yR + lz2R;
                lz2R = b2R * xR - a2R * yR;

                const float bqL = xL + (yL - xL) * bqWetL;
                const float bqR = xR + (yR - xR) * bqWetR;

                xtcBufL[lXtcW] = bqL;
                xtcBufR[lXtcW] = bqR;
                if (erWet > 1e-4f) {
                    const float delR = xtcBufR[(lXtcW - xtcTap) & kXtcMask];
                    const float delL = xtcBufL[(lXtcW - xtcTap) & kXtcMask];
                    lXtcLpR += xtcLpAlpha * (delR - lXtcLpR);
                    lXtcLpL += xtcLpAlpha * (delL - lXtcLpL);
                    // Subtle out-of-head physical speaker/stage projection without narrowing stereo width.
                    const float xf = std::clamp(erWet * 0.38f, 0.0f, 0.15f);
                    const float extL = bqL * (1.0f - 0.14f * xf) + lXtcLpR * xf;
                    const float extR = bqR * (1.0f - 0.14f * xf) + lXtcLpL * xf;

                    erBufL[lErW] = extL;
                    erBufR[lErW] = extR;
                    float rawErL;
                    float rawErR;
                    if (roomSize < 0.72f) {
                        // SMALL_CLUB: intimate wooden lounge walls (4.5..24 ms dense reflections)
                        rawErL =
                            erBufL[(lErW - erL4) & kErMask] * 0.44f +
                            erBufR[(lErW - erL5) & kErMask] * -0.36f +
                            erBufL[(lErW - erL0) & kErMask] * 0.30f +
                            erBufR[(lErW - erL6) & kErMask] * -0.26f +
                            erBufL[(lErW - erL1) & kErMask] * 0.22f +
                            erBufR[(lErW - erL7) & kErMask] * -0.18f;
                        rawErR =
                            erBufR[(lErW - erR4) & kErMask] * 0.44f +
                            erBufL[(lErW - erR5) & kErMask] * -0.36f +
                            erBufR[(lErW - erR0) & kErMask] * 0.30f +
                            erBufL[(lErW - erR6) & kErMask] * -0.26f +
                            erBufR[(lErW - erR1) & kErMask] * 0.22f +
                            erBufL[(lErW - erR7) & kErMask] * -0.18f;
                    } else if (roomSize < 0.90f) {
                        // LIVE_HALL: wide grand symphony hall lateral wall bounces (7..32 ms)
                        rawErL =
                            erBufL[(lErW - erL0) & kErMask] * 0.42f +
                            erBufR[(lErW - erL1) & kErMask] * -0.36f +
                            erBufL[(lErW - erL6) & kErMask] * 0.32f +
                            erBufR[(lErW - erL2) & kErMask] * -0.28f +
                            erBufL[(lErW - erL7) & kErMask] * 0.22f +
                            erBufR[(lErW - erL3) & kErMask] * -0.18f;
                        rawErR =
                            erBufR[(lErW - erR0) & kErMask] * 0.42f +
                            erBufL[(lErW - erR1) & kErMask] * -0.36f +
                            erBufR[(lErW - erR6) & kErMask] * 0.32f +
                            erBufL[(lErW - erR2) & kErMask] * -0.28f +
                            erBufR[(lErW - erR7) & kErMask] * 0.22f +
                            erBufL[(lErW - erR3) & kErMask] * -0.18f;
                    } else {
                        // OPEN_STAGE: spacious stage-deck & distant arena canopy reflections (13..56 ms)
                        rawErL =
                            erBufL[(lErW - erL1) & kErMask] * 0.40f +
                            erBufR[(lErW - erL2) & kErMask] * -0.34f +
                            erBufL[(lErW - erL3) & kErMask] * 0.30f +
                            erBufR[(lErW - erL8) & kErMask] * -0.26f +
                            erBufL[(lErW - erL9) & kErMask] * 0.22f +
                            erBufR[(lErW - erL7) & kErMask] * -0.16f;
                        rawErR =
                            erBufR[(lErW - erR1) & kErMask] * 0.40f +
                            erBufL[(lErW - erR2) & kErMask] * -0.34f +
                            erBufR[(lErW - erR3) & kErMask] * 0.30f +
                            erBufL[(lErW - erR8) & kErMask] * -0.26f +
                            erBufR[(lErW - erR9) & kErMask] * 0.22f +
                            erBufL[(lErW - erR7) & kErMask] * -0.16f;
                    }
                    lerLpL += lerAirAlpha * (rawErL - lerLpL);
                    lerLpR += lerAirAlpha * (rawErR - lerLpR);
                    const float erOutL = lerLpL * erWet;
                    const float erOutR = lerLpR * erWet;
                    directL = extL + erOutL;
                    directR = extR + erOutR;
                    revFeedL = extL + erOutL * 0.35f;
                    revFeedR = extR + erOutR * 0.35f;
                } else {
                    erBufL[lErW] = bqL;
                    erBufR[lErW] = bqR;
                    directL = bqL;
                    directR = bqR;
                    revFeedL = bqL;
                    revFeedR = bqR;
                }
                lErW = (lErW + 1) & kErMask;
                lXtcW = (lXtcW + 1) & kXtcMask;
            }

            // Modulated 8x8 Hadamard FDN Reverb (zero metallic ringing, true stereo!).
            float procL;
            float procR;
            if constexpr (RunReverb) {
                float revOutL = 0.0f;
                float revOutR = 0.0f;
                processFdnSample(revFeedL, revFeedR, fdnParams, revOutL, revOutR);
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
            erWet += erWetStep;
            if constexpr (DspMode >= 1) {
                sideScale += sideScaleStep;
                itdL += itdLStep;
                itdR += itdRStep;
            }
            if constexpr (DspMode == 2) {
                bassGain += bassGainStep;
            }
        }

        z1L = sanitizeState(lz1L);
        z2L = sanitizeState(lz2L);
        z1R = sanitizeState(lz1R);
        z2R = sanitizeState(lz2R);
        erLpL = sanitizeState(lerLpL);
        erLpR = sanitizeState(lerLpR);
        erWriteIdx = lErW;
        if constexpr (DspMode == 0) {
            xtcLpL = sanitizeState(lXtcLpL);
            xtcLpR = sanitizeState(lXtcLpR);
            xtcWriteIdx = lXtcW;
        }
        if constexpr (DspMode >= 1) {
            bassLpL = sanitizeState(lbassLpL);
            bassLpR = sanitizeState(lbassLpR);
            p1z1L = sanitizeState(lp1z1L);
            p1z2L = sanitizeState(lp1z2L);
            p1z1R = sanitizeState(lp1z1R);
            p1z2R = sanitizeState(lp1z2R);
            itdWriteIdx = lItdW;
        }
        if constexpr (DspMode == 2) {
            p2z1L = sanitizeState(lp2z1L);
            p2z2L = sanitizeState(lp2z2L);
            p2z1R = sanitizeState(lp2z1R);
            p2z2R = sanitizeState(lp2z2R);
        }
        if constexpr (RunReverb) {
            sanitizeFdnStates();
        }
    }

    template <bool IsFloat, bool IsMono>
    void dispatchModeAndReverb(
        int dspMode,
        bool runReverb,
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
        float roomSize,
        const FdnBlockParams& fdnParams
    ) noexcept {
        if (dspMode == 2) {
            if (runReverb) {
                processLoop<IsFloat, IsMono, 2, true>(
                    inPtr, outPtr, frames,
                    b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                    p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBassGain, bassGainStep,
                    startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                    startRvWet, rvWetStep, startSideScale, sideScaleStep,
                    startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                    roomSize, fdnParams);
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
                    roomSize, fdnParams);
            }
        } else if (dspMode == 1) {
            if (runReverb) {
                processLoop<IsFloat, IsMono, 1, true>(
                    inPtr, outPtr, frames,
                    b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                    p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBassGain, bassGainStep,
                    startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                    startRvWet, rvWetStep, startSideScale, sideScaleStep,
                    startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                    roomSize, fdnParams);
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
                    roomSize, fdnParams);
            }
        } else {
            if (runReverb) {
                processLoop<IsFloat, IsMono, 0, true>(
                    inPtr, outPtr, frames,
                    b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                    p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBassGain, bassGainStep,
                    startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                    startRvWet, rvWetStep, startSideScale, sideScaleStep,
                    startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                    roomSize, fdnParams);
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
                    roomSize, fdnParams);
            }
        }
    }

    template <bool IsFloat, bool IsMono, bool RunReverb>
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
        float startBandMix, float bandMixStep,
        float startWhisperMix, float whisperMixStep,
        float startStudioMix, float studioMixStep,
        float /*orbitPhaseRad*/, float /*orbitPhaseStep*/,
        const FdnBlockParams& fdnParams,
        bool runHollowTracker,
        float telemetryOut[5]
    ) noexcept {
        sanitizeBiquad(b0L, b1L, b2L, a1L, a2L);
        sanitizeBiquad(b0R, b1R, b2R, a1R, a2R);
        sanitizeBiquad(p1b0, p1b1, p1b2, p1a1, p1a2);
        sanitizeBiquad(p2b0, p2b1, p2b2, p2a1, p2a2);

        const bool effectiveHollowTracker =
            runHollowTracker || (startGhostMix > 1e-4f) ||
            (startGhostMix + ghostMixStep * static_cast<float>(frames) > 1e-4f);
        const bool needVocalBand =
            effectiveHollowTracker || (startBandMix > 1e-4f) ||
            (startBandMix + bandMixStep * static_cast<float>(frames) > 1e-4f);
        if (effectiveHollowTracker && !hollowTrackerActive && startGhostMix <= 1e-4f) {
            resetHollowTrackerTransientState();
        }
        hollowTrackerActive = effectiveHollowTracker;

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
        int lXtcW = xtcWriteIdx;

        const int erL0 = erTapL[0], erL1 = erTapL[1], erL2 = erTapL[2], erL3 = erTapL[3];
        const int erL4 = erTapL[4], erL5 = erTapL[5], erL6 = erTapL[6], erL7 = erTapL[7];
        const int erR0 = erTapR[0], erR1 = erTapR[1], erR2 = erTapR[2], erR3 = erTapR[3];
        const int erR4 = erTapR[4], erR5 = erTapR[5], erR6 = erTapR[6], erR7 = erTapR[7];

        float lgvHpLp = gvHpLp, lgvBpLp = gvBpLp;
        float lgVowelHp2 = gVowelHp2;
        float lgVowelLp1 = gVowelLp1, lgVowelLp2 = gVowelLp2;
        float lgSideHp1 = gSideHp1, lgSideHp2 = gSideHp2;
        float lgSideLp1 = gSideLp1, lgSideLp2 = gSideLp2;
        float lHarmPhUp = harmPhUp, lHarmPhDn = harmPhDn, lReplyLfoPh = replyLfoPhase;
        float lCurRatioUp = curRatioUp, lCurRatioDn = curRatioDn;
        float lCurWinUp = curWinUp, lCurWinDn = curWinDn;
        float lCurDiatonic = curDiatonicMix;
        float lgHiHpLp = gHiHpLp, lgHiLp = gHiLp, lgLoHpLp = gLoHpLp, lgLoLp = gLoLp;
        float lgApUp1 = gApUp1, lgApUp2 = gApUp2, lgApDn1 = gApDn1, lgApDn2 = gApDn2;
        float lVocFastEnv = vocFastEnv, lVocSlowEnv = vocSlowEnv, lPastVocEnv = pastVocEnv;
        float lPercFastEnv = percFastEnv, lPercSlowEnv = percSlowEnv, lPercGate = percGate;
        float lVocMidEnv = vocMidEnv, lVocSideEnv = vocSideEnv;
        float lClarityGate = clarityGate;
        float lReplyClarityHold = replyClarityHold;
        float lReplyPurityHold = replyPurityHold;
        float lSustainGate = sustainGate, lReplyGate = replyGate;
        float lAbyssHpLpL = abyssHpLpL, lAbyssHpLpR = abyssHpLpR;
        float lBandVocLp = bandVocLp;
        float lXtcLpL = xtcLpL, lXtcLpR = xtcLpR;

        float lSensSubLp = sensSubLp;
        float lSensVocHpLp = sensVocHpLp;
        float lSensVocBp = sensVocBp;
        float lSensHiLp = sensHiLp;
        float lSensHiLp2 = sensHiLp2;
        float accMidSq = 0.0f, accSideSq = 0.0f, accSubSq = 0.0f, accVocSq = 0.0f, accHiSq = 0.0f;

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
        float bandMix = startBandMix;
        float whisperMix = startWhisperMix;
        float studioMix = startStudioMix;

        float* __restrict gBuf = ghostBuf.data();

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
                    inL = sanitizeInput(inF[f]);
                    inR = inL;
                } else {
                    inL = sanitizeInput(inF[f * 2]);
                    inR = sanitizeInput(inF[f * 2 + 1]);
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

            // 1. Raw 5-Band Acoustic Sensor (measures dry input -> zero feedback loop!).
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

            // 2. Sub-bass Anchor (< 85 Hz).
            lbassLpL += lbassAlpha * (inL - lbassLpL);
            lbassLpR += lbassAlpha * (inR - lbassLpR);
            const float dirInL = inL - lbassLpL;
            const float dirInR = inR - lbassLpR;

            const float bassMono = 0.5f * (lbassLpL + lbassLpR);
            const float anchSubL = bassMono * kInvSqrt2 * bassGain;
            const float anchSubR = bassMono * kInvSqrt2 * bassGain;
            const float sweepSubL = bassMono * pL * bassGain;
            const float sweepSubR = bassMono * pR * bassGain;
            const float subAnchorFrac = 0.38f - 0.20f * whisperMix;
            const float subSweepFrac = 1.0f - subAnchorFrac;
            const float finalSubL = anchSubL * subAnchorFrac + sweepSubL * subSweepFrac;
            const float finalSubR = anchSubR * subAnchorFrac + sweepSubR * subSweepFrac;

            // 3. Clean Center Vocal Band (220 Hz - 5.6 kHz) for Ngồi giữa ban nhạc +
            //    Hollow Twin v3 Dense-Mix-Proof Vocal-Purity Extractor (2nd-order 245 Hz HPF,
            //    Vocal-Band Wiener Mid/Side Soft Mask with 0.0 floor, Snare Suppressor, and
            //    YIN Monophonic Harmonicity Gate!).
            if (needVocalBand) {
                lgvHpLp += gvHpAlpha * (midRaw - lgvHpLp);
                lgvBpLp += gvBpAlpha * ((midRaw - lgvHpLp) - lgvBpLp);
            }

            float cleanVowel = 0.0f;
            float wienerGate = 0.0f;
            if (effectiveHollowTracker) {
                // 2nd-order HPF (220 Hz + 245 Hz = -12 dB/oct) rejects snare fundamental & guitar chug!
                lgVowelHp2 += gVowelHp2Alpha * (lgvBpLp - lgVowelHp2);
                const float vocHp2 = lgvBpLp - lgVowelHp2;
                lgVowelLp1 += gVowelAlpha * (vocHp2 - lgVowelLp1);
                lgVowelLp2 += gVowelAlpha * (lgVowelLp1 - lgVowelLp2);

                // Exact matched vocal-band Side extractor (immune to mono kick/sub bass!).
                lgSideHp1 += gvHpAlpha * (sideRaw - lgSideHp1);
                const float sideHp1 = sideRaw - lgSideHp1;
                lgSideHp2 += gVowelHp2Alpha * (sideHp1 - lgSideHp2);
                const float sideHp2 = sideHp1 - lgSideHp2;
                lgSideLp1 += gVowelAlpha * (sideHp2 - lgSideLp1);
                lgSideLp2 += gVowelAlpha * (lgSideLp1 - lgSideLp2);

                // Percussive / Snare Suppressor.
                const float rawVAbs = std::fabs(lgVowelLp2);
                lPercFastEnv += ((rawVAbs > lPercFastEnv) ? percFastAtkAlpha : percFastRelAlpha) * (rawVAbs - lPercFastEnv);
                lPercSlowEnv += percSlowAlpha * (rawVAbs - lPercSlowEnv);
                const float percCrest = lPercFastEnv / std::max(lPercSlowEnv, 0.006f);
                const float targetPercGate = (percCrest > 1.85f)
                    ? std::clamp(1.0f - (percCrest - 1.85f) * 0.55f, 0.08f, 1.0f)
                    : 1.0f;
                lPercGate += ((targetPercGate < lPercGate) ? percGateAtkAlpha : percGateRelAlpha) * (targetPercGate - lPercGate);

                // Vocal-Band Wiener Center-Vocal Soft Mask (0.0 floor -> completely shuts out wide rock guitars!).
                lVocMidEnv += domEnvAlpha * (rawVAbs - lVocMidEnv);
                lVocSideEnv += domEnvAlpha * (std::fabs(lgSideLp2) - lVocSideEnv);
                const float vocBandSum = lVocMidEnv + lVocSideEnv;
                const float vocPurity = (vocBandSum > 0.003f) ? (lVocMidEnv / vocBandSum) : 0.0f;
                const float rawWiener = std::clamp((vocPurity - 0.50f) / 0.28f, 0.0f, 1.0f);
                wienerGate = rawWiener * rawWiener;

                // Track vocal purity across brief breath pauses for Call-and-Response,
                // while immediately ducking if stereo guitars roar during a vocal pause!
                const bool loudStereoWall = (lVocSideEnv > 0.015f && vocPurity < 0.54f);
                if (loudStereoWall) {
                    lReplyPurityHold += replyHoldAtkAlpha * (0.0f - lReplyPurityHold);
                } else if (vocBandSum > 0.008f) {
                    lReplyPurityHold += ((wienerGate > lReplyPurityHold) ? replyHoldAtkAlpha : replyHoldRelAlpha) *
                        (wienerGate - lReplyPurityHold);
                } else {
                    lReplyPurityHold += replyHoldRelAlpha * (0.0f - lReplyPurityHold);
                }

                // Smooth YIN Monophonic Harmonicity Gate (1.0 on singing voice, 0.0 on distorted power chords!).
                const float targetClarity = std::clamp((pitchClarity - 0.26f) / 0.36f, 0.0f, 1.0f);
                lClarityGate += ((targetClarity > lClarityGate) ? clarityAtkAlpha : clarityRelAlpha) *
                    (targetClarity - lClarityGate);
                lReplyClarityHold += ((targetClarity > lReplyClarityHold) ? replyHoldAtkAlpha : replyHoldRelAlpha) *
                    (targetClarity - lReplyClarityHold);

                cleanVowel = lgVowelLp2 * lPercGate;
                gBuf[lGhostW] = cleanVowel;

                pitchDecimAcc += cleanVowel;
                if (++pitchDecimCounter >= kPitchDecim) {
                    pitchBuf[pitchWriteIdx] = pitchDecimAcc * (1.0f / static_cast<float>(kPitchDecim));
                    pitchWriteIdx = (pitchWriteIdx + 1) & kPitchBufMask;
                    pitchDecimAcc = 0.0f;
                    pitchDecimCounter = 0;
                    if (++pitchHopCounter >= kPitchHop) {
                        pitchHopCounter = 0;
                        analyzePitchAndHarmony();
                    }
                }
            }

            float mainL = dirInL;
            float mainR = dirInR;

            // 3a. "Hát bè" v3 (HOLLOW_TWIN): Vocal-Purity-Gated Diatonic PSOLA Harmony + Call-Response!
            float ghostOutL = 0.0f;
            float ghostOutR = 0.0f;
            if (ghostMix > 1e-4f) {
                const float curAbs = std::fabs(cleanVowel);
                lVocFastEnv += ((curAbs > lVocFastEnv) ? vocFastAtkAlpha : vocFastRelAlpha) * (curAbs - lVocFastEnv);
                lVocSlowEnv += ((curAbs > lVocSlowEnv) ? vocSlowAtkAlpha : vocSlowRelAlpha) * (curAbs - lVocSlowEnv);

                // Dual-gated Sustain Swell: requires sustained singing + center vocal purity + YIN harmonicity!
                const float sustainRatio = lVocSlowEnv / std::max(lVocFastEnv, 0.006f);
                const float vocalPurityMask = wienerGate * lClarityGate;
                const float targetSwell = (lVocSlowEnv > 0.014f && sustainRatio > 0.56f)
                    ? std::clamp((sustainRatio - 0.56f) / 0.30f, 0.0f, 1.0f) * vocalPurityMask
                    : 0.0f;
                lSustainGate += ((targetSwell > lSustainGate) ? gateAtkAlpha : gateRelAlpha) * (targetSwell - lSustainGate);

                if (std::fabs(tgtRatioUp - lCurRatioUp) > 0.35f) {
                    lCurRatioUp = tgtRatioUp;
                } else {
                    lCurRatioUp += ratioSmoothAlpha * (tgtRatioUp - lCurRatioUp);
                }
                if (std::fabs(tgtRatioDn - lCurRatioDn) > 0.18f) {
                    lCurRatioDn = tgtRatioDn;
                } else {
                    lCurRatioDn += ratioSmoothAlpha * (tgtRatioDn - lCurRatioDn);
                }
                lCurWinUp += ratioSmoothAlpha * (tgtWinUp - lCurWinUp);
                lCurWinDn += ratioSmoothAlpha * (tgtWinDn - lCurWinDn);
                lCurDiatonic += ratioSmoothAlpha * (tgtDiatonicMix - lCurDiatonic);

                // Upper Backing Voice (Right).
                const float safeWinUp = std::max(256.0f, lCurWinUp);
                const float incUp = std::max(0.01f, lCurRatioUp - 1.0f) / safeWinUp;
                lHarmPhUp += incUp;
                if (lHarmPhUp >= 1.0f) lHarmPhUp -= 1.0f;
                const float phUpA = lHarmPhUp;
                float phUpB = phUpA + 0.5f;
                if (phUpB >= 1.0f) phUpB -= 1.0f;
                const float wUpA = 0.5f * (1.0f - std::cos(kTwoPiF * phUpA));
                const float wUpB = 1.0f - wUpA;
                const float rawUp =
                    wUpA * readGhostFractionalDelay(gBuf, lGhostW, harmBaseUp + (1.0f - phUpA) * safeWinUp) +
                    wUpB * readGhostFractionalDelay(gBuf, lGhostW, harmBaseUp + (1.0f - phUpB) * safeWinUp);
                lgHiHpLp += gHiHpAlpha * (rawUp - lgHiHpLp);
                const float hiHp = rawUp - lgHiHpLp;
                lgHiLp += gHiLpAlpha * (hiHp - lgHiLp);
                const float apCoeffU1 = 0.58f - 0.16f * lCurDiatonic;
                const float apCoeffU2 = 0.50f - 0.14f * lCurDiatonic;
                const float apU1 = apCoeffU1 * lgHiLp + lgApUp1;
                lgApUp1 = lgHiLp - apCoeffU1 * apU1;
                const float highChoir = -apCoeffU2 * apU1 + lgApUp2;
                lgApUp2 = apU1 + apCoeffU2 * highChoir;

                // Lower Backing Voice (Left).
                const float safeWinDn = std::max(256.0f, lCurWinDn);
                const float incDn = std::max(0.01f, 1.0f - lCurRatioDn) / safeWinDn;
                lHarmPhDn += incDn;
                if (lHarmPhDn >= 1.0f) lHarmPhDn -= 1.0f;
                const float phDnA = lHarmPhDn;
                float phDnB = phDnA + 0.5f;
                if (phDnB >= 1.0f) phDnB -= 1.0f;
                const float wDnA = 0.5f * (1.0f - std::cos(kTwoPiF * phDnA));
                const float wDnB = 1.0f - wDnA;
                const float rawDn =
                    wDnA * readGhostFractionalDelay(gBuf, lGhostW, harmBaseDn + phDnA * safeWinDn) +
                    wDnB * readGhostFractionalDelay(gBuf, lGhostW, harmBaseDn + phDnB * safeWinDn);
                lgLoHpLp += gLoHpAlpha * (rawDn - lgLoHpLp);
                const float loHp = rawDn - lgLoHpLp;
                lgLoLp += gLoLpAlpha * (loHp - lgLoLp);
                const float apCoeffD1 = 0.58f - 0.16f * lCurDiatonic;
                const float apCoeffD2 = 0.50f - 0.14f * lCurDiatonic;
                const float apD1 = -apCoeffD1 * lgLoLp + lgApDn1;
                lgApDn1 = lgLoLp + apCoeffD1 * apD1;
                const float lowChoir = apCoeffD2 * apD1 + lgApDn2;
                lgApDn2 = apD1 - apCoeffD2 * lowChoir;

                // Sidechain-Ducked Phrase-End Call-and-Response (gated by pause purity + YIN harmonicity!).
                lReplyLfoPh += replyLfoInc;
                if (lReplyLfoPh >= 1.0f) lReplyLfoPh -= 1.0f;
                const float rAng = kTwoPiF * lReplyLfoPh;
                const float replyRawL = readGhostFractionalDelay(gBuf, lGhostW, replyDelayL + replyModDepth * std::sin(rAng));
                const float replyRawR = readGhostFractionalDelay(gBuf, lGhostW, replyDelayR + replyModDepth * std::cos(rAng));
                const float pastAbs = 0.5f * (std::fabs(replyRawL) + std::fabs(replyRawR));
                lPastVocEnv += pastEnvAlpha * (pastAbs - lPastVocEnv);
                const float duckRatio = lVocFastEnv / std::max(lPastVocEnv, 0.008f);
                const float replyGuard = lReplyPurityHold * lReplyClarityHold;
                const float targetReply = (lPastVocEnv > 0.011f && duckRatio < 0.72f)
                    ? std::clamp((0.72f - duckRatio) / 0.42f, 0.0f, 1.0f) * replyGuard
                    : 0.0f;
                lReplyGate += ((targetReply > lReplyGate) ? replyAtkAlpha : replyRelAlpha) * (targetReply - lReplyGate);

                const float hiGain = 0.58f - 0.14f * lCurDiatonic;
                const float loGain = 0.54f - 0.12f * lCurDiatonic;
                const float swellL = (lowChoir * loGain + highChoir * 0.08f) * lSustainGate;
                const float swellR = (highChoir * hiGain + lowChoir * 0.08f) * lSustainGate;
                const float ansL = (replyRawL * 0.72f + lowChoir * 0.30f) * lReplyGate;
                const float ansR = (replyRawR * 0.72f + highChoir * 0.30f) * lReplyGate;

                ghostOutL = (swellL + ansL * 0.76f) * ghostMix * gain;
                ghostOutR = (swellR + ansR * 0.76f) * ghostMix * gain;
            }
            if (effectiveHollowTracker) {
                lGhostW = (lGhostW + 1) & kGhostMask;
            }

            // 3b. "Ngồi giữa ban nhạc" (BAND_SURROUND).
            float bandVocOut = 0.0f;
            if (bandMix > 1e-4f) {
                const float vHold = lgvBpLp * (0.90f * bandMix);
                mainL -= vHold;
                mainR -= vHold;
                lBandVocLp += bandVocShelfAlpha * (lgvBpLp - lBandVocLp);
                const float crispVoc = lgvBpLp + (lgvBpLp - lBandVocLp) * 0.22f;
                bandVocOut = crispVoc * (0.92f * kInvSqrt2 * 1.08f) * bandMix * gain;
            }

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

            const float pinL = p2b0 * p1L + lp2z1L;
            lp2z1L = p2b1 * p1L - p2a1 * pinL + lp2z2L;
            lp2z2L = p2b2 * p1L - p2a2 * pinL;

            const float pinR = p2b0 * p1R + lp2z1R;
            lp2z1R = p2b1 * p1R - p2a1 * pinR + lp2z2R;
            lp2z2R = p2b2 * p1R - p2a2 * pinR;

            // 5. Directional Early Reflections.
            erBufL[lErW] = pinL + bandVocOut * 0.25f;
            erBufR[lErW] = pinR + bandVocOut * 0.25f;
            float erOutL = 0.0f;
            float erOutR = 0.0f;
            if (erWet > 1e-4f) {
                float rawErL;
                float rawErR;
                if (studioMix > 0.35f) {
                    rawErL =
                        erBufL[(lErW - erL4) & kErMask] * 0.42f +
                        erBufR[(lErW - erL0) & kErMask] * -0.36f +
                        erBufL[(lErW - erL1) & kErMask] * 0.32f +
                        erBufR[(lErW - erL2) & kErMask] * -0.26f +
                        erBufL[(lErW - erL3) & kErMask] * 0.22f +
                        erBufR[(lErW - erL7) & kErMask] * -0.18f;
                    rawErR =
                        erBufR[(lErW - erR4) & kErMask] * 0.42f +
                        erBufL[(lErW - erR0) & kErMask] * -0.36f +
                        erBufR[(lErW - erR1) & kErMask] * 0.32f +
                        erBufL[(lErW - erR2) & kErMask] * -0.26f +
                        erBufR[(lErW - erR3) & kErMask] * 0.22f +
                        erBufL[(lErW - erR7) & kErMask] * -0.18f;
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

            float directL = pinL + finalSubL + erOutL + ghostOutL + bandVocOut;
            float directR = pinR + finalSubR + erOutR + ghostOutR + bandVocOut;

            // 6. ABYSS VACUUM 195 Hz deep cavern suction HPF.
            lAbyssHpLpL += abyssHpAlpha * (directL - lAbyssHpLpL);
            lAbyssHpLpR += abyssHpAlpha * (directR - lAbyssHpLpR);
            if (abyssMix > 1e-4f) {
                const float vac = 0.84f * abyssMix;
                directL -= lAbyssHpLpL * vac;
                directR -= lAbyssHpLpR * vac;
            }

            // 7. STUDIO MONITORS ("Loa phòng thu trước mặt"): 0.27 ms head-shadowed Binaural Crossfeed.
            xtcBufL[lXtcW] = directL;
            xtcBufR[lXtcW] = directR;
            if (studioMix > 1e-4f) {
                const float delR = xtcBufR[(lXtcW - xtcTap) & kXtcMask];
                const float delL = xtcBufL[(lXtcW - xtcTap) & kXtcMask];
                lXtcLpR += xtcLpAlpha * (delR - lXtcLpR);
                lXtcLpL += xtcLpAlpha * (delL - lXtcLpL);
                const float directScale = 1.0f - 0.14f * studioMix;
                const float feedScale = 0.38f * studioMix;
                const float norm = 1.0f - 0.08f * studioMix;
                directL = (directL * directScale + lXtcLpR * feedScale) * norm;
                directR = (directR * directScale + lXtcLpL * feedScale) * norm;
            }
            lXtcW = (lXtcW + 1) & kXtcMask;

            // 8. Studio Modulated 8x8 Hadamard FDN Reverb (zero metallic resonance, blooming 360° in Abyss!).
            float procL;
            float procR;
            if constexpr (RunReverb) {
                const float leadRevKeep = 1.0f - 0.72f * ghostMix;
                const float revFeedL = pinL * leadRevKeep + ghostOutL * 0.95f + bandVocOut * 0.18f;
                const float revFeedR = pinR * leadRevKeep + ghostOutR * 0.95f + bandVocOut * 0.18f;

                float revOutL = 0.0f;
                float revOutR = 0.0f;
                processFdnSample(revFeedL, revFeedR, fdnParams, revOutL, revOutR);

                const float voidOpen = std::clamp(std::max((rvWet - 0.16f) * 5.0f, studioMix), 0.0f, 1.0f);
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
            bandMix += bandMixStep;
            whisperMix += whisperMixStep;
            studioMix += studioMixStep;
        }

        z1L = sanitizeState(lz1L); z2L = sanitizeState(lz2L);
        z1R = sanitizeState(lz1R); z2R = sanitizeState(lz2R);
        bassLpL = sanitizeState(lbassLpL); bassLpR = sanitizeState(lbassLpR);
        p1z1L = sanitizeState(lp1z1L); p1z2L = sanitizeState(lp1z2L);
        p1z1R = sanitizeState(lp1z1R); p1z2R = sanitizeState(lp1z2R);
        p2z1L = sanitizeState(lp2z1L); p2z2L = sanitizeState(lp2z2L);
        p2z1R = sanitizeState(lp2z1R); p2z2R = sanitizeState(lp2z2R);
        erLpL = sanitizeState(lerLpL); erLpR = sanitizeState(lerLpR);
        itdWriteIdx = lItdW;
        erWriteIdx = lErW;
        ghostWriteIdx = lGhostW;
        xtcWriteIdx = lXtcW;
        gvHpLp = sanitizeState(lgvHpLp);
        gvBpLp = sanitizeState(lgvBpLp);
        gVowelHp2 = sanitizeState(lgVowelHp2);
        gVowelLp1 = sanitizeState(lgVowelLp1);
        gVowelLp2 = sanitizeState(lgVowelLp2);
        gSideHp1 = sanitizeState(lgSideHp1);
        gSideHp2 = sanitizeState(lgSideHp2);
        gSideLp1 = sanitizeState(lgSideLp1);
        gSideLp2 = sanitizeState(lgSideLp2);
        harmPhUp = lHarmPhUp;
        harmPhDn = lHarmPhDn;
        replyLfoPhase = lReplyLfoPh;
        curRatioUp = lCurRatioUp;
        curRatioDn = lCurRatioDn;
        curWinUp = lCurWinUp;
        curWinDn = lCurWinDn;
        curDiatonicMix = lCurDiatonic;
        gHiHpLp = sanitizeState(lgHiHpLp);
        gHiLp = sanitizeState(lgHiLp);
        gLoHpLp = sanitizeState(lgLoHpLp);
        gLoLp = sanitizeState(lgLoLp);
        gApUp1 = sanitizeState(lgApUp1);
        gApUp2 = sanitizeState(lgApUp2);
        gApDn1 = sanitizeState(lgApDn1);
        gApDn2 = sanitizeState(lgApDn2);
        vocFastEnv = sanitizeState(lVocFastEnv);
        vocSlowEnv = sanitizeState(lVocSlowEnv);
        pastVocEnv = sanitizeState(lPastVocEnv);
        percFastEnv = sanitizeState(lPercFastEnv);
        percSlowEnv = sanitizeState(lPercSlowEnv);
        percGate = sanitizeState(lPercGate);
        vocMidEnv = sanitizeState(lVocMidEnv);
        vocSideEnv = sanitizeState(lVocSideEnv);
        clarityGate = sanitizeState(lClarityGate);
        replyClarityHold = sanitizeState(lReplyClarityHold);
        replyPurityHold = sanitizeState(lReplyPurityHold);
        sustainGate = sanitizeState(lSustainGate);
        replyGate = sanitizeState(lReplyGate);
        abyssHpLpL = sanitizeState(lAbyssHpLpL); abyssHpLpR = sanitizeState(lAbyssHpLpR);
        bandVocLp = sanitizeState(lBandVocLp);
        xtcLpL = sanitizeState(lXtcLpL); xtcLpR = sanitizeState(lXtcLpR);
        sensSubLp = sanitizeState(lSensSubLp);
        sensVocHpLp = sanitizeState(lSensVocHpLp);
        sensVocBp = sanitizeState(lSensVocBp);
        sensHiLp = sanitizeState(lSensHiLp);
        sensHiLp2 = sanitizeState(lSensHiLp2);
        if constexpr (RunReverb) {
            sanitizeFdnStates();
        }

        const float invN = 1.0f / static_cast<float>(std::max(1, frames));
        telemetryOut[0] = std::sqrt(std::max(0.0f, accMidSq) * invN);
        telemetryOut[1] = std::sqrt(std::max(0.0f, accSideSq) * invN);
        telemetryOut[2] = std::sqrt(std::max(0.0f, accSubSq) * invN);
        telemetryOut[3] = std::sqrt(std::max(0.0f, accVocSq) * invN);
        telemetryOut[4] = std::sqrt(std::max(0.0f, accHiSq) * invN);
    }

    template <bool IsFloat, bool IsMono>
    void dispatchFsz(
        bool runReverb,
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
        float startBandMix, float bandMixStep,
        float startWhisperMix, float whisperMixStep,
        float startStudioMix, float studioMixStep,
        float orbitPhaseRad, float orbitPhaseStep,
        const FdnBlockParams& fdnParams,
        bool runHollowTracker,
        float telemetryOut[5]
    ) noexcept {
        if (runReverb) {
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
                startBandMix, bandMixStep, startWhisperMix, whisperMixStep,
                startStudioMix, studioMixStep, orbitPhaseRad, orbitPhaseStep,
                fdnParams, runHollowTracker, telemetryOut);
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
                startBandMix, bandMixStep, startWhisperMix, whisperMixStep,
                startStudioMix, studioMixStep, orbitPhaseRad, orbitPhaseStep,
                fdnParams, runHollowTracker, telemetryOut);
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

    ScopedFlushToZero ftzGuard;

    const uint8_t* inPtr = inBase + inputOffsetBytes;
    uint8_t* outPtr = outBase + outputOffsetBytes;

    const FdnBlockParams fdnParams = core->computeFdnBlockParams(roomSize, damp, width);
    const float endRvWet = startRvWet + rvWetStep * static_cast<float>(frames);
    const bool runReverb = (startRvWet > 1e-4f || endRvWet > 1e-4f);
    const int mode = std::clamp(static_cast<int>(dspMode), 0, 2);

    if (isFloatPcm) {
        if (isMono) {
            core->dispatchModeAndReverb<true, true>(
                mode, runReverb, inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                roomSize, fdnParams);
        } else {
            core->dispatchModeAndReverb<true, false>(
                mode, runReverb, inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                roomSize, fdnParams);
        }
    } else {
        if (isMono) {
            core->dispatchModeAndReverb<false, true>(
                mode, runReverb, inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                roomSize, fdnParams);
        } else {
            core->dispatchModeAndReverb<false, false>(
                mode, runReverb, inPtr, outPtr, frames,
                b0L, b1L, b2L, a1L, a2L, b0R, b1R, b2R, a1R, a2R,
                p1b0, p1b1, p1b2, p1a1, p1a2, p2b0, p2b1, p2b2, p2a1, p2a2,
                startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                startGain, gainStep, startBassGain, bassGainStep,
                startBqWetL, bqWetLStep, startBqWetR, bqWetRStep,
                startRvWet, rvWetStep, startSideScale, sideScaleStep,
                startItdL, itdLStep, startItdR, itdRStep, startErWet, erWetStep,
                roomSize, fdnParams);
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
    jboolean runHollowTracker,
    jfloatArray telemetryOut
) {
    auto* core = reinterpret_cast<SpatialDspCore*>(handle);
    if (core == nullptr || frames <= 0) return;

    auto* inBase = static_cast<const uint8_t*>(env->GetDirectBufferAddress(inputBuffer));
    auto* outBase = static_cast<uint8_t*>(env->GetDirectBufferAddress(outputBuffer));
    if (inBase == nullptr || outBase == nullptr) return;

    ScopedFlushToZero ftzGuard;

    const uint8_t* inPtr = inBase + inputOffsetBytes;
    uint8_t* outPtr = outBase + outputOffsetBytes;

    const FdnBlockParams fdnParams = core->computeFdnBlockParams(roomSize, damp, width);
    const float endRvWet = startRvWet + rvWetStep * static_cast<float>(frames);
    const bool runReverb = (startRvWet > 1e-4f || endRvWet > 1e-4f);
    const bool enableHollow = (runHollowTracker != JNI_FALSE);
    float telemetry[5] = {0.0f, 0.0f, 0.0f, 0.0f, 0.0f};

    if (isFloatPcm) {
        if (isMono) {
            core->dispatchFsz<true, true>(
                runReverb, inPtr, outPtr, frames,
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
                fdnParams, enableHollow, telemetry);
        } else {
            core->dispatchFsz<true, false>(
                runReverb, inPtr, outPtr, frames,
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
                fdnParams, enableHollow, telemetry);
        }
    } else {
        if (isMono) {
            core->dispatchFsz<false, true>(
                runReverb, inPtr, outPtr, frames,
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
                fdnParams, enableHollow, telemetry);
        } else {
            core->dispatchFsz<false, false>(
                runReverb, inPtr, outPtr, frames,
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
                fdnParams, enableHollow, telemetry);
        }
    }

    if (telemetryOut != nullptr && env->GetArrayLength(telemetryOut) >= 5) {
        env->SetFloatArrayRegion(telemetryOut, 0, 5, telemetry);
    }
}

}  // extern "C"
