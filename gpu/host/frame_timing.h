// SPDX-License-Identifier: GPL-3.0-or-later

// Optional statistics for intervals between GPU frames accepted by the Android display link.
// This measures host-to-app frame arrival cadence, not Vulkan execution or physical presentation.
#ifndef IDROID_FRAME_TIMING_H
#define IDROID_FRAME_TIMING_H

#include <stdint.h>

typedef struct IdroidFrameTiming {
  int enabled;
  int64_t last_ns;
  uint64_t count;
  double mean_ns;
  double m2_ns;
  int64_t max_ns;
} IdroidFrameTiming;

typedef struct IdroidFrameTimingSample {
  uint64_t count;
  int64_t mean_ns;
  int64_t deviation_ns;
  int64_t max_ns;
} IdroidFrameTimingSample;

static inline void idroid_frame_timing_enable(IdroidFrameTiming* timing, int enabled) {
  timing->enabled = enabled;
  timing->last_ns = 0;
  timing->count = 0;
  timing->mean_ns = 0;
  timing->m2_ns = 0;
  timing->max_ns = 0;
}

static inline void idroid_frame_timing_record(IdroidFrameTiming* timing, int64_t now_ns) {
  if (!timing->enabled || now_ns <= 0) return;
  if (timing->last_ns > 0 && now_ns > timing->last_ns) {
    const double interval = (double)(now_ns - timing->last_ns);
    ++timing->count;
    const double delta = interval - timing->mean_ns;
    timing->mean_ns += delta / (double)timing->count;
    timing->m2_ns += delta * (interval - timing->mean_ns);
    if (interval > (double)timing->max_ns) timing->max_ns = (int64_t)interval;
  }
  timing->last_ns = now_ns;
}

static inline IdroidFrameTimingSample idroid_frame_timing_take(IdroidFrameTiming* timing) {
  IdroidFrameTimingSample sample = {0, 0, 0, 0};
  sample.count = timing->count;
  if (timing->count) {
    sample.mean_ns = (int64_t)(timing->mean_ns + 0.5);
    sample.max_ns = timing->max_ns;
  }
  if (timing->count > 1) {
    double variance = timing->m2_ns / (double)timing->count;
    if (variance < 0) variance = 0;
    // Newton iteration avoids requiring libm in the host-side test or JNI library.
    double root = variance > 1 ? variance : 1;
    for (int i = 0; i < 32; ++i) root = (root + variance / root) * 0.5;
    sample.deviation_ns = (int64_t)(root + 0.5);
  }
  timing->count = 0;
  timing->mean_ns = 0;
  timing->m2_ns = 0;
  timing->max_ns = 0;
  return sample;
}

#endif
