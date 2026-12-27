// LoomSystem/Speaker.swift
// Plays samples.

private import CLoomSystem

/// Plays what is written into it, and says exactly what is heard when.
///
/// Samples wait in memory that is shared with the system's thread for sound, and nobody ever waits for anybody. One task may write at a time;
/// everything else can be used from anywhere.
public final class Speaker: Sendable {
    private let id: Int
    public let rate: Double, channels: Int

    /// `nil` if there is nothing that could play it.
    /// - Parameters:
    ///   - channels: 1 or 2.
    ///   - seconds: How much can wait.
    public init?(rate: Double, channels: Int, seconds: Double = 0.5) {
        id = sys_sound_open(rate, Int32(channels), seconds)
        if id == 0 { return nil }
        self.rate = rate; self.channels = channels
    }
    deinit { sys_sound_close(id) }

    /// Begins, or goes on. Returns whether that is possible.
    @discardableResult public func play() -> Bool { sys_sound_turn(id, true) }
    /// Gets quiet within a hundredth of a second. What waits stays.
    public func pause() { _ = sys_sound_turn(id, false) }
    /// Lets the thread for sound sleep, once it is quiet.
    public func rest() { sys_sound_rest(id) }
    /// Forgets all that waits, and rests.
    public func clear() { sys_sound_drop(id) }
    public func setVolume(_ v: Float) { sys_sound_set_volume(id, min(max(v, 0), 1)) }

    /// How many samples of each channel have room now.
    public var room: Int { sys_sound_room(id) }
    /// How many of each channel were written since the beginning.
    public var written: Int { sys_sound_written(id) }
    /// Writes samples, those of all channels next to each other. Returns how many of each there was room for.
    public func write(_ samples: Span<Float>) -> Int { sys_sound_write(id, samples) }
    /// Which sample is heard at which time, as ``Clock/uptime`` counts it. `nil` until something is heard after it was cleared.
    public var heard: (sample: Double, uptime: Double)? { let m = sys_sound_heard(id); return m.uptime < 0 ? nil : (m.sample, m.uptime) }
}
