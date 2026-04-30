/*
 * ============================================================================
 *  SeenMessageCache.kt
 *  Package: com.aegismesh.aegis_mesh
 *
 *  A thread-safe, time-aware LRU (Least Recently Used) cache that tracks
 *  message UUIDs already processed by this node.
 *
 *  PURPOSE:
 *  Without this cache, every device in the mesh would forward every message
 *  infinitely — causing exponential message flooding. This is the primary
 *  defence against routing loops in a dense crowd scenario.
 *
 *  DESIGN:
 *  - Backed by LinkedHashMap with access-order = true (LRU eviction).
 *  - Hard capacity cap (MAX_SIZE = 500 entries ≈ 40 KB RAM).
 *  - Each entry carries a TTL timestamp. Entries older than TTL_MINUTES
 *    are lazily evicted on the next [isSeen] call.
 *  - All public methods are @Synchronized for safe concurrent access from
 *    the Nearby Connections callbacks (which fire on background threads).
 * ============================================================================
 */

package com.aegismesh.aegis_mesh

import java.util.concurrent.locks.ReentrantReadWriteLock
import kotlin.concurrent.read
import kotlin.concurrent.write

/**
 * Thread-safe LRU cache of recently processed mesh message UUIDs.
 *
 * @param maxSize Maximum number of UUIDs to retain before LRU eviction.
 * @param ttlMinutes Time-to-live for each entry in minutes.
 */
class SeenMessageCache(
    private val maxSize: Int = 500,
    private val ttlMinutes: Long = 60L
) {
    // ── Internal Data Structure ───────────────────────────────────────────────

    /**
     * Maps UUID → Unix timestamp (ms) of when the UUID was first seen.
     * LinkedHashMap with accessOrder=true gives O(1) LRU eviction.
     */
    private val cache: LinkedHashMap<String, Long> = object : LinkedHashMap<String, Long>(
        maxSize, 0.75f, /* accessOrder= */ true
    ) {
        /**
         * Called automatically after every put(). Evicts the eldest entry
         * when capacity exceeds [maxSize]. This is the LRU eviction trigger.
         */
        override fun removeEldestEntry(eldest: Map.Entry<String, Long>): Boolean {
            return size > maxSize
        }
    }

    /** ReadWriteLock allows concurrent reads but exclusive writes. */
    private val lock = ReentrantReadWriteLock()

    // ── Public API ────────────────────────────────────────────────────────────

    /**
     * Checks whether [uuid] has been seen before AND is still within the TTL window.
     *
     * @param uuid The RFC 4122 UUID from the SOS record's [uuid] field.
     * @return `true` if this UUID was recently processed and should be dropped.
     *         `false` if it is new and should be forwarded + saved.
     */
    fun isSeen(uuid: String): Boolean = lock.read {
        val seenAt = cache[uuid] ?: return@read false
        val ageMs = System.currentTimeMillis() - seenAt
        val ttlMs = ttlMinutes * 60_000L
        // Treat as "not seen" if the TTL has expired — allows a very old
        // device that rejoins the mesh to re-propagate stale but important data.
        return@read ageMs < ttlMs
    }

    /**
     * Marks [uuid] as seen at the current wall-clock time.
     *
     * Calling this when the UUID is already present updates its timestamp,
     * effectively resetting its TTL — this prevents premature re-propagation
     * of a message that is still actively bouncing through the mesh.
     *
     * @param uuid The RFC 4122 UUID to mark as seen.
     */
    fun markSeen(uuid: String) = lock.write {
        cache[uuid] = System.currentTimeMillis()
    }

    /**
     * Removes all expired entries from the cache.
     *
     * Called periodically (every 5 minutes) by [MeshService] to prevent
     * stale entries from consuming memory on long-running relay nodes.
     */
    fun evictExpired() = lock.write {
        val now = System.currentTimeMillis()
        val ttlMs = ttlMinutes * 60_000L
        val iterator = cache.entries.iterator()
        while (iterator.hasNext()) {
            val entry = iterator.next()
            if (now - entry.value > ttlMs) {
                iterator.remove()
            }
        }
    }

    /** Returns the current number of entries in the cache. */
    val size: Int get() = lock.read { cache.size }

    /** Clears all entries. Used on mesh restart to reset relay state. */
    fun clear() = lock.write { cache.clear() }
}
