## Tests for shlex: the crate's own vectors — SPLIT_TEST_ITEMS (lib.rs),
## the ad-hoc quote table from test_quote, test_lineno, and the nul-byte
## failures from test_fallible — plus split/join roundtrips.
import std/[syncio, assertions]
import shlex

proc eqSeq(a, b: seq[string]): bool =
  result = a.len == b.len
  if result:
    for i in 0 ..< a.len:
      if a[i] != b[i]:
        return false

type
  SplitItem = object
    input: string
    words: seq[string]
    good: bool

  QuotePair = object
    unquoted: string
    quoted: string

proc main =
  # -- test_split (crate lib.rs SPLIT_TEST_ITEMS, verbatim) ---------------
  block:
    let items: seq[SplitItem] = @[
      SplitItem(input: "foo$baz", words: @["foo$baz"], good: true),
      SplitItem(input: "foo baz", words: @["foo", "baz"], good: true),
      SplitItem(input: "foo\"bar\"baz", words: @["foobarbaz"], good: true),
      SplitItem(input: "foo \"bar\"baz", words: @["foo", "barbaz"],
          good: true),
      SplitItem(input: "   foo \nbar", words: @["foo", "bar"], good: true),
      SplitItem(input: "foo\\\nbar", words: @["foobar"], good: true),
      SplitItem(input: "\"foo\\\nbar\"", words: @["foobar"], good: true),
      SplitItem(input: "'baz\\$b'", words: @["baz\\$b"], good: true),
      SplitItem(input: "'baz\\\''", words: @[], good: false),
      SplitItem(input: "\\", words: @[], good: false),
      SplitItem(input: "\"\\", words: @[], good: false),
      SplitItem(input: "'\\", words: @[], good: false),
      SplitItem(input: "\"", words: @[], good: false),
      SplitItem(input: "'", words: @[], good: false),
      SplitItem(input: "foo #bar\nbaz", words: @["foo", "baz"],
          good: true),
      SplitItem(input: "foo #bar", words: @["foo"], good: true),
      SplitItem(input: "foo#bar", words: @["foo#bar"], good: true),
      SplitItem(input: "foo\"#bar", words: @[], good: false),
      SplitItem(input: "'\\n'", words: @["\\n"], good: true),
      SplitItem(input: "'\\\\n'", words: @["\\\\n"], good: true)
    ]
    for it in items:
      var r = shlexSplitChecked(it.input)
      if it.good:
        assert r.ok, "split erroneously failed on " & it.input
        assert eqSeq(r.words, it.words), "split of " & it.input
      else:
        assert not r.ok, "split erroneously succeeded on " & it.input

  # -- test_lineno (crate, verbatim) ---------------------------------------
  block:
    var sh = newShlex("\nfoo\nbar")
    var w = ""
    while shlexNext(sh, w):
      if w == "bar":
        assert sh.lineNo == 3
    assert sh.lineNo == 3

  # -- test_quote (crate, verbatim; NL decoded to newline) -----------------
  block:
    let pairs: seq[QuotePair] = @[
      QuotePair(unquoted: "", quoted: "''"),
      QuotePair(unquoted: "foobar", quoted: "foobar"),
      QuotePair(unquoted: "foo bar", quoted: "'foo bar'"),
      QuotePair(unquoted: "\"foo bar'\"", quoted: "\"\\\"foo bar'\\\"\""),
      QuotePair(unquoted: "'foo bar'", quoted: "\"'foo bar'\""),
      QuotePair(unquoted: "\"", quoted: "'\"'"),
      QuotePair(unquoted: "\"'", quoted: "\"\\\"'\""),
      QuotePair(unquoted: "hello!world", quoted: "'hello!world'"),
      QuotePair(unquoted: "'hello!world", quoted: "\"'hello\"'!world'"),
      QuotePair(unquoted: "'hello!", quoted: "\"'hello\"'!'"),
      QuotePair(unquoted: "hello ^ world", quoted: "'hello ''^ world'"),
      QuotePair(unquoted: "hello^", quoted: "hello'^'"),
      QuotePair(unquoted: "!world'", quoted: "'!world'\"'\""),
      QuotePair(unquoted: "{a, b}", quoted: "'{a, b}'"),
      QuotePair(unquoted: "\n", quoted: "'\n'"),
      QuotePair(unquoted: "^", quoted: "'^'"),
      QuotePair(unquoted: "foo^bar", quoted: "foo'^bar'"),
      QuotePair(unquoted: "\nx^", quoted: "'\nx''^'"),
      QuotePair(unquoted: "\n^x", quoted: "'\n''^x'"),
      QuotePair(unquoted: "\n ^x", quoted: "'\n ''^x'"),
      QuotePair(unquoted: "{a,b}", quoted: "'{a,b}'"),
      QuotePair(unquoted: "a,b", quoted: "'a,b'"),
      QuotePair(unquoted: "a..b", quoted: "a..b"),
      QuotePair(unquoted: "'$", quoted: "\"'\"'$'"),
      QuotePair(unquoted: "\"^", quoted: "'\"''^'")
    ]
    for p in pairs:
      var q = ""
      assert tryQuote(p.unquoted, q), "tryQuote failed on " & p.unquoted
      assert q == p.quoted, "tryQuote(" & p.unquoted & ") = " & q &
          " != " & p.quoted

  # -- test_fallible (crate, verbatim) --------------------------------------
  block:
    var q = ""
    assert not tryQuote("\0", q)
    var r = tryJoin(@["\0"])
    assert not r.ok

  # -- join / quote roundtrips ------------------------------------------------
  block:
    # quote(x) splits back to exactly [x]
    let words = ["", "foobar", "foo bar", "\"foo bar'\"", "'foo bar'",
                 "\"", "\"'", "hello!world", "'hello!world", "'hello!",
                 "hello ^ world", "hello^", "!world'", "{a, b}", "\n",
                 "^", "foo^bar", "\nx^", "\n^x", "\n ^x", "{a,b}", "a,b",
                 "a..b", "'$", "\"^", "a b c", "tab\there", "$dollar",
                 "semi;colon", "p|ipe", "back\\slash", "quote'in'word",
                 "dou\"ble\"quote", "new\nline"]
    for w in words:
      var q = ""
      assert tryQuote(w, q)
      let back = shlexSplit(q)
      assert eqSeq(back, @[w]), "roundtrip of >" & w & "< gave " & $back

    # join(words) splits back to the same words
    let lists = [@["foo", "bar"], @["a b", "c"], @[""], @["", "x"],
                 @["one"], @["arg with spaces", "another"]]
    for l in lists:
      let j = shlexJoin(l)
      let back = shlexSplit(j)
      assert eqSeq(back, l), "join roundtrip of " & j

    var r2 = tryJoin(@["a", "b c", "'d'"])
    assert r2.ok
    assert r2.joined == "a 'b c' \"'d'\""
    var r3 = tryJoin(@["\0x"])
    assert not r3.ok

  # -- empty and whitespace-only inputs -------------------------------------
  block:
    var r = shlexSplitChecked("")
    assert r.ok and r.words.len == 0
    var r2 = shlexSplitChecked("   \n\t ")
    assert r2.ok and r2.words.len == 0
    # a quoted empty word is a real (empty) word
    assert eqSeq(shlexSplit("''"), @[""])
    assert eqSeq(shlexSplit("a '' b"), @["a", "", "b"])

  echo "shlex: all tests passed"

main()
