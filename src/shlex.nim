## shlex — a port of the Rust `shlex` crate (comex/shlex) to Nimony.
##
## Parse strings like, and escape strings for, POSIX shells — the same
## idea as (but implementation not directly based on) Python's shlex
## module. The algorithms are ports of src/bytes.rs verbatim (operating on
## the bytes of Nimony strings).
##
## - `Shlex` iterator object (`lineNo`, `hadError`) with
##   `shlexNext(sh; word: var string): bool`
## - `shlexSplit*(s): seq[string]` and `shlexSplitChecked*(s)` mirroring
##   the crate's `split` -> `Option<Vec<String>>`
## - `tryQuote*(word; quoted: var string): bool` — quote a single word
##   for round-tripping (false on a nul byte: `QuoteError::Nul`)
## - `tryJoin*(words)` / `shlexJoin*(words)`

type
  Shlex* = object
    ## Splits an input string into words using POSIX shell syntax.
    ## `lineNo` is the number of newlines read so far, plus one.
    ## `hadError` is set when the input ends while inside a quotation or
    ## right after an unescaped backslash (crate's `had_error`); the last
    ## token is then thrown out.
    src*: string
    pos*: int
    lineNo*: int
    hadError*: bool

proc newShlex*(s: string): Shlex =
  ## A fresh `Shlex` over `s` (crate's `Shlex::new`).
  result = Shlex(src: s, pos: 0, lineNo: 1, hadError: false)

proc nextChar(sh: var Shlex; c: var char): bool =
  ## Consume the next input byte; false at end of input.
  if sh.pos < sh.src.len:
    c = sh.src[sh.pos]
    inc sh.pos
    if c == '\n':
      inc sh.lineNo
    result = true
  else:
    result = false

proc parseSingle(sh: var Shlex; acc: var string): bool =
  ## The inside of a single-quoted word: everything until the closing
  ## quote is literal. False = unterminated.
  var c: char = '\0'
  while true:
    if not nextChar(sh, c):
      return false
    if c == '\'':
      return true
    acc.add c

proc parseDouble(sh: var Shlex; acc: var string): bool =
  ## The inside of a double-quoted word: `\$ \` " \\` escapes strip the
  ## backslash, `\<newline>` is a line continuation, any other `\x`
  ## keeps both characters. False = unterminated or trailing backslash.
  var c: char = '\0'
  while true:
    if not nextChar(sh, c):
      return false
    if c == '\\':
      var c3: char = '\0'
      if not nextChar(sh, c3):
        return false
      case c3
      of '$', '`', '"', '\\':
        acc.add c3
      of '\n':
        discard # line continuation: nothing is appended
      else:
        acc.add '\\'
        acc.add c3
    elif c == '"':
      return true
    else:
      acc.add c

proc shlexNext*(sh: var Shlex; word: var string): bool =
  ## Produce the next word (crate's `Shlex::next`). False when the input
  ## is exhausted; `sh.hadError` reports erroneous input once iteration
  ## ends. An explicitly quoted empty word (`''`) yields an empty `word`
  ## with a true result.
  result = false
  word = ""
  var ch: char = '\0'
  if not nextChar(sh, ch):
    return false
  # skip initial whitespace and comments (crate's `next` prologue)
  while true:
    case ch
    of ' ', '\t', '\n':
      discard
    of '#':
      # comment: consume until (and excluding) the newline
      var c2: char = '\0'
      while nextChar(sh, c2):
        if c2 == '\n':
          break
    else:
      break # start of the word
    if not nextChar(sh, ch):
      return false
  # parse the word itself (crate's `parse_word`)
  while true:
    case ch
    of '"':
      if not parseDouble(sh, word):
        sh.hadError = true
        return false
    of '\'':
      if not parseSingle(sh, word):
        sh.hadError = true
        return false
    of '\\':
      var c2: char = '\0'
      if nextChar(sh, c2):
        if c2 != '\n':
          word.add c2
      else:
        sh.hadError = true
        return false
    of ' ', '\t', '\n':
      break
    else:
      word.add ch
    if not nextChar(sh, ch):
      break
  result = true

proc shlexSplitChecked*(s: string): tuple[words: seq[string], ok: bool] =
  ## Consume the whole string at once (crate's `split` -> Option):
  ## `ok` is false when the input was erroneous — it ends inside a
  ## quotation or right after an unescaped backslash. The words collected
  ## before the error are still returned (a Nimony extra; the crate
  ## returns `None`).
  var sh = newShlex(s)
  result = (words: @[], ok: false)
  var w = ""
  while shlexNext(sh, w):
    result.words.add w
  result.ok = not sh.hadError

proc shlexSplit*(s: string): seq[string] =
  ## The words of `s`. On erroneous input the words parsed before the
  ## error are returned — use `shlexSplitChecked` for untrusted input.
  var r = shlexSplitChecked(s)
  result = r.words

# ---------------------------------------------------------------------------
# Quoting (port of bytes.rs `Quoter::quote` + `quoting_strategy`)
# ---------------------------------------------------------------------------

