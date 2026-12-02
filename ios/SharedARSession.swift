import ARKit
import AVFoundation

/// Singleton registry so LiDARCameraView and LiDARSessionModule can share
/// one ARSession instead of fighting over the camera hardware.
final class SharedARSession {
    static let shared = SharedARSession()
    private init() {}

    /// The ARSession owned by LiDARCameraView (set when the view mounts, cleared on deinit).
    weak var viewSession: ARSession?
}

/// Audio-session handling for LiDAR capture.
///
/// ARKit/AVCaptureSession will, by default, activate a non-mixing audio
/// session when capture starts — which interrupts whatever the user is
/// already playing (e.g. an audiobook). We only need depth/point-cloud data,
/// never the microphone, so we proactively put the app's audio session into a
/// mixing-friendly category *before* `session.run(...)` so other apps' audio
/// keeps playing.
///
/// `.ambient` is non-recording (never activates the mic), is silenced by the
/// ring/silent switch, and mixes with other apps by definition — exactly what
/// we want for a silent scanning preview.
enum LiDARAudioSession {

    /// Configure the shared audio session so LiDAR capture does not interrupt
    /// other apps' background audio. Safe to call repeatedly; failures are
    /// logged but never thrown so they can't break capture.
    static func configureForNonInterruptingCapture() {
        let session = AVAudioSession.sharedInstance()
        do {
            // `.ambient` already implies mixing, but pass `.mixWithOthers`
            // explicitly so intent is obvious and future category changes here
            // stay non-interrupting.
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            // Non-fatal: if this fails the worst case is the previous
            // (default/interrupting) behavior — capture itself still works.
            NSLog("[LiDAR] Failed to configure non-interrupting audio session: \(error)")
        }
    }
}
