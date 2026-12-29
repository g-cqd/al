/// ProMotion VRR adaptive frame pacer & VSync deadline predictor (`al.std.ui.motion.frame_pacer`) —
/// primary type `FramePacer`.
///
/// Eliminates idle-resume spring spikes (emitting exact nominal `1 / targetHz` on the first frame
/// after Mach idle wake instead of a 50 ms jump), predicts phase-locked VSync presentation deadlines,
/// adapts refresh cadence across Apple ProMotion tiers (`120 -> 60 -> 30 Hz -> idle 0.0% CPU`), and
/// records rolling frame-time and dropped-frame telemetry with full NaN/Inf and clock-step immunity.
proven mod al.std.ui.motion.frame_pacer

use al.std.math.float_math

/// Target presentation cadence policy for `FramePacer`.
pub enum FrameCadence {
    /// No active animations (`0.0%` CPU idle wait).
    case idle
    /// Low-power `30 Hz` cadence.
    case lowPower
    /// Standard `60 Hz` cadence.
    case standard
    /// Native display maximum refresh rate (up to `120 Hz` ProMotion).
    case proMotion
    /// ProMotion VRR curve: ramps to `maxRefreshRateHz` during fast motion and steps down smoothly to idle.
    case adaptive
}

/// Deterministic ProMotion VRR frame pacer and presentation deadline predictor.
pub struct FramePacer {
    /// Hardware display maximum refresh rate in Hz (`24.0..240.0`).
    pub let maxRefreshRateHz: f32
    /// Active cadence policy (`FrameCadence`).
    pub var cadence: FrameCadence
    /// Currently targeted refresh rate in Hz (`0.0` while idle).
    pub var activeTargetHz: f32
    /// Timestamp (seconds) of the most recently started frame (`0.0` before first frame).
    pub var lastTimestamp: f64
    /// Predicted monotonic timestamp (seconds) of the next VSync presentation deadline.
    pub var nextDeadline: f64
    /// `true` when the previous wait was an idle sleep (suppresses idle-resume dt spikes).
    pub var wasIdle: bool
    /// Total frames paced since construction or `reset()`.
    pub var totalFrames: u64
    /// Count of live frames whose elapsed interval exceeded `1.5x` the target frame budget.
    pub var droppedFrames: u64
    /// Exponentially smoothed frame interval in milliseconds.
    pub var smoothedFrameMs: f32

    private static fun clampRefreshHz(_ hz: f32) -> f32 {
        FloatMath.clamp(FloatMath.sanitize(hz, fallback: 60.0), lower: 24.0, upper: 240.0)
    }

    private static fun sanitizeTime(_ seconds: f64) -> f64 {
        let finite: bool = (seconds == seconds) && seconds >= 0.0 && seconds < 1_000_000_000_000.0
        finite ? seconds : 0.0
    }

    private static fun cadenceHz(maxHz: f32, cadence: FrameCadence) -> f32 {
        switch cadence {
            case .idle { 0.0 }
            case .lowPower { FloatMath.min(maxHz, 30.0) }
            case .standard { FloatMath.min(maxHz, 60.0) }
            case .proMotion { maxHz }
            case .adaptive { maxHz }
        }
    }

    /// Creates a `FramePacer` calibrated to `maxRefreshRateHz` (`60.0` standard, `120.0` ProMotion).
    ///
    /// ```al
    /// var pacer: FramePacer = FramePacer(maxRefreshRateHz: 120.0, cadence: .proMotion)
    /// let dt1: f32 = pacer.beginFrame(now: 10.0, animating: true)
    /// let dt2: f32 = pacer.beginFrame(now: 10.008333, animating: true)
    /// FloatMath.abs(dt1 - (1.0 / 120.0)) < 0.001 && FloatMath.abs(dt2 - (1.0 / 120.0)) < 0.001
    /// ```
    pub init(maxRefreshRateHz: f32 = 120.0, cadence: FrameCadence = .adaptive) {
        let safeMax: f32 = FramePacer.clampRefreshHz(maxRefreshRateHz)
        let initHz: f32 = FramePacer.cadenceHz(maxHz: safeMax, cadence: cadence)
        Self(
            maxRefreshRateHz: safeMax,
            cadence: cadence,
            activeTargetHz: initHz,
            lastTimestamp: 0.0,
            nextDeadline: 0.0,
            wasIdle: true,
            totalFrames: 0,
            droppedFrames: 0,
            smoothedFrameMs: initHz > 0.0 ? (1000.0 / initHz) : 16.6667
        )
    }

