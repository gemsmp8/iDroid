// SPDX-License-Identifier: GPL-3.0-or-later

#include <cmath>
#include <cstdio>

#include "../../gpu/host/frame_timing.h"

static int failures;
static void check(bool ok, const char* message) {
  std::printf("%s %s\n", ok ? "ok" : "FAIL", message);
  if (!ok) ++failures;
}

int main() {
  IdroidFrameTiming timing{};
  idroid_frame_timing_record(&timing, 10);
  check(timing.count == 0, "disabled timing takes no samples");

  idroid_frame_timing_enable(&timing, 1);
  idroid_frame_timing_record(&timing, 1000000000LL);
  idroid_frame_timing_record(&timing, 1010000000LL);
  idroid_frame_timing_record(&timing, 1030000000LL);
  IdroidFrameTimingSample sample = idroid_frame_timing_take(&timing);
  check(sample.count == 2, "reports the number of complete intervals");
  check(sample.mean_ns == 15000000LL, "reports arithmetic mean interval");
  check(sample.deviation_ns == 5000000LL, "reports population interval deviation");
  check(sample.max_ns == 20000000LL, "reports the longest interval");

  sample = idroid_frame_timing_take(&timing);
  check(sample.count == 0 && sample.mean_ns == 0, "taking a sample clears the measurement window");
  idroid_frame_timing_record(&timing, 1040000000LL);
  sample = idroid_frame_timing_take(&timing);
  check(sample.count == 1 && sample.mean_ns == 10000000LL,
        "keeps the previous frame timestamp across sample windows");

  idroid_frame_timing_enable(&timing, 0);
  idroid_frame_timing_record(&timing, 1050000000LL);
  check(timing.count == 0, "disabling timing drops future samples");
  return failures ? 1 : 0;
}
