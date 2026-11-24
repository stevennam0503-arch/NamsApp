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

    // 5. `fsz` 6-Effect Music-Reactive Director state ("Sát tai", "Song ca",
    //    "Hố đen hút xa", "Nhịp đập theo bass", "Ngồi giữa ban nhạc", "Loa phòng thu trước mặt").
    std::vector<float> ghostBuf;
    float xtcBufL[kXtcBufSize] = {};
    float xtcBufR[kXtcBufSize] = {};
    int ghostWriteIdx = 0;
    int xtcWriteIdx = 0;

    // Shared clean center vocal band (220 Hz - 5.6 kHz) for Song ca & Ngồi giữa ban nhạc.
    float gvHpLp = 0.0f;
    float gvBpLp = 0.0f;
    float gvHpAlpha = 0.028f;
    float gvBpAlpha = 0.52f;

    // Hát bè v2 (Artist-Grade Scale-Aware Diatonic Harmony + Percussive Rejection + PSOLA Windowing!):
    // - Untouched dead-center Lead;
    // - Real-time 8x-decimated YIN pitch tracker + 12-bin Krumhansl-Kessler Major/Minor Key lock;
    // - Even-period Pitch-Synchronous Hann (2*k*T0) singing Diatonic 3rds/4ths (+3/+4 st R, -3/-4/-5 st L)
    //   when key & pitch confidence are high, seamlessly falling back to safe octave (+12/-12 st) otherwise;
    // - Snare/percussive transient suppressor + Center-dominance guard + Sustain Swell + Sidechain Reply!
    float gVowelLp1 = 0.0f;
    float gVowelLp2 = 0.0f;
    float gVowelAlpha = 0.22f;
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
    float gHiHpAlpha = 0.044f;
    float gHiLp = 0.0f;
    float gHiLpAlpha = 0.31f;
    float gLoHpLp = 0.0f;
    float gLoHpAlpha = 0.021f;
    float gLoLp = 0.0f;
    float gLoLpAlpha = 0.24f;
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
    float midDomEnv = 0.0f;
    float sideDomEnv = 0.0f;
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

    // Abyss Vacuum (195 Hz suction HPF) state — preserved 100%.
    float abyssHpLpL = 0.0f;
    float abyssHpLpR = 0.0f;
    float abyssHpAlpha = 0.025f;

    // Band Surround ("Ngồi giữa ban nhạc"): subtle front-center vocal sheen LP.
    float bandVocLp = 0.0f;
    float bandVocShelfAlpha = 0.30f;

    // Studio Monitors ("Loa phòng thu trước mặt"): true 0.27ms head-shadowed Binaural Crossfeed.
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

        constexpr double kTwoPi = 6.283185307179586;
        const double sr = static_cast<double>(sampleRate);
        bassAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 120.0 / sr));
        hyperBassAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 85.0 / sr));
        erAirAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 6000.0 / sr));

        // 1. Shared center vocal band (220 Hz - 5.6 kHz) for Ngồi giữa ban nhạc +
        //    Artist-Grade Hát bè v2 (220 Hz - 2.1 kHz pure vowel band, snare suppressor,
        //    real-time YIN pitch + 12-bin Key detector, Diatonic 3rd/4th PSOLA harmony,
        //    and sidechain-ducked 195/255 ms stereo Call-and-Response phrase answers!).
        gvHpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 220.0 / sr));
        gvBpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 5600.0 / sr));
        gVowelAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 2100.0 / sr));
        harmBaseUp = static_cast<float>(0.016 * sr);
        harmWinUp = std::max(256.0f, static_cast<float>(0.044 * sr));
        harmBaseDn = static_cast<float>(0.020 * sr);
        harmWinDn = std::max(256.0f, static_cast<float>(0.048 * sr));
        ratioSmoothAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.042 * sr)));
        replyDelayL = std::min(static_cast<float>(0.195 * sr), static_cast<float>(kGhostBufSize - 256));
        replyDelayR = std::min(static_cast<float>(0.255 * sr), static_cast<float>(kGhostBufSize - 256));
        replyModDepth = static_cast<float>(0.0020 * sr);
        replyLfoInc = static_cast<float>(0.38 / sr);
        gHiHpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 250.0 / sr));
        gHiLpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 2900.0 / sr));
        gLoHpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 155.0 / sr));
        gLoLpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 2100.0 / sr));
        vocFastAtkAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.018 * sr)));
        vocFastRelAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.075 * sr)));
        vocSlowAtkAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.280 * sr)));
        vocSlowRelAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.400 * sr)));
        percFastAtkAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.002 * sr)));
        percFastRelAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.024 * sr)));
        percSlowAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.045 * sr)));
        percGateAtkAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.0025 * sr)));
        percGateRelAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.045 * sr)));
        domEnvAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.060 * sr)));
        pastEnvAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.045 * sr)));
        gateAtkAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.240 * sr)));
        gateRelAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.160 * sr)));
        replyAtkAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.075 * sr)));
        replyRelAlpha = static_cast<float>(1.0 - std::exp(-1.0 / (0.028 * sr)));

        // 2. Abyss Vacuum (195 Hz deep cavern suction HPF) — preserved 100%.
        abyssHpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 195.0 / sr));

        // 3. Band Surround ("Ngồi giữa ban nhạc"): front-center vocal sheen LP @ 2.8 kHz.
        bandVocShelfAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 2800.0 / sr));

        // 4. Studio Monitors ("Loa phòng thu trước mặt"): true 0.27 ms head-shadowed Binaural Crossfeed.
        xtcTap = std::clamp(static_cast<int>(std::lround(0.00027 * sr)), 1, kXtcBufSize - 2);
        xtcLpAlpha = static_cast<float>(1.0 - std::exp(-kTwoPi * 2400.0 / sr));

        // 5. 5-Band Raw Input Sensor.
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
        xtcWriteIdx = 0;
        gvHpLp = gvBpLp = 0.0f;
        gVowelLp1 = gVowelLp2 = 0.0f;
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
        midDomEnv = sideDomEnv = 0.0f;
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

    /**
     * Runs once every 1024 audio frames (~21.3 ms @ 48 kHz) on the 8x-decimated pure vowel buffer:
     * 1. YIN CMNDF pitch detector (85 Hz..1000 Hz) with parabolic sub-cent interpolation;
     * 2. 12-bin Krumhansl-Kessler Chromagram Major/Minor Song Key lock (~6s sliding memory);
     * 3. Diatonic 3rd/4th harmony target ratios (+3/+4 st UP, -3/-4/-5 st DOWN) with fail-safe
     *    octave fallback (+12/-12 st) whenever key or pitch confidence is low or chromatic;
     * 4. Even-period Pitch-Synchronous Overlap-Add window length (win = 2 * k * T0) for zero
     *    crossfade phase cancellation!
     */
    void analyzePitchAndHarmony() noexcept {
        if (configuredRate <= 0) return;
        const float decSr = static_cast<float>(configuredRate) / static_cast<float>(kPitchDecim);
        const int minLag = std::max(4, static_cast<int>(std::floor(decSr / 1000.0f)));
        const int maxLag = std::min(96, static_cast<int>(std::ceil(decSr / 85.0f)));
        constexpr int kYinW = 128;

        // Gather contiguous 228-sample window ending at pitchWriteIdx.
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

        // Gently decay chroma memory (~6s time constant) so song key adapts smoothly on modulation.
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

        // 1. YIN Difference + CMNDF.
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

        // First local minimum below 0.24 threshold (avoids octave-doubling traps!).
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

        // Textbook YIN Step 5: unbiased parabolic interpolation on raw difference d(tau) (NOT skewed CMNDF!).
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
        pitchHoldHops = 14; // ~300 ms graceful hold across short consonant gaps.

        // 2. Pitch-Synchronous Overlap-Add window (exact EVEN multiple 2*k*T0 -> zero phase cancel!).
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

        // 3. 12-Bin Chromagram Accumulation + Krumhansl-Kessler Major/Minor Key Lock.
        const float midi = 69.0f + 12.0f * std::log2(f0 / 440.0f);
        const int pc = ((static_cast<int>(std::lround(midi)) % 12) + 12) % 12;
        const float weight = clarity * std::min(rms * 4.0f, 1.0f);
        chromaHist[pc] += weight;
        chromaTotal += weight;

        // Count distinct active pitch classes (prevents guessing Major vs Minor on a single isolated tone!).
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

            // Hysteresis: switch key cleanly when new key beats current key decisively.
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

        // 4. Compute Exact Diatonic Harmony Intervals (+3/+4 st UP, -3/-4/-5 st DOWN) with Fail-Safe Octave!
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
        // Fail-safe always-in-key Angelic Octave (+12/-12 st) when key not yet locked or chromatic note!
        tgtRatioUp = 2.0f;
        tgtRatioDn = 0.5f;
        tgtDiatonicMix = 0.0f;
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
        float startBandMix, float bandMixStep,
        float startWhisperMix, float whisperMixStep,
        float startStudioMix, float studioMixStep,
        float /*orbitPhaseRad*/, float /*orbitPhaseStep*/,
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
        int lXtcW = xtcWriteIdx;

        const int erL0 = erTapL[0], erL1 = erTapL[1], erL2 = erTapL[2], erL3 = erTapL[3];
        const int erL4 = erTapL[4], erL5 = erTapL[5], erL6 = erTapL[6], erL7 = erTapL[7];
        const int erR0 = erTapR[0], erR1 = erTapR[1], erR2 = erTapR[2], erR3 = erTapR[3];
        const int erR4 = erTapR[4], erR5 = erTapR[5], erR6 = erTapR[6], erR7 = erTapR[7];

        float lgvHpLp = gvHpLp, lgvBpLp = gvBpLp;
        float lgVowelLp1 = gVowelLp1, lgVowelLp2 = gVowelLp2;
        float lHarmPhUp = harmPhUp, lHarmPhDn = harmPhDn, lReplyLfoPh = replyLfoPhase;
        float lCurRatioUp = curRatioUp, lCurRatioDn = curRatioDn;
        float lCurWinUp = curWinUp, lCurWinDn = curWinDn;
        float lCurDiatonic = curDiatonicMix;
        float lgHiHpLp = gHiHpLp, lgHiLp = gHiLp, lgLoHpLp = gLoHpLp, lgLoLp = gLoLp;
        float lgApUp1 = gApUp1, lgApUp2 = gApUp2, lgApDn1 = gApDn1, lgApDn2 = gApDn2;
        float lVocFastEnv = vocFastEnv, lVocSlowEnv = vocSlowEnv, lPastVocEnv = pastVocEnv;
        float lPercFastEnv = percFastEnv, lPercSlowEnv = percSlowEnv, lPercGate = percGate;
        float lMidDomEnv = midDomEnv, lSideDomEnv = sideDomEnv;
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

            // 2. Sub-bass Anchor (< 85 Hz): 38% center / 62% sweep normally,
            //    tightening to 18% cushion / 82% ear-hugging sweep in "Sát tai"!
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

            // 3. Clean Center Vocal Band (220 Hz - 5.6 kHz) for "Ngồi giữa ban nhạc" +
            //    Pure Vowel Band (220 Hz - 2.1 kHz) + Snare/Percussive Transient Suppressor +
            //    Continuous 8x-decimated YIN Pitch & Song-Key Chromagram Tracker!
            lgvHpLp += gvHpAlpha * (midRaw - lgvHpLp);
            lgvBpLp += gvBpAlpha * ((midRaw - lgvHpLp) - lgvBpLp);
            lgVowelLp1 += gVowelAlpha * (lgvBpLp - lgVowelLp1);
            lgVowelLp2 += gVowelAlpha * (lgVowelLp1 - lgVowelLp2);

            // Percussive / Snare Suppressor: detects razor-fast snare cracks (<12 ms spikes) and ducks
            // the harmonizer feed BEFORE writing into ghostBuf so snare hits never get pitched or echoed!
            const float rawVAbs = std::fabs(lgVowelLp2);
            lPercFastEnv += ((rawVAbs > lPercFastEnv) ? percFastAtkAlpha : percFastRelAlpha) * (rawVAbs - lPercFastEnv);
            lPercSlowEnv += percSlowAlpha * (rawVAbs - lPercSlowEnv);
            const float percCrest = lPercFastEnv / std::max(lPercSlowEnv, 0.006f);
            const float targetPercGate = (percCrest > 1.85f)
                ? std::clamp(1.0f - (percCrest - 1.85f) * 0.55f, 0.10f, 1.0f)
                : 1.0f;
            lPercGate += ((targetPercGate < lPercGate) ? percGateAtkAlpha : percGateRelAlpha) * (targetPercGate - lPercGate);

            // Center-dominance guard (reduces wide-stereo instrument bleed when no centered vocal is present).
            lMidDomEnv += domEnvAlpha * (std::fabs(midRaw) - lMidDomEnv);
            lSideDomEnv += domEnvAlpha * (std::fabs(sideRaw) - lSideDomEnv);
            const float centerDomGate = std::clamp((lMidDomEnv / std::max(lMidDomEnv + lSideDomEnv, 0.008f) - 0.34f) * 3.2f, 0.25f, 1.0f);

            const float cleanVowel = lgVowelLp2 * lPercGate;
            gBuf[lGhostW] = cleanVowel;

            // Continuously feed 8x-decimated YIN + Key Chromagram so song key is already locked when Hát bè starts!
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

            float mainL = dirInL;
            float mainR = dirInR;

            // 3a. "Hát bè" v2 (HOLLOW_TWIN): ARTIST-GRADE SCALE-AWARE DIATONIC HARMONY + PSOLA + CALL-RESPONSE!
            //     - Lead stays 100% UNTOUCHED dead-center in front!
            //     - Layer 1 (Sustained Vowel Harmony Swell): ONLY swells smoothly on sustained melodic notes
            //       (>260 ms, stays silent on rapid lyrics/rap!) singing Diatonic 3rds/4ths (+3/+4 st Right,
            //       -3/-4/-5 st Left) with Even-Period Pitch-Synchronous Hann (2*k*T0), automatically falling
            //       back to safe always-in-key Octave (+12/-12 st) whenever key/pitch confidence is low!
            //     - Layer 2 (Sidechain-Ducked Phrase-End Call-and-Response): Strictly 0.000 while Lead sings,
            //       blooming stereo harmonized vocal-booth answers (195 ms L / 255 ms R) when Lead pauses!
            float ghostOutL = 0.0f;
            float ghostOutR = 0.0f;
            if (ghostMix > 1e-4f) {
                const float curAbs = std::fabs(cleanVowel);
                lVocFastEnv += ((curAbs > lVocFastEnv) ? vocFastAtkAlpha : vocFastRelAlpha) * (curAbs - lVocFastEnv);
                lVocSlowEnv += ((curAbs > lVocSlowEnv) ? vocSlowAtkAlpha : vocSlowRelAlpha) * (curAbs - lVocSlowEnv);

                // Sustain Swell Gate: opens smoothly ONLY on sustained sung notes, stays closed on rapid speech/rap!
                const float sustainRatio = lVocSlowEnv / std::max(lVocFastEnv, 0.006f);
                const float targetSwell = (lVocSlowEnv > 0.015f && sustainRatio > 0.56f)
                    ? std::clamp((sustainRatio - 0.56f) / 0.30f, 0.0f, 1.0f) * centerDomGate
                    : 0.0f;
                lSustainGate += ((targetSwell > lSustainGate) ? gateAtkAlpha : gateRelAlpha) * (targetSwell - lSustainGate);

                // Smoothly glide within diatonic 3rds/4ths; snap cleanly across octave<->diatonic mode jumps (zero siren!).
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

                // Upper Backing Voice (Right: Diatonic +3/+4 st Soprano/Tenor or +12 st Angelic Falsetto).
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
                // Lighter diffusion for crisp natural Diatonic 3rds, lush diffusion for Octave shimmer!
                const float apCoeffU1 = 0.58f - 0.16f * lCurDiatonic;
                const float apCoeffU2 = 0.50f - 0.14f * lCurDiatonic;
                const float apU1 = apCoeffU1 * lgHiLp + lgApUp1;
                lgApUp1 = lgHiLp - apCoeffU1 * apU1;
                const float highChoir = -apCoeffU2 * apU1 + lgApUp2;
                lgApUp2 = apU1 + apCoeffU2 * highChoir;

                // Lower Backing Voice (Left: Diatonic -3/-4/-5 st Alto/Baritone or -12 st Warm Chest Hum).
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

                // Sidechain-Ducked Phrase-End Call-and-Response (195 ms Left / 255 ms Right chorused answer).
                lReplyLfoPh += replyLfoInc;
                if (lReplyLfoPh >= 1.0f) lReplyLfoPh -= 1.0f;
                const float rAng = kTwoPiF * lReplyLfoPh;
                const float replyRawL = readGhostFractionalDelay(gBuf, lGhostW, replyDelayL + replyModDepth * std::sin(rAng));
                const float replyRawR = readGhostFractionalDelay(gBuf, lGhostW, replyDelayR + replyModDepth * std::cos(rAng));
                const float pastAbs = 0.5f * (std::fabs(replyRawL) + std::fabs(replyRawR));
                lPastVocEnv += pastEnvAlpha * (pastAbs - lPastVocEnv);
                const float duckRatio = lVocFastEnv / std::max(lPastVocEnv, 0.008f);
                const float targetReply = (lPastVocEnv > 0.012f && duckRatio < 0.72f)
                    ? std::clamp((0.72f - duckRatio) / 0.42f, 0.0f, 1.0f) * centerDomGate
                    : 0.0f;
                lReplyGate += ((targetReply > lReplyGate) ? replyAtkAlpha : replyRelAlpha) * (targetReply - lReplyGate);

                // Wide stereo wings around untouched dead-center Lead!
                // Diatonic 3rds/4ths sit at tasteful studio backing balance (~-8..-9 dB under Lead).
                const float hiGain = 0.56f - 0.14f * lCurDiatonic;
                const float loGain = 0.52f - 0.12f * lCurDiatonic;
                const float swellL = (lowChoir * loGain + highChoir * 0.08f) * lSustainGate;
                const float swellR = (highChoir * hiGain + lowChoir * 0.08f) * lSustainGate;
                const float ansL = (replyRawL * 0.72f + lowChoir * 0.30f) * lReplyGate;
                const float ansR = (replyRawR * 0.72f + highChoir * 0.30f) * lReplyGate;

                ghostOutL = (swellL + ansL * 0.76f) * ghostMix * gain;
                ghostOutR = (swellR + ansR * 0.76f) * ghostMix * gain;
            }
            lGhostW = (lGhostW + 1) & kGhostMask;

            // 3b. "Ngồi giữa ban nhạc" (BAND_SURROUND): extract lead center vocal to stand motionless
            //     in Front-Center while 100% of stereo instruments & cymbals orbit 360° around your head!
            float bandVocOut = 0.0f;
            if (bandMix > 1e-4f) {
                const float vHold = lgvBpLp * (0.90f * bandMix);
                mainL -= vHold;
                mainR -= vHold;
                lBandVocLp += bandVocShelfAlpha * (lgvBpLp - lBandVocLp);
                const float crispVoc = lgvBpLp + (lgvBpLp - lBandVocLp) * 0.22f;
                bandVocOut = crispVoc * (0.92f * kInvSqrt2 * 1.08f) * bandMix * gain;
            }

            // 4. Primary 6-Direction Binaural Point-Source Path (obeys 1.0x outer cycle speed).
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

            // 5. Directional Early Reflections (switches to rich 6-tap wood studio control room in STUDIO_MONITORS!).
            erBufL[lErW] = pinL + bandVocOut * 0.25f;
            erBufR[lErW] = pinR + bandVocOut * 0.25f;
            float erOutL = 0.0f;
            float erOutR = 0.0f;
            if (erWet > 1e-4f) {
                float rawErL;
                float rawErR;
                if (studioMix > 0.35f) {
                    // 6-tap asymmetric studio desk/wall/ceiling reflections for genuine out-of-head distance!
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

            // 6. ABYSS VACUUM 195 Hz deep cavern suction HPF (100% untouched!).
            lAbyssHpLpL += abyssHpAlpha * (directL - lAbyssHpLpL);
            lAbyssHpLpR += abyssHpAlpha * (directR - lAbyssHpLpR);
            if (abyssMix > 1e-4f) {
                const float vac = 0.84f * abyssMix;
                directL -= lAbyssHpLpL * vac;
                directR -= lAbyssHpLpR * vac;
            }

            // 7. STUDIO MONITORS ("Loa phòng thu trước mặt"): true 0.27 ms head-shadowed Binaural Crossfeed
            //    applied to BOTH vocal & instruments to push the whole soundstage 1.8m out in front!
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

            // 8. Adaptive Freeverb: source-panned when intimate, blooming wide 360° in Abyss & Studio!
            float procL;
            float procR;
            if constexpr (RunFreeverb) {
                const float leadRevKeep = 1.0f - 0.72f * ghostMix;
                const float revFeedL = pinL * leadRevKeep + ghostOutL * 0.95f + bandVocOut * 0.18f;
                const float revFeedR = pinR * leadRevKeep + ghostOutR * 0.95f + bandVocOut * 0.18f;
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
        xtcWriteIdx = lXtcW;
        gvHpLp = flushDenormal(lgvHpLp);
        gvBpLp = flushDenormal(lgvBpLp);
        gVowelLp1 = flushDenormal(lgVowelLp1);
        gVowelLp2 = flushDenormal(lgVowelLp2);
        harmPhUp = lHarmPhUp;
        harmPhDn = lHarmPhDn;
        replyLfoPhase = lReplyLfoPh;
        curRatioUp = lCurRatioUp;
        curRatioDn = lCurRatioDn;
        curWinUp = lCurWinUp;
        curWinDn = lCurWinDn;
        curDiatonicMix = lCurDiatonic;
        gHiHpLp = flushDenormal(lgHiHpLp);
        gHiLp = flushDenormal(lgHiLp);
        gLoHpLp = flushDenormal(lgLoHpLp);
        gLoLp = flushDenormal(lgLoLp);
        gApUp1 = flushDenormal(lgApUp1);
        gApUp2 = flushDenormal(lgApUp2);
        gApDn1 = flushDenormal(lgApDn1);
        gApDn2 = flushDenormal(lgApDn2);
        vocFastEnv = flushDenormal(lVocFastEnv);
        vocSlowEnv = flushDenormal(lVocSlowEnv);
        pastVocEnv = flushDenormal(lPastVocEnv);
        percFastEnv = flushDenormal(lPercFastEnv);
        percSlowEnv = flushDenormal(lPercSlowEnv);
        percGate = flushDenormal(lPercGate);
        midDomEnv = flushDenormal(lMidDomEnv);
        sideDomEnv = flushDenormal(lSideDomEnv);
        sustainGate = flushDenormal(lSustainGate);
        replyGate = flushDenormal(lReplyGate);
        abyssHpLpL = flushDenormal(lAbyssHpLpL); abyssHpLpR = flushDenormal(lAbyssHpLpR);
        bandVocLp = flushDenormal(lBandVocLp);
        xtcLpL = flushDenormal(lXtcLpL); xtcLpR = flushDenormal(lXtcLpR);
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
