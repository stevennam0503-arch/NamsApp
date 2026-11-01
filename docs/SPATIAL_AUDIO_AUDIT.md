# Spatial Audio Audit

## Summary

This audit follows the constraints in the project prompt and is intentionally conservative: we only keep features that are verifiable from the public Flutter/SoLoud API surface and from the current code paths.

## A. 3D update support and actual stereo effect

- `flutter_soloud` 2.1.7 exposes `play3d`, `set3dSourcePosition`, `set3dSourceAttenuation`, and `setPan`/`setPanAbsolute`, but the public API used in this project does not provide a stable, universal `update3dAudio()` call for all supported backends. The public code path is therefore best treated as a stereo pan + source-position emulation layer, not as a true HRTF or multi-speaker spatial renderer.
- For stereo output, the audible result depends mainly on the per-channel gain created by pan and source attenuation. A pair of stereo voices running from the same feed can mimic spatial motion by adjusting left/right gain in Dart and then applying it through `setPanAbsolute` / `setPan`; the SoLoud 3D APIs are useful for source placement metadata, but they do not produce a true 360° phantom surround effect on the same device hardware.
- Conclusion: the project should use a controlled, high-quality stereo emulation strategy for 8D and keep the 3D engine only as a compatibility layer.

## B. Pan law and pan APIs

- The project currently uses `setPan(handle, sin(phase))` as a reasonable stereo balance approximation. This is a simple left/right gain modulator, not a true constant-power law.
- `setPanAbsolute(handle, gainL, gainR)` is the safest public API for manual channel gain because it lets us control the two channels directly. When used with normalized gains in `[0, 1]`, it avoids the hard-coded asymmetry of a raw `sin()` pan.
- Constant-power pan can be approximated with the standard formula `gL = cos((p + 1) * π / 4)`, `gR = sin((p + 1) * π / 4)`, with `p` clamped to `[-1, 1]` and normalized to keep the center stable. This gives a smoother perceived motion than a direct `sin()` or a linear pan law.
- `setPanAbsolute` is suitable for implementing a stereo-only 8D motion path in a way that is stable, low-noise, and easy to ramp.

## C. Filter topology and lifecycle

- SoLoud filter objects are source or voice scoped in practice, so they must be configured alongside each created sound source/voice; they are not a global mixer chain by default.
- The safe lifecycle is: initialize engine, create the source, then attach the voice filters, then `play()`/`play3d()`. If the engine deinitializes, filters are recreated as part of the source setup again.
- The project should not assume filters persist across `deinit`; they must be reattached during `_initializeEngine()` and whenever a new source/voice is created.
- Conclusion: keep the DSP stack source-local and recreating them after engine deinit.

## D. CPU estimate

- With disk-mode playback and a dual-voice crossfade path, the CPU cost remains moderate because the heavy work is the audio decode and a small number of biquad + reverb operations per voice.
- A single active low-pass + EQ + light reverb chain for two voices is acceptable on modern Android devices and should remain under a performance ceiling if the filter rates are capped and the update loop runs no faster than ~20–30 Hz.
- The main rule is: no per-tick object churn, no per-sample logic in Dart, and no expensive nested filter creation.

## E. audio_session 0.2.4 device detection

- `audio_session` exposes device metadata such as `id`, `address`, `productName`, and the device type. The exact list depends on the Android backend and OS version, but the key data points are enough to infer a profile: wired headset/headphone, USB headset, built-in speaker, A2DP Bluetooth, and cable/aux devices.
- The project should use the device metadata for suggestion only; it must not silently override the user's choice unless the auto mode is explicitly enabled.

## Final conclusion

- Use a stereo-emulation 8D path for Phase 1–3 with `setPanAbsolute` and a phase integrator in Dart.
- Treat the 3D engine as a compatibility layer, not the primary DSP mechanism.
- Keep filter settings source-local and recreating them after engine deinit.
- Use a careful output-profile system with device-aware suggestions, and keep the default behavior non-invasive until the user explicitly opts into auto mode.
