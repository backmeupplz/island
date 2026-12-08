package org.purplenoodlesoop.island.island_tunnel

// The transition function of the plugin's one WireGuard sampler (clock 1 of
// docs/reactive.md), case for case the core's Island.Core.Sampler, in
// milliseconds. It reads nothing itself: the plugin hands it each reading and
// publishes what it returns.
object Sampler {
    const val SILENT_AFTER = 180_000L

    data class Peer(val key: String, val handshake: Long, val endpoint: String? = null)

    data class Seen(val endpoint: String?, val handshake: Long, val since: Long, val alive: Boolean, val silent: Boolean)

    sealed interface Transition {
        val key: String

        data class Moved(override val key: String, val endpoint: String) : Transition

        data class Handshook(override val key: String, val handshake: Long) : Transition

        data class Alive(override val key: String) : Transition

        data class Silent(override val key: String) : Transition

        // WireGuard forgot the peer, or the peer's endpoint: whatever was known of where it is no longer holds.
        data class Forgotten(override val key: String) : Transition
    }

    fun aliveAt(now: Long, handshake: Long) = handshake > 0 && now - handshake < SILENT_AFTER

    fun sample(now: Long, peers: List<Peer>, before: Map<String, Seen>): Pair<Map<String, Seen>, List<Transition>> {
        val transitions = mutableListOf<Transition>()
        val after = LinkedHashMap<String, Seen>()
        peers.forEach { peer ->
            val previous = before[peer.key]
            val alive = aliveAt(now, peer.handshake)
            val since =
                when {
                    alive -> 0L
                    previous != null && peer.handshake >= previous.handshake -> previous.since
                    else -> now
                }
            val next = Seen(peer.endpoint, peer.handshake, since, alive, !alive && now - maxOf(since, peer.handshake) >= SILENT_AFTER)
            after[peer.key] = next
            if (next.endpoint != null && (previous == null || previous.endpoint != next.endpoint)) transitions += Transition.Moved(peer.key, next.endpoint)
            if (next.handshake > 0 && previous?.handshake != next.handshake) transitions += Transition.Handshook(peer.key, next.handshake)
            if (next.alive && previous?.alive != true) transitions += Transition.Alive(peer.key)
            if (next.silent && previous?.silent != true) transitions += Transition.Silent(peer.key)
            if (next.endpoint == null && previous?.endpoint != null) transitions += Transition.Forgotten(peer.key)
        }
        before.keys.filter { it !in after }.sorted().forEach { transitions += Transition.Forgotten(it) }
        return after to transitions
    }
}
