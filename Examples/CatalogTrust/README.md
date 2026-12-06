# Catalog trust: one rule, every path

Two plain Swift files (no package) for `tribrach-swift calls`.
`Catalog.entries()` returns every entry before trust is decided, so it is
marked `//tribrach:guard CatalogTrust.trusted`; `trusted(_:)` applies the
rule and is linked to it. `downloadable()` reaches `trusted`, and
`count()` is exempt because counting reveals nothing an entry holds.

```sh
swift run tribrach-swift calls --check Examples/CatalogTrust
```

CI runs it, then removes `trusted` from `downloadable()` in a copy and
expects exit 1 with TRS0501: the shape of a second route that forgot the
shared check.
