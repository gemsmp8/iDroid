// SPDX-License-Identifier: GPL-3.0-or-later

package dev.idroid.panel;

public final class FrameTimingFormatTest {
    public static void main(String[] args) {
        String warming = FrameTimingFormat.format(1, 0, 0, 0);
        if (!"GPU arrival timing: warming up".equals(warming))
            throw new AssertionError("one interval must be warming up: " + warming);
        String measured = FrameTimingFormat.format(120, 16666667, 2500000, 25000000);
        if (!"GPU arrival Δ 16.67 ms avg, σ 2.50 ms, max 25.00 ms (120 intervals)".equals(measured))
            throw new AssertionError("unexpected frame timing label: " + measured);
        System.out.println("GPU frame-arrival timing formatting passed");
    }

    private FrameTimingFormatTest() {}
}
