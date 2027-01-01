# shlex

> Compiler: Nimony 6.0.0 (commit `a02d1c5c4`, 2026-12-29). Usage and API: [README.md](README.md).

Port of the Rust `shlex` crate (comex/shlex) to Nimony: POSIX-shell word
splitting, quoting and joining, ported line-by-line from src/bytes.rs (the
crate's UTF-8 string layer is a thin wrapper over it; Nimony strings carry
the bytes directly). Tests port the crate's own vectors verbatim:
SPLIT_TEST_ITEMS (all 20 split cases incl. the unterminated-quote
failures), the 26-entry quote table from test_quote, test_lineno, and the
nul-byte failures from test_fallible, plus quote/join roundtrips.

Deviations from the Rust crate:
- The iterator is `shlexNext(sh; word: var string): bool` (false = input
  exhausted) instead of `impl Iterator`; a `Shlex` object holds the input,
  `lineNo` and `hadError` like the crate's.
- `split`'s `Option<Vec<String>>` becomes `shlexSplitChecked(s): (words,
  ok)`; the erroneous-input case still returns the words collected before
  the error (the crate returns `None`). `shlexSplit(s)` is the unchecked
  convenience form.
- `try_quote`'s `Cow` return becomes `tryQuote(word; quoted: var string):
  bool` — the borrowed case is just `quoted = word`. `try_join` becomes
  `tryJoin(words): (joined, ok)`, with `shlexJoin(words)` as the unwrap
  form. The `Quoter`/`allow_nul` configuration is not ported (only the
  default: nul bytes are rejected).
- The `bytes` module's `OsStr`-level API is not ported (strings only).

The crate's quoting-warning caveat applies unchanged: quoting does not
quote control characters portably; do not pipe quoted output to an
interactive shell.
