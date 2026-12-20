// SPDX-License-Identifier: GPL-3.0-or-later

package dev.idroid.panel;

import java.util.Locale;

/** Labels and formats the optional display-link frame-arrival measurement. */
final class FrameTimingFormat {
    static String format(long intervals, long meanNanos, long deviationNanos, long maxNanos) {
        if (intervals < 2) return "GPU arrival timing: warming up";
        return String.format(Locale.US, "GPU arrival Δ %.2f ms avg, σ %.2f ms, max %.2f ms (%d intervals)",
                meanNanos / 1_000_000.0, deviationNanos / 1_000_000.0,
                maxNanos / 1_000_000.0, intervals);
    }

    private FrameTimingFormat() {}
}
