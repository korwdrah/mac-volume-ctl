#ifndef AV_GAIN_STATE_H
#define AV_GAIN_STATE_H

#ifdef __cplusplus
extern "C" {
#endif

/// Lock-free Float32 gain shared between a control thread and an audio
/// callback. All gain values are clamped to 0...1; non-finite values are
/// stored as silence.
typedef struct AVGainState AVGainState;

/// Creates a gain state holding `gain`. Returns NULL when allocation fails or
/// the atomic operations are not lock-free on this machine.
AVGainState *_Nullable AVGainStateCreate(float gain);

/// Stores `gain`. Called from the control thread only.
void AVGainStateStore(AVGainState *_Nonnull state, float gain);

/// Returns the current gain. Safe to call from the audio callback.
float AVGainStateLoad(const AVGainState *_Nonnull state);

/// Frees the state. Callers must make sure no audio callback still reads it.
void AVGainStateDestroy(AVGainState *_Nonnull state);

#ifdef __cplusplus
}
#endif

#endif /* AV_GAIN_STATE_H */
