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
    if (ax <= 0.95f) return x;
    const float excess = ax - 0.95f;
    const float limited = 0.95f + 0.05f * (excess / (0.05f + excess));
    return (x >= 0.0f) ? limited : -limited;
}

inline int16_t floatToPcm16(float x) noexcept {
    const float scaled = x * 32767.0f;
    const int v = static_cast<int>(scaled >= 0.0f ? (scaled + 0.5f) : (scaled - 0.5f));
    if (v > 32767) return 32767;
    if (v < -32768) return -32768;
    return static_cast<int16_t>(v);
}

struct SpatialDspCore {
    int configuredRate = 0;

    // Flat contiguous delay memory for superior L1 cache locality.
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

    // Biquad Direct Form II Transposed state.
    float z1L = 0.0f;
    float z2L = 0.0f;
    float z1R = 0.0f;
    float z2R = 0.0f;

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
        configuredRate = sampleRate;
        clear();
    }

    void clear() noexcept {
        z1L = 0.0f;
        z2L = 0.0f;
        z1R = 0.0f;
        z2R = 0.0f;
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

    template <bool IsFloat, bool IsMono, bool RunFreeverb>
    void processLoop(
        const uint8_t* __restrict inPtr,
        uint8_t* __restrict outPtr,
        int frames,
        float b0, float b1, float b2, float a1, float a2,
        float startBlend, float blendStep,
        float startPanL, float panLStep,
        float startPanR, float panRStep,
        float startGain, float gainStep,
        float startBqWet, float bqWetStep,
        float startRvWet, float rvWetStep,
        float feedback, float damp1, float damp2,
        float wet1, float wet2
    ) noexcept {
        float lz1L = z1L;
        float lz2L = z2L;
        float lz1R = z1R;
        float lz2R = z2R;

        float blend = startBlend;
        float pL = startPanL;
        float pR = startPanR;
        float gain = startGain;
        float bqWet = startBqWet;
        float rvWet = startRvWet;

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

            // 1. Pan + headroom / distance gain.
            const float xL = inL * pL * gain;
            const float xR = inR * pR * gain;

            // 2. Biquad Low-Pass (Direct Form II Transposed) + biquadWet mix.
            const float yL = b0 * xL + lz1L;
            lz1L = b1 * xL - a1 * yL + lz2L;
            lz2L = b2 * xL - a2 * yL;

            const float yR = b0 * xR + lz1R;
            lz1R = b1 * xR - a1 * yR + lz2R;
            lz2R = b2 * xR - a2 * yR;

            const float afterBqL = xL + (yL - xL) * bqWet;
            const float afterBqR = xR + (yR - xR) * bqWet;

            // 3. Jezar's Freeverb (8 parallel LP-comb + 4 series allpass per channel).
            float procL;
            float procR;
            if constexpr (RunFreeverb) {
                const float revIn = (afterBqL + afterBqR) * kFixedGain;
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

                procL = afterBqL + (revOutL - afterBqL) * rvWet;
                procR = afterBqR + (revOutR - afterBqR) * rvWet;
            } else {
                procL = afterBqL;
                procR = afterBqR;
            }

            // 4. Master dry/wet blend + transparent soft limiter.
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
            bqWet += bqWetStep;
            rvWet += rvWetStep;
        }

        z1L = flushDenormal(lz1L);
        z2L = flushDenormal(lz2L);
        z1R = flushDenormal(lz1R);
        z2R = flushDenormal(lz2R);
        if constexpr (RunFreeverb) {
            for (int c = 0; c < kNumCombs; ++c) {
                combStoreL[c] = flushDenormal(combStoreL[c]);
                combStoreR[c] = flushDenormal(combStoreR[c]);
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
    jfloat b0,
    jfloat b1,
    jfloat b2,
    jfloat a1,
    jfloat a2,
    jfloat startBlend,
    jfloat blendStep,
    jfloat startPanL,
    jfloat panLStep,
    jfloat startPanR,
    jfloat panRStep,
    jfloat startGain,
    jfloat gainStep,
    jfloat startBqWet,
    jfloat bqWetStep,
    jfloat startRvWet,
    jfloat rvWetStep,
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

    if (isFloatPcm) {
        if (isMono) {
            if (runFreeverb) {
                core->processLoop<true, true, true>(
                    inPtr, outPtr, frames, b0, b1, b2, a1, a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBqWet, bqWetStep, startRvWet, rvWetStep,
                    feedback, damp1, damp2, wet1, wet2);
            } else {
                core->processLoop<true, true, false>(
                    inPtr, outPtr, frames, b0, b1, b2, a1, a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBqWet, bqWetStep, startRvWet, rvWetStep,
                    feedback, damp1, damp2, wet1, wet2);
            }
        } else {
            if (runFreeverb) {
                core->processLoop<true, false, true>(
                    inPtr, outPtr, frames, b0, b1, b2, a1, a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBqWet, bqWetStep, startRvWet, rvWetStep,
                    feedback, damp1, damp2, wet1, wet2);
            } else {
                core->processLoop<true, false, false>(
                    inPtr, outPtr, frames, b0, b1, b2, a1, a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBqWet, bqWetStep, startRvWet, rvWetStep,
                    feedback, damp1, damp2, wet1, wet2);
            }
        }
    } else {
        if (isMono) {
            if (runFreeverb) {
                core->processLoop<false, true, true>(
                    inPtr, outPtr, frames, b0, b1, b2, a1, a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBqWet, bqWetStep, startRvWet, rvWetStep,
                    feedback, damp1, damp2, wet1, wet2);
            } else {
                core->processLoop<false, true, false>(
                    inPtr, outPtr, frames, b0, b1, b2, a1, a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBqWet, bqWetStep, startRvWet, rvWetStep,
                    feedback, damp1, damp2, wet1, wet2);
            }
        } else {
            if (runFreeverb) {
                core->processLoop<false, false, true>(
                    inPtr, outPtr, frames, b0, b1, b2, a1, a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBqWet, bqWetStep, startRvWet, rvWetStep,
                    feedback, damp1, damp2, wet1, wet2);
            } else {
                core->processLoop<false, false, false>(
                    inPtr, outPtr, frames, b0, b1, b2, a1, a2,
                    startBlend, blendStep, startPanL, panLStep, startPanR, panRStep,
                    startGain, gainStep, startBqWet, bqWetStep, startRvWet, rvWetStep,
                    feedback, damp1, damp2, wet1, wet2);
            }
        }
    }
}

}  // extern "C"
