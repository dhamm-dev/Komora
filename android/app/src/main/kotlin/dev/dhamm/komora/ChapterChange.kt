package dev.dhamm.komora

/** Reports new chapters only when a previously observed chapter anchors the comparison. */
fun hasNewChapters(previous: List<String>?, current: List<String>): Boolean {
    if (previous.isNullOrEmpty() || current.isEmpty()) return false
    val previousIds = previous.toHashSet()
    return current.indexOfFirst { it in previousIds } > 0
}
