import Foundation

/// Static per-event sampling overrides for V1.
///
/// Events not listed here default to `1.0` (always sampled). High-volume
/// events get a lower rate to keep transport cost predictable.
///
/// > **Phase 2:** the static table is replaced by a remote-config-driven
/// > sampler. The composition root swaps `StaticAnalyticsSampler` for a
/// > `RemoteConfigAnalyticsSampler` and nothing else changes.
nonisolated enum AnalyticsSamplingTable {
    static let overrides: [String: Double] = [
        "feed_item_exposure": 0.5,
        "ai_edit_preview_frame_received": 0.3
    ]
}
