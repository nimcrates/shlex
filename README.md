# shlex — POSIX shell word splitting for Nimony

![CI](https://github.com/NimCrates/shlex/actions/workflows/ci.yml/badge.svg)

A **Nimony** port of the Rust [`shlex`](https://crates.io/crates/shlex) crate. Built for **Nimony 6.0.0**
(commit `a02d1c5c4`, 2026-12-29). See [status.md](status.md) for what is ported and how it differs.

## Installation

```sh
nimble install https://github.com/NimCrates/shlex
# or, inside an Atlas workspace
atlas use https://github.com/NimCrates/shlex
```

Then add the package to Nimony's search path: `nimony c -p:"$(nimble path shlex)" app.nim`
(repeat `-p:` for each dependency).

## Dependencies

None.

## Development

```sh
nimble typecheck   # nimony check
nimble test        # test suite
nimble doctest     # run the examples below
nimble docs        # HTML docs in docs/
```

A port of the Rust `shlex` crate: split a command line into words the way
`sh -c` would, quote a word so the shell reads it back verbatim, and join
words into a command line.

## Import

Each example imports what it needs — typically `std/[syncio, assertions]`
plus `import shlex`. Every ```nim block below is a complete, runnable
program.

## API

| Symbol | Kind | Description |
|---|---|---|
| `shlexSplit(s: string): seq[string]` | proc | Split like a POSIX shell |
| `shlexSplitChecked(s)` | proc | `(words, ok)`; `ok=false` = unterminated quote/escape |
| `newShlex(s): Shlex` | proc | Iterator object (`lineNo`, `hadError`) |
| `shlexNext(sh; word: var string): bool` | proc | Pull the next word (false = end) |
| `tryQuote(word; quoted: var string): bool` | proc | Quote one word (false: nul byte) |
| `tryJoin(words): (joined, ok)` | proc | Join words, quoting as needed |
| `shlexJoin(words): string` | proc | The unchecked join |

## Example 1 — splitting

```nim
import std/[syncio, assertions]
import shlex

assert shlexSplit("foo baz") == @["foo", "baz"]
assert shlexSplit("   foo \nbar") == @["foo", "bar"]
# quotes are removed; backslash escapes work:
assert shlexSplit("foo \"bar\"baz") == @["foo", "barbaz"]
assert shlexSplit("foo\"bar\"baz") == @["foobarbaz"]
assert shlexSplit("'baz\\$b'") == @["baz\\$b"]
# '#' starts a comment only at a word boundary:
assert shlexSplit("foo #bar\nbaz") == @["foo", "baz"]
assert shlexSplit("foo#bar") == @["foo#bar"]

# Erroneous input is reported by the checked form:
var r = shlexSplitChecked("'unterminated")
assert not r.ok
var r2 = shlexSplitChecked("\\")
assert not r2.ok
echo "split example OK"
```

## Example 2 — quoting words

```nim
import std/[syncio, assertions]
import shlex

var q = ""
assert tryQuote("foobar", q) and q == "foobar"    # safe: no quoting
assert tryQuote("foo bar", q) and q == "'foo bar'"
assert tryQuote("\"", q) and q == "'\"'"
assert tryQuote("'foo bar'", q) and q == "\"'foo bar'\""
assert tryQuote("hello ^ world", q) and q == "'hello ''^ world'"

# nul bytes cannot be quoted for any shell:
assert not tryQuote("\0", q)

# Every quoted word splits back to exactly itself:
assert tryQuote("a b", q)
assert shlexSplit(q) == @["a b"]
echo "quote example OK"
```

## Example 3 — joining words into a command line

```nim
import std/[syncio, assertions]
import shlex

# join(words) quotes where necessary and space-separates:
assert shlexJoin(@["foo", "bar"]) == "foo bar"
assert shlexJoin(@["a b", "c"]) == "'a b' c"
assert shlexJoin(@[""]) == "''"

# and round-trips back through shlexSplit:
let words = @["echo", "two words", "it's"]
let line = shlexJoin(words)
assert shlexSplit(line) == words

# the fallible form refuses nul bytes:
var r = tryJoin(@["\0"])
assert not r.ok
echo "join example OK"
```

## Notes

- Quoting does not quote control characters portably — do not pipe
  `shlexJoin` output to an interactive shell (the crate's
  quoting-warning).
- The `Quoter`/`allow_nul` configuration and the `bytes`/`OsStr` API are
  not ported; see [status.md](status.md).

## Credits and license

Ported from [`shlex`](https://crates.io/crates/shlex); credit for the design belongs to its authors. The Nim port is by Ghazali.
License: `MIT OR Apache-2.0`. See [LICENSE](LICENSE).