    /// Apple ProMotion `120 Hz` preset (`8.333 ms` frame budget, adaptive VRR capable).
    pub static fun proMotion120(adaptive: bool = false) -> FramePacer {
        FramePacer(maxRefreshRateHz: 120.0, cadence: adaptive ? .adaptive : .proMotion)
    }

    /// Standard Apple `60 Hz` display preset (`16.667 ms` frame budget).
    pub static fun standard60() -> FramePacer {
        FramePacer(maxRefreshRateHz: 60.0, cadence: .standard)
    }

    /// Low-Power / battery-saving `30 Hz` display preset (`33.333 ms` frame budget).
    pub static fun lowPower30() -> FramePacer {
        FramePacer(maxRefreshRateHz: 60.0, cadence: .lowPower)
    }

    /// Resolves an Apple display pacer for accessibility / power policy (`lowPower` -> `30 Hz`,
    /// `proMotion` -> `120 Hz` adaptive VRR, else `60 Hz`), preserving `0.0%` idle CPU when quiescent.
    pub static fun resolvedForAccessibility(lowPower: bool, proMotion: bool) -> FramePacer {
        if lowPower { return FramePacer.lowPower30() }
        proMotion ? FramePacer.proMotion120(adaptive: true) : FramePacer.standard60()
    }

    /// Target frame budget in milliseconds (`0.0` while idle).
    pub fun targetFrameMs() -> f32 {
        self.activeTargetHz > 0.0 ? (1000.0 / self.activeTargetHz) : 0.0
    }

    /// Resets timing history and enters idle state cleanly (e.g. after window hide or sleep).
    pub mutating fun reset() {
        self.lastTimestamp = 0.0
        self.nextDeadline = 0.0
        self.wasIdle = true
        self.totalFrames = 0
        self.droppedFrames = 0
    }

    /// Marks the host event loop as entering idle Mach wait (`0.0%` CPU).
    pub mutating fun enterIdle() {
        self.wasIdle = true
        self.nextDeadline = 0.0
        if self.isAdaptive {
            self.activeTargetHz = 0.0
        }
    }

    private var isAdaptive: bool {
        switch self.cadence {
            case .adaptive { true }
            default { false }
        }
    }

    /// Updates the ProMotion VRR target refresh rate based on active animation peak velocity (pt/s).
    /// Steps `maxHz -> 60 Hz -> 30 Hz -> 0 Hz (idle)` when `cadence == .adaptive`.
    pub mutating fun updateAdaptiveCadence(animating: bool, peakVelocity: f32) {
        if !animating {
            self.enterIdle()
            return
        }
        if !self.isAdaptive {
            self.activeTargetHz = FramePacer.cadenceHz(maxHz: self.maxRefreshRateHz, cadence: self.cadence)
            return
        }
        let vel: f32 = FloatMath.abs(FloatMath.sanitize(peakVelocity, fallback: 0.0))
        if vel >= 120.0 {
            self.activeTargetHz = self.maxRefreshRateHz
        } else if vel >= 24.0 {
            self.activeTargetHz = FloatMath.min(self.maxRefreshRateHz, 60.0)
        } else {
            self.activeTargetHz = FloatMath.min(self.maxRefreshRateHz, 30.0)
        }
    }

    /// Nominal interval in seconds for the current target refresh rate (`0.25 s` while idle).
    pub fun targetInterval() -> f64 {
        if self.activeTargetHz <= 0.0 {
            return 0.25
        }
        1.0 / (self.activeTargetHz as f64)
    }

    /// Recommended event-wait timeout in seconds from monotonic timestamp `now` until `nextDeadline`.
    /// Returns `0.25 s` when `!animating` so the host thread sleeps at `0.0%` CPU.
    pub fun waitSeconds(now: f64, animating: bool) -> f64 {
        if !animating || self.activeTargetHz <= 0.0 {
            return 0.25
        }
        let interval: f64 = self.targetInterval()
        let t: f64 = FramePacer.sanitizeTime(now)
        if self.nextDeadline <= 0.0 || t <= 0.0 {
            return interval
        }
        let remaining: f64 = self.nextDeadline - t
        if remaining <= 0.0005 {
            return 0.0005
        }
        remaining < interval ? remaining : interval
    }

    private fun resolveEffectiveHz() -> f32 {
        if self.activeTargetHz > 0.0 {
            return self.activeTargetHz
        }
        let fallback: f32 = FramePacer.cadenceHz(maxHz: self.maxRefreshRateHz, cadence: self.cadence)
        fallback > 0.0 ? fallback : self.maxRefreshRateHz
    }

