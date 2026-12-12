import Foundation

/// Read-time overlay for stored peers. The database keeps what the server sent; these closures decide what
/// readers and views see on top of it, so a server refresh can never wipe the overlaid values and removing
/// the overlay restores the real ones at once.
public enum PostboxDisplayOverlay {
    nonisolated(unsafe) public static var peer: ((Peer) -> Peer)?
    nonisolated(unsafe) public static var cachedPeerData: ((PeerId, CachedPeerData) -> CachedPeerData)?
}
