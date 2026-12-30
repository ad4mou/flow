import Foundation

/// Decides what Flow's queue should do when Music reports a new state.
///
/// Music only knows about the one song Flow started. When it ends, or when
/// you press Next on a headset, Music's Autoplay (∞) can start a suggested
/// song. That must not end Flow's queue; picking a song in Music yourself must.
enum QueueGuard {
    enum Decision: Equatable {
        /// Nothing to do.
        case keep
        /// Play the next queued song.
        case advance
        /// The user chose something else in Music: forget the queue.
        case abandon
    }

    /// How long a requested song may take to start (it's often streamed).
    static let startTimeout: TimeInterval = 15

    /// - Parameters:
    ///   - currentID: the song the queue is on.
    ///   - waitingFor: seconds since `currentID` was requested, nil once it has started.
    ///   - isInLibrary: whether the song now playing is in the user's library.
    ///   - isMusicFrontmost: whether the user is in Music.app right now.
    static func decide(previous: PlayerState, now: PlayerState, currentID: String?,
                       waitingFor: TimeInterval?, isInLibrary: Bool, isMusicFrontmost: Bool) -> Decision {
        if now.status != .stopped, now.trackID == currentID { return .keep }
        // Until the requested song starts, Music still reports the old one.
        if let waitingFor { return waitingFor < startTimeout ? .keep : .advance }

        let wasOurs = previous.trackID == currentID && previous.isPlaying
        switch now.status {
        case .stopped: return wasOurs ? .advance : .keep
        case .paused: return .keep
        case .playing: break
        }

        // Another song is playing. Did it start when ours was due to end?
        if wasOurs, previous.duration > 0 {
            let ourEnd = previous.positionDate.addingTimeInterval(previous.duration - previous.position)
            let itsStart = now.positionDate.addingTimeInterval(-now.position)
            if (-3...10).contains(itsStart.timeIntervalSince(ourEnd)) { return .advance }
        }
        // Mid-song: a suggestion (e.g. Next on a headset) unless the user is in Music.
        return isInLibrary || isMusicFrontmost ? .abandon : .advance
    }
}