    private static fun computeNextDeadline(currentDeadline: f64, now: f64, nominal: f64, animating: bool) -> f64 {
        if !animating {
            return 0.0
        }
        let candidate: f64 = currentDeadline + nominal
        let phaseLocked: bool = currentDeadline > 0.0 && candidate > now && candidate <= now + nominal * 1.5
        phaseLocked ? candidate : (now + nominal)
    }

    /// Starts a new frame at monotonic timestamp `now` (seconds) and returns a sanitized, spike-free
    /// `deltaTime` (`f32` seconds) ready for `Spring`, `ShapeMorph`, `SymbolTransition`, and `ColorMorph`.
    pub mutating fun beginFrame(now: f64, animating: bool) -> f32 {
        let t: f64 = FramePacer.sanitizeTime(now)
        let nominal: f64 = 1.0 / (self.resolveEffectiveHz() as f64)
        let discontinuous: bool = self.wasIdle || self.lastTimestamp <= 0.0 || t < self.lastTimestamp
        let rawElapsed: f64 = discontinuous ? nominal : (t - self.lastTimestamp)
        let dt: f32 = FloatMath.clamp(rawElapsed as f32, lower: 0.001, upper: 0.05)

        if !discontinuous && rawElapsed > nominal * 1.5 {
            self.droppedFrames += 1
        }
        let frameMs: f32 = dt * 1000.0
        self.smoothedFrameMs = self.totalFrames == 0
        ? frameMs
        : (self.smoothedFrameMs * 0.85 + frameMs * 0.15)
        self.totalFrames += 1
        self.lastTimestamp = t
        self.wasIdle = !animating
        self.nextDeadline = FramePacer.computeNextDeadline(
            currentDeadline: self.nextDeadline, now: t, nominal: nominal, animating: animating
        )
        dt
    }

    /// Rolling smoothed frames-per-second derived from `smoothedFrameMs`.
    pub fun effectiveFPS() -> f32 {
        if self.smoothedFrameMs <= 0.001 {
            return 0.0
        }
        1000.0 / self.smoothedFrameMs
    }
}

suite "al.std.ui.motion.frame_pacer ProMotion VRR & idle-resume spike protection" {
    test "suppresses 10s idle-resume spike, adapts VRR cadence 120->60->30->idle & detects dropped frames" {
        var pacer = FramePacer(maxRefreshRateHz: 120.0, cadence: .adaptive)
        let firstDt: f32 = pacer.beginFrame(now: 1.0, animating: true)
        pacer.enterIdle()
        let wakeDt: f32 = pacer.beginFrame(now: 11.0, animating: true)
        let steadyDt: f32 = pacer.beginFrame(now: 11.008333, animating: true)
        let stallDt: f32 = pacer.beginFrame(now: 11.040, animating: true)

        pacer.updateAdaptiveCadence(animating: true, peakVelocity: 240.0)
        let hzFast: f32 = pacer.activeTargetHz
        pacer.updateAdaptiveCadence(animating: true, peakVelocity: 40.0)
        let hzMid: f32 = pacer.activeTargetHz
        pacer.updateAdaptiveCadence(animating: true, peakVelocity: 4.0)
        let hzSlow: f32 = pacer.activeTargetHz
        pacer.updateAdaptiveCadence(animating: false, peakVelocity: 0.0)
        let idleWait: f64 = pacer.waitSeconds(now: 11.05, animating: false)

        let nanVal: f64 = (0.0 as f64) / (0.0 as f64)
        let safeNanDt: f32 = pacer.beginFrame(now: nanVal, animating: true)

        expect(FloatMath.abs(firstDt - (1.0 / 120.0)) < 0.001)
        expect(FloatMath.abs(wakeDt - (1.0 / 120.0)) < 0.001)
        expect(FloatMath.abs(steadyDt - (1.0 / 120.0)) < 0.001)
        expect(stallDt > 0.025)
        expect(pacer.droppedFrames == 1)
        expect(FloatMath.isApproximatelyEqual(hzFast, 120.0, tolerance: 0.1))
        expect(FloatMath.isApproximatelyEqual(hzMid, 60.0, tolerance: 0.1))
        expect(FloatMath.isApproximatelyEqual(hzSlow, 30.0, tolerance: 0.1))
        expect(idleWait >= 0.24)
        expect(safeNanDt > 0.0)
        expect(safeNanDt <= 0.05)
    }
}
