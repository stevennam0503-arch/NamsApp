# Native Binaural Design (out of scope for this release)

## Overview

The current project is a stereo-only 8D path with carefully controlled gain and filter motion. Binaural native rendering is a future stage, but it would require a different output pipeline than the existing SoLoud source model.

## A. Native binaural renderer

A native binaural renderer would render the final stereo mix by convolving the source with a compact HRTF model (ITD/ILD + directional filtering + early reflection shaping) in C++ or Kotlin. This is the only way to get a realistic directional cue over headphones because it uses the listener's head geometry instead of a simple pan curve.

### Pros

- More realistic headphone spatialization.
- Better separation and depth at higher frequencies.
- Independent control over direction, elevation, and width.

### Risks

- Requires native code and more complex build maintenance.
- More CPU and memory cost in the decoder/render pipeline.
- Must be tuned carefully to avoid fatigue or unnatural placement.

### Integration path

1. Keep the Dart domain logic as the input model.
2. Extract a mono or stereo render buffer from SoLoud.
3. Convert the buffer to a native audio pipeline (Oboe/C++ or Kotlin JNI path).
4. Apply HRTF + limiter + final mix.

### When it is worth it

Use this only when the project is ready to support a native DSP pipeline and the platform is clearly headphone-first.

## B. Multi-channel 5.1 / quad output

Multi-channel output is not a simple SoLoud swap-in. In practice, the app would need to detect whether the receiver supports multi-channel output and route the mix through a render path that can create and maintain a quad or 5.1 bus.

### Approach

- Use VBAP (Vector Base Amplitude Panning) or a simpler channel-mapping approach for a 4-channel or 5.1 output bus.
- Only enable this path when the device/receiver advertises multi-channel support.
- Prefer Android `Spatializer` or a platform route when available, but treat it as optional and device-specific.

### Risks

- Hidden device compatibility differences.
- Increased complexity in routing and output selection.
- Limited value on standard mobile speakers or Bluetooth devices; many outputs still collapse to stereo.

### Integration path

1. Create a profile-aware output selection layer.
2. Detect the device capability and output format.
3. Only enable a multi-channel route if device support is confirmed.
4. Keep stereo as the default fallback.

## Recommendation

For this release, prefer the proven stereo-only path over native HRTF or 5.1 rendering. Any true binaural or multi-channel work should be treated as a dedicated Phase 6 effort with separate native code, testing, and a clear device-support gate.
