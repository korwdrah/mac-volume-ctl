#include "GainState.h"

#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

struct AVGainState {
    _Atomic uint32_t bits;
};

static uint32_t bitsFromFloat(float value) {
    uint32_t bits;
    memcpy(&bits, &value, sizeof bits);
    return bits;
}

static float floatFromBits(uint32_t bits) {
    float value;
    memcpy(&value, &bits, sizeof value);
    return value;
}

// Mirrors GainProcessor.effectiveGain: 0...1, non-finite values become silence.
static float clampedGain(float gain) {
    if (!isfinite(gain) || gain < 0.0f) {
        return 0.0f;
    }
    return gain > 1.0f ? 1.0f : gain;
}

AVGainState *_Nullable AVGainStateCreate(float gain) {
    struct AVGainState *state = malloc(sizeof *state);
    if (state == NULL) {
        return NULL;
    }
    if (!atomic_is_lock_free(&state->bits)) {
        free(state);
        return NULL;
    }
    atomic_init(&state->bits, bitsFromFloat(clampedGain(gain)));
    return state;
}

void AVGainStateStore(AVGainState *_Nonnull state, float gain) {
    atomic_store(&state->bits, bitsFromFloat(clampedGain(gain)));
}

float AVGainStateLoad(const AVGainState *_Nonnull state) {
    return floatFromBits(atomic_load(&state->bits));
}

void AVGainStateDestroy(AVGainState *_Nonnull state) {
    free(state);
}
