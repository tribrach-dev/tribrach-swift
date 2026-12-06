/// One catalogue entry.
struct Entry {
    var pinned: Bool
    var checksumMatched: Bool
}

/// Pinned to a release tag and checksum matched.
//tribrach:link CatalogTrust.trusted
func trusted(_ e: Entry) -> Bool {
    e.pinned && e.checksumMatched
}