func unquotedOk(c: int): bool =
  ## Is this ASCII byte okay to emit unquoted? (crate's `unquoted_ok`.)
  case c
  of ord('+'), ord('-'), ord('.'), ord('/'), ord(':'), ord('@'),
     ord(']'), ord('_'):
    result = true
  of ord('0') .. ord('9'), ord('A') .. ord('Z'), ord('a') .. ord('z'):
    result = true
  else:
    result = false

func singleQuotedOk(c: int): bool =
  ## Okay inside single quotes? No single quotes, no `^` (Bash bug
  ## workaround), no backslashes (Fish treats them as escapes).
  result = c != ord('\'') and c != ord('^') and c != ord('\\')

func doubleQuotedOk(c: int): bool =
  ## Okay inside double quotes? `$` and `` ` `` are excluded (a Python
  ## shlex bug workaround), as are `!` and `^` (interactive mode).
  result = c != ord('`') and c != ord('$') and c != ord('!') and
      c != ord('^')

const
  unquotedBit = 1
  singleBit = 2
  doubleBit = 4

type
  QuotingStrategy {.pure.} = enum
    qsUnquoted
    qsSingleQuoted
    qsDoubleQuoted

proc quotingStrategy(s: string; lenOut: var int;
                     stratOut: var QuotingStrategy) =
  ## Pick a quoting strategy covering some prefix of `s` (crate's
  ## `quoting_strategy`): a chunk ends where no strategy fits both the
  ## previous characters and the current one.
  var prevOk = singleBit or doubleBit or unquotedBit
  var i = 0
  if s.len > 0 and int(s[0]) == ord('^'):
    # `^` is only allowed right after an opening single quote (Bash bug)
    prevOk = singleBit
    i = 1
  while i < s.len:
    let c = int(s[i])
    var curOk = prevOk
    if c >= 0x80:
      # non-ASCII: never emit unquoted (legacy 8-bit locales / \xa0)
      curOk = curOk and not unquotedBit
    else:
      if not unquotedOk(c):
        curOk = curOk and not unquotedBit
      if not singleQuotedOk(c):
        curOk = curOk and not singleBit
      if not doubleQuotedOk(c):
        curOk = curOk and not doubleBit
    if curOk == 0:
      break
    prevOk = curOk
    inc i
  if (prevOk and unquotedBit) != 0:
    stratOut = qsUnquoted
  elif (prevOk and singleBit) != 0:
    stratOut = qsSingleQuoted
  else:
    stratOut = qsDoubleQuoted
  lenOut = i

proc appendQuotedChunk(outp: var string; chunk: string;
                       strat: QuotingStrategy) =
  case strat
  of qsUnquoted:
    outp.add chunk
  of qsSingleQuoted:
    outp.add '\''
    outp.add chunk
    outp.add '\''
  of qsDoubleQuoted:
    outp.add '"'
    for i in 0 ..< chunk.len:
      let c = int(chunk[i])
      if c == ord('$') or c == ord('`') or c == ord('"') or c == ord('\\'):
        outp.add '\\'
      outp.add chunk[i]
    outp.add '"'

func containsNul(s: string): bool =
  result = false
  for i in 0 ..< s.len:
    if int(s[i]) == 0:
      return true

proc tryQuote*(word: string; quoted: var string): bool =
  ## Quote a single word for use as a shell argument (crate's
  ## `try_quote`): unquotable words pass through unchanged, the rest are
  ## wrapped in the cheapest workable quotes. False when the word
  ## contains a nul byte (`QuoteError::Nul`) — shells fundamentally
  ## cannot handle those.
  quoted = ""
  if word.len == 0:
    quoted = "''" # empty string: not meaningful as only part of a word
    return true
  if containsNul(word):
    return false
  var rest = word
  var outp = ""
  while rest.len > 0:
    var curLen = 0
    var strat = qsUnquoted
    quotingStrategy(rest, curLen, strat)
    if curLen == rest.len and strat == qsUnquoted and outp.len == 0:
      # the entire string can be represented unquoted
      quoted = rest
      return true
    var chunk = ""
    for i in 0 ..< curLen:
      chunk.add rest[i]
    var rest2 = ""
    for i in curLen ..< rest.len:
      rest2.add rest[i]
    rest = rest2
    appendQuotedChunk(outp, chunk, strat)
  quoted = outp
  result = true

proc tryJoin*(words: seq[string]): tuple[joined: string, ok: bool] =
  ## Join words into one string, quoting words when necessary (crate's
  ## `try_join`); consecutive words are separated by a single space. `ok`
  ## is false when any word contains a nul byte.
  result = (joined: "", ok: true)
  for i in 0 ..< words.len:
    if containsNul(words[i]):
      result.ok = false
      return
    var q = ""
    if not tryQuote(words[i], q):
      result.ok = false
      return
    if i > 0:
      result.joined.add ' '
    result.joined.add q

proc shlexJoin*(words: seq[string]): string =
  ## Join words, quoting when necessary (crate's `try_join().unwrap()`).
  ## For untrusted input use `tryJoin` and check its `ok`.
  var r = tryJoin(words)
  result = r.joined
