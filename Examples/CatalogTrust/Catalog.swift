struct Catalog {
    private var all: [Entry]

    init(_ entries: [Entry]) {
        all = entries
    }

    /// Every entry, trusted or not.
    //tribrach:guard CatalogTrust.trusted
    func entries() -> [Entry] { all }

    /// The entries a client may download.
    func downloadable() -> [Entry] {
        entries().filter { trusted($0) }
    }

    /// Counting reveals nothing an entry holds.
    //tribrach:exempt CatalogTrust.trusted
    func count() -> Int { self.entries().count }
}

func search(_ c: Catalog) -> [Entry] {
    c.downloadable()
}
