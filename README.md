# TermInput.jl

[Documentation](https://vtjnash.github.io/TermInput.jl/dev/): this README, and every
docstring.

Text input for the terminal: a line to answer a question in, a box to write a
paragraph in, a list to pick one of and a question only a named key answers,
drawn wherever your own TUI puts them.

The name is the design. An HTML `<input>`, `<textarea>` and `<select>` are a
place to type or choose inside a page that is not about typing: the page owns
the layout, the element owns the caret and the keys, and what comes back out is
a string or an option. This is that, for a terminal.

```julia
using TermInput
import TermInput: render, caret, handle!, text

ta = TextArea("Comment", "on src/parse.jl:42")
# `h` rows of `w` columns, and the terminal's cursor where typing goes
write(stdout, frame_bytes(render(ta, 80, 24), "", caret(ta, 80, 24)))
if handle!(ta, key) === :unhandled      # not an edit, so it is yours
    key == 19 && post(submission(ta))   # ...and this is what `^s` means
end
```

The cursor is the terminal's own, put where `caret` says: it blinks or does
not, it is the shape the user chose, and it is where an input method opens.
There is one, so any second mark - a composer drawn beside whatever has the
keys, a field a host draws with `drawfield` - is a block in reverse video.

No widget reads stdin, holds raw mode, or runs a loop. A host has all three
already, and a widget that insisted on its own would be one you cannot put in
the program you are writing.

What a loop needs around the widgets is here too, for a host that has none of
it yet - see [Driving a widget from a terminal](#driving-a-widget-from-a-terminal).
Each helper is usable alone, and none of them owns the loop.

Nor does it decide when you are finished. The keys a widget claims are the
ones that edit its text or move its cursor, and what `^s` or `↵` or escape mean
over the top of that is the host's. A `Choice` does not pick either: `↵` and
its digits come back, and `picked(c, k)` says which option they would pick, so
what picking *does* stays the host's too.

## The picker and the question

A `Choice` is a list in a box with a `LineInput` at its head. Typing narrows
the list - by the lines under an option as well as the option, ignoring case
and spaces, so `needstests` finds `needs tests` - and the query
edits with every key a `LineInput` has. `↑`/`↓` and `^p`/`^n` move the cursor
an option at a time, and an option of several lines stays whole in the box
(`listwindow`, which is exported for a host's own lists, with `listmove` for
the keys and the wheel that move a cursor in one). `numbered = true`
puts the first ten on `1`-`9` and `0`, for a list reached by memory rather than
by reading. `ranged = true` lets shift-`↑`/`↓` light a run of
options from where the cursor was, and `chosen(c)` answers the run - or the
one option under the cursor - for a host that can take several at once.

`picked` and `answer` are exported. `click!`, and a `Choice`'s `query`,
`query!`, `selected`, `chosen` and `matches`, are names a host is likely to have already,
so they are public and imported by name the way `render` and `handle!` are.

`click!(c, kind, x, y, at; window)` is the mouse, against where the last
`render` put the rows: a press moves the cursor, the wheel moves it three, a
double click answers `:pick` and a press outside the box `:unhandled`. The time
and the double click's window are arguments, since a terminal reports two
presses as two and a widget that read the clock could not be tested without
waiting.

A `Confirm` is the question a `Choice` of two would be the wrong answer to: the
yes is already under the cursor there, and `↵` takes it. Here only the keys it
names answer - `answer(c, k)` says which, 0 for no - and everything else is no,
escape included unless the question names it.

## Driving a widget from a terminal

A widget takes one key code at a time. Where those come from is the host's,
and a host that already reads keys - a multiplexer that has put every
terminal's keys into one form, a GUI, a protocol of its own - produces the codes
itself and takes none of what follows. A host that has nothing composes these.

* **`enter_terminal(in, out; altscreen, title, mouse, motion, paste, focus)`**
  puts the terminal in raw mode with the cursor hidden, and each of the
  keywords on where it is asked for - the alternate screen and a saved title
  are for a host that has the whole screen, and an inline one leaves them off;
  `motion` adds the pointer's moves with no button held to the mouse's
  reports, for a host that shows what it rests on. It
  returns a `HeldTerminal`, which says what was done: `leave_terminal(t)`, in
  the host's own `finally`, undoes exactly that and never throws, since the
  commonest way out of a loop is a terminal that has already gone away; and
  `suspend(f, t)` hands exactly that back to `$EDITOR` and takes it again.
  `displaysize(t)` and `write(t, x)` are its output's, `readevent(t)` its
  input's, and anything that is not a tty - an `IOBuffer`, in a test - is
  taken as it is. A pair and not a do-block, because the `try` it needs is
  the one around the host's own loop.
* **`readevent(io)`** reads one event from a terminal in raw mode: a
  `KeyEvent` whose `code` is what `handle!` takes, a `PasteEvent` whose `text`
  is what `paste!` takes, a `MouseEvent` whose `kind`, `x` and `y` are what
  `click!` takes, a `SchemeEvent` or a `FocusEvent`. It reads the dialect
  terminals speak by default: the xterm keys and the function keys to F20,
  Alt on any key, SGR mouse reports, bracketed paste and the focus. A
  modifier is a bit on the key it was held with - Ctrl-Left is
  `K_CTRL | K_LEFT`, `⌥v` is `K_ALT | Int('v')` - and what it means is the
  widget's: a text field takes Alt or Ctrl on an arrow as the word, and
  every widget takes any other on a named key as the key alone
  (`unmodified`). A sequence it cannot place is
  consumed whole and comes back as `K_NONE`, which nothing binds -
  `REPL.TerminalMenus.readkey` returns Escape and leaves the tail to arrive
  as keys, which is Shift-Tab reading as Escape-then-`Z`. It never decides
  by the clock: a bare Escape is one with nothing already waiting behind it.
  It reads no kitty keyboard protocol and no mouse encoding but SGR; a host
  that wants one writes its own reader and keeps everything else, which is
  why nothing here owns the loop. An X10 report, `CSI M` and three bytes, is
  read whole and comes back as a `LegacyMouseEvent`, undecoded: it is the one
  report whose data follows its final byte, so stopping there would leave
  three bytes to arrive as keys, and one arriving means the terminal has lost
  the SGR encoding behind the host's back - xterm.js restoring a saved
  session puts the tracking mode back and not the encoding - so the host's
  answer is `mouse_reporting(true)` again - with `motion`, if it asked for that.
* **`InputReader(t, events)`** is a task that reads one event each time it is
  armed - `arm!(r)` - and puts it on `events`, a `Channel` the host owns, so that whatever else wakes the
  loop goes on the same channel and the loop waits in one place. Between an
  event and the next `arm!` nothing is reading the terminal, which is what
  makes `suspend` safe: a reader always in `read` would race `$EDITOR` for
  every key. When input ends it puts an `EndEvent`, whose `why` is the error,
  rather than leaving the loop waiting for ever; `close(r)` lets it go. A host
  that reads some input another way - undecoded, to pass on - makes it with
  its own `read(io, arg)` and an argument type,
  `InputReader(read, t, events, Bool)`, and says at each `arm!(r, arg)` which
  way the next event is read. The function and the stream are the task's
  alone and only the argument is sent, so the reader is an
  `InputReader{Bool}` and nothing is passed through a channel but a `Bool`.
* **`frame_bytes(rows, title, cursor)`** is a full-screen frame as one write:
  inside a synchronized-output hold, the cursor hidden first and shown last
  where the host puts it, and each row's line deleted and written again, never
  overwritten or cleared - a terminal that keeps a hyperlink's marker until its
  line is deleted (xterm.js) otherwise keeps every link it was ever shown.
  Auto-wrap is off while it is written, so a row wider than the screen is cut
  at its edge rather than pushing the frame down a row. A row is a `Row`,
  written by StyledStrings in its faces whatever the stream, or a `String`
  written as it is; a `verbatim` piece of one is written untouched and closed,
  and the cursor moved past its width for the rest of the row - which is
  `writerow`, for a host placing rows itself. Every row is written on a line
  already blank, so a run of spaces nothing shows (no background, inverse,
  underline or link over it) is a cursor move where that is shorter, and the
  spaces at a row's end are not written at all - a third to a half of a
  frame. A `pinned` piece, which every edge of a box is, is put at its
  column by a move whenever a character before it on the row is one the
  terminal may draw wider or narrower than `textwidth` says (an emoji, a
  grapheme of several characters), so that character moves the rest of its
  pane's line and not the border. A frame need not be the whole
  screen: `top` starts it at a line and `region = :keep` leaves the host's
  scroll region alone, for a strip pinned under output that goes on
  scrolling; and `inline = n` draws it under the cursor, over the `n` lines
  the last one left above it, for a prompt asked in the middle of a
  program's output. `render(widget, w)`, with no height, is a widget drawn
  that way: the box and its hint at their own height, no blank rows round
  them, and `caret(widget, w)` in it.
  **`frame_bytes!(screen, rows, title, cursor; w, h)`** is the same frame
  written against a `Screen`, which remembers what the frames before it left
  on each line: a line that writes the same bytes is not written, and the
  rest are deleted and written again as above - every row when more than a
  quarter of them changed, and always on a screen of fewer than eight lines.
  Never less than a line, so the terminal lays out each line it is given
  from its first column and the delete frees its links.
  `forget!(screen, line)` is for a line the host drew on between frames, and
  `forget!(screen)` for after a child had the terminal.
  **`input_waiting(t)`** says whether bytes already read are waiting behind the
  event just taken; a host that skips the frame while they are draws a burst
  once, at its end, and never waits to find out.
* **`scheme_reports(on)`** asks the terminal to say whether it is dark or
  light, now and on every change, and what its background is, and
  `readevent` reads the answers as `SchemeEvent`s. What dark or light means to
  the host is the host's; the reports have to be parsed here only so that
  they do not arrive as keys.
* **`focus_reporting(on)`** asks for the focus gained and lost, as
  `FocusEvent`s - `enter_terminal`'s `focus` holds it for the run. xterm.js
  also reports the focus as it is whenever the mode is set, which is how a
  terminal replaying its saved modes says so: a host that cannot afford to
  lose the mouse writes `mouse_reporting(true)` again on either report.

### A whole program

A picker, full screen, from nothing but what this package exports:

```julia
using TermInput
import TermInput: render, caret, handle!, paste!

function pick(labels; input = stdin, output = stdout)
    c = Choice("Pick one", "", labels)
    t = enter_terminal(input, output; altscreen = true, paste = true)
    try
        while true
            h, w = displaysize(t)
            write(t, frame_bytes(render(c, w, h), "", caret(c, w, h)))
            ev = readevent(t)
            ev isa PasteEvent && (paste!(c, ev.text); continue)
            ev isa KeyEvent || continue
            handle!(c, ev.code) === :unhandled || continue
            (i = picked(c, ev.code)) > 0 && return labels[i]
            ev.code in (27, C_G) && return nothing
        end
    finally
        leave_terminal(t)
    end
end
```

Everything the loop decides is in it: `↵` picks and escape or `^g` gives up,
because `picked` and the host say so and the widget does not. A resize is
noticed at the next key; a host that wants it sooner listens for `SIGWINCH`
itself and wakes its loop, which is what `InputReader` and a channel of its
own are for. The test suite runs this block, from this file, against an
`IOBuffer`.

## What it does that a `readline` does not

* **It is a function of state and a size.** `render(v, w, h)` returns `h` rows
  of exactly `w` display columns, each a `Row` of faces, and nothing else - no cursor moves, no
  clearing, no assumption about where on the screen it is. That is what lets a
  composer be drawn in a column beside something else, and it is why the whole
  of this package can be tested without a tty.
* **A key it does not claim comes back.** `handle!` answers `:unhandled` rather
  than swallowing the key, so a host's own bindings keep working inside
  somebody else's composer. There is no callback table to register with,
  because there is nothing to register with it - and "finished", "cancelled"
  and "may an empty one be sent" come back the same way, since a text box
  cannot answer those for every program that embeds one.
* **The editing model is separate from the view.** `TextBuffer` is lines, a
  cursor, and the operations - `insert!`, `newline!`, `backspace!`,
  `deleteword!`, `killline!`, `move!` - with no screen attached. A program that
  wants the editing and not the box stops there.
* **Both readline word rules, because they differ.** `^w` is unix-word-rubout,
  delimited by whitespace; alt-backspace is backward-kill-word, delimited by
  anything non-alphanumeric. On `/usr/local/lib` the first takes the whole path
  and the second takes only `lib`. Both are wanted, which is why both keys
  exist.
* **The cursor lands where the terminal will put it.** A soft-wrapped text area
  has to map a character offset to the row and column it draws at - `bufferrows`
  - and three counts have to be kept apart to do it: bytes, characters and
  display columns. A byte index into a line with an accent in it throws; a
  character index into one with a CJK character in it draws the block a column
  to the left of the terminal's own.
* **Nothing typed is thrown away.** A key code is *the bytes that arrived*,
  packed big-endian, not a codepoint - see `Keys.K_BASE`. A `Char` in Julia is
  four bytes of UTF-8 held as they came, and arbitrary binary survives a round
  trip through a `String` intact; it is only `codepoint` that refuses, and
  there is no reason to call it. So a paste of anything at all comes out of the
  buffer as the bytes that went in.
* **`⌥e` gives up and opens `$EDITOR`.** A text area is enough to write a
  paragraph in and is not meant to be more: undo, search, syntax and your own
  keymap already exist in the editor you already use. `suspend` is what hands
  the terminal over and takes it back, which is a problem every TUI has and
  none of them has anywhere to put.

## Every readline key, and what became of it

The claim is "the readline keys people's fingers already know", so here is the
whole emacs-mode binding set and what each one does here. **Not relevant** means
the key is about something this is not - a shell's history, a full-screen
program's screen, a region between a mark and the point.

Every key here either edits the text or comes back as `:unhandled`. The keys
that *finish* - `^s`, `↵`, escape, `^g` - are in the table as **host's**: the
widget hands them over, and the row says what a host would sensibly do with
them. The two text widgets do not bind the same set either, and where they
differ the cell says which. A `Choice`'s query is a `LineInput`, so it binds
what a `LineInput` does, and the keys that would move it take the cursor
instead.

| key | readline calls it | here |
|---|---|---|
| `^b` `^f` | backward-char, forward-char | ✅ and the arrows |
| `^p` `^n` | previous-history, next-history | ✅ `TextArea` only, as previous-line / next-line, and so are `↑`/`↓`. A `LineInput` has no second line to reach and no history to walk, so all four come back. A `Choice` moves its cursor with them |
| `^a` `^e` | beginning-of-line, end-of-line | ✅ and Home / End. In a `TextArea`, `^a` pressed at the front of its line goes on to the front of the text, and `^e` at the end of its line to the end of it - the Julia REPL's rule for a repeated `^a`, read off the cursor instead. Home and End stay on the line, where readline has them; the REPL sends those to the input's ends |
| `⌥b` `⌥f` | backward-word, forward-word | ✅ and alt- or ctrl-arrows |
| `^d` | delete-char | ✅ and Delete. Not end-of-file on an empty buffer - leaving is the host's |
| `⌫` | backward-delete-char | ✅ |
| `^t` | transpose-chars | ✅ |
| `⌥t` | transpose-words | ⬜ skipped - `^t` is muscle memory and this one is not |
| `⌥u` `⌥l` `⌥c` | upcase-word, downcase-word, capitalize-word | ⬜ skipped - trivial to add if somebody wants them |
| `^k` | kill-line | ✅ and it takes the line break when the tail is empty |
| `^u` | unix-line-discard | ✅ back to the start of the line - readline's rule, not zsh's kill-whole-line |
| `^w` | unix-word-rubout | ✅ delimited by whitespace |
| `⌥⌫` | backward-kill-word | ✅ delimited by anything non-alphanumeric, which is the whole reason it is a second key |
| `⌥d` | kill-word | ✅ and alt- or ctrl-Delete |
| `^y` | yank | ✅ one slot, and a *run* of kills is one yank |
| `⌥y` | yank-pop | ⬜ skipped - the second entry of a kill ring is somebody using this as their editor. `killed` is a plain string, so a host can keep a ring and set it |
| `^_` `^x^u` | undo | ⬜ skipped - `⌥e` opens `$EDITOR`, where undo, search and your own keymap already are. The biggest of the deliberate omissions, and the one to revisit first |
| `^q` `^v` | quoted-insert | ⬜ skipped - it needs the host's decoder to hand over the next key undecoded, which is a contract this does not have yet |
| `↵` `^j` | accept-line | ✅ splits the line in a `TextArea`, which is an edit. 🔸 host's in a `LineInput`, where there is no line to split, and in a `Choice`, where `picked` says which option it takes |
| `^s` | forward-search-history | ❌ not relevant - no history. 🔸 comes back, which is what lets a host make it the key that finishes a multi-line buffer, since `↵` cannot be. Note it is XOFF under terminal flow control, so a host has to have cleared `IXON` for it to arrive at all |
| `^r` | reverse-search-history | ❌ not relevant - no history, and nothing binds it, so it is free for a host |
| `^l` | clear-screen | ❌ not relevant - the host draws the frame and owns the screen |
| `^c` | (SIGINT, not a binding) | ❌ not relevant - the host owns the signal |
| `esc` `^g` | (esc is a terminal key; `^g` is abort) | 🔸 host's - abandoning a buffer is not something a text box should decide the cost of, and `isblank` is what to ask before deciding |
| `⌥<` `⌥>` `⌥.` | history motion, yank-last-arg | ❌ not relevant - no history |
| `^x^e` | edit-and-execute-command | ✅ `TextArea` only, as `⌥e` and `^o` - `⌥e` is what the Julia REPL binds to the same move. A one-line field has nothing worth opening an editor for |
| `^@` `^x^x` `^w`-as-kill-region | set-mark, exchange-point-and-mark, kill-region | ❌ not relevant - there is no mark and no region |
| `^]` `⌥^]` | character-search | ❌ not relevant |
| `↹` | complete | ❌ not relevant - there is nothing here to complete against |
| PgUp / PgDn | (not readline) | ⬜ skipped - paging needs to know how tall the box is, and `handle!` takes a key and no size |

Two-key chords are the reason several of those are skipped rather than absent:
nothing here holds state between keystrokes, so `^x`-anything would be the first
thing to need it.

## Markdown, as rows

`markdown_rows` draws a parsed `Markdown.MD` the way a widget is drawn: rows of
exactly `w` display columns, and nothing else. It is here because a comment in
a terminal program is a paragraph somebody wrote, drawn beside everything else
on the screen, and the rows have to fit that screen the way a text area does.

```julia
using TermInput, Markdown
import TermInput: MarkdownStyle
import StyledStrings: Face

md = Markdown.parse(body)                      # the host parses
rs = markdown_rows(md, 80; style = MarkdownStyle(bold = Face(weight = :bold)),
                   breaks = true)
rs[i].text     # the row: a `Row` of exactly 80 columns, in the style's faces
rs[i].src      # the written line it came from, unstyled - what a copy yields
rs[i].first    # whether this row starts that line
```

* **The host parses.** A flavor is about where the markdown came from - GitHub's
  tables, its intraword underscores - and not about the terminal, so the
  renderer takes an ordinary tree.
* **Every row knows its line.** A paragraph wrapped over three rows is one
  `src`, with `first` on the first, so copying rows back out gives the lines as
  they were written, not as they were wrapped.
* **Styles are faces, passed in.** `MarkdownStyle` is one StyledStrings `Face`
  per thing that is styled - headings by level, emphasis, code spans and
  blocks, links, quotes, admonitions by category, tables, rules - all empty by
  default, which draws with no escapes at all. A style inside another is merged
  over it, each row is a `Row` of faces, and StyledStrings writes it, so only what changes between two
  pieces is written, a colour given as RGB is drawn as RGB where the terminal
  has it and as its nearest of the 256 where it does not, and italic and
  strikethrough are what the terminal's terminfo says. Everything is closed at
  the end of a row, so a code span that wraps is closed at the end of one row
  and opened on the next, and the padding is never painted. The faces are used
  as given, never looked up by name in StyledStrings' own table; a face's
  `inherit` would be, so a host leaves it empty. On 1.10,
  StyledStrings is the registered package; from 1.11 it is the stdlib. Before
  1.12 it writes one weight over another, so dim inside bold is drawn as both.
* **`breaks = true`** makes a newline inside a paragraph a line break, as
  GitHub draws a comment, rather than a space, as a document is read. Julia's
  `Markdown` keeps the newline from 1.14; before that there is none to act on.
* **Tables fit.** A table is drawn in `style.box` at its indent - inside a list
  or a quote too - as wide as its cells, and when that is too wide the widest
  columns are narrowed first and their cells wrapped rather than cut.
* **Links are labels.** Where a url goes - a footnote, an OSC 8 link, nowhere -
  is the host's; or after the label in brackets, given a `url` face to draw it
  in.
* **What reads differently from one host to the next is the style's.** A
  list's bullets by depth and its numbers' format, a footnote as `[^1]` or
  `[1]`, a code span highlighted as Julia or not, how a table is ruled and
  padded - each a field of `MarkdownStyle` beside the faces. `pad = false`
  leaves each row at its own width.
* **Where the stdlib's tree is wrong, the renderer reads around it.** A list
  is marked loose whenever a blank line follows it, so `loose` is believed
  only when an item has more than one block besides a list inside it; two
  spaces ending a line stay in the text, and are read as the break CommonMark
  says they are.
* **A row's `src` is what the row shows.** A list item's line starts behind
  its `• `, a quote's behind its `│ `, and that is in the `src`; a table row's
  is its cells between pipes, and a rule's is empty. A table has a rule
  between body rows only when a cell wrapped, which is when they need telling
  apart, unless the style says otherwise.
* **Anything unknown is its text.** An element a later Julia adds, or one an
  older one lacks, is drawn as `Markdown.plain` draws it, unstyled: a version
  skew costs styling and never text.

A code block is highlighted where its language has a highlighter:
`highlight(lang, code)` answers byte ranges and the face each is in, and
`style.faces` says how each face is drawn, keyed by the face's name -
`keyword`, `string`, `comment`, `number`, `type`, `macro`, `funcall` and the
rest. A face with no entry falls back through a fixed table (`string_delim` to
`string`, every bracket to `parentheses`, `opassignment` to `assignment` to
`operator`, `typedec` to `type`, `bool` to `number`) and then to nothing.

A language is a type: `codemime(lang)` is `text/julia` for a block marked
`julia`, `jl`, `jldoctest` or nothing at all, and `text/python` for one
marked `python`, and `highlight` has a method for each type it knows. Julia's
own is the one there is, where the running Julia has it: from 1.12, `Markdown`
loads `JuliaSyntaxHighlighting`, and an extension on it answers
`MIME"text/julia"`. Everywhere else - every other language, and Julia before
1.12 - it is a stub with no ranges, and the block is drawn in `codeblock`
alone. A host that wants another language adds
`highlight(::MIME"text/python", code::AbstractString)`, which sits beside
Julia's rather than replacing it; nothing here needs to change for it. `highlighted_lines(lang,
code, style)` is the same colours with nothing else - no background, no wrap -
as a `Row` to each line, for a host that draws a block of code its own way.

## The box, and the measuring

The border is drawn from `BOXES`, this package's own table of box characters -
`ROUNDED`, `SQUARE`, `HEAVY`, `DOUBLE`, the table boxes `MINIMAL_HEAVY_HEAD`,
`SIMPLE`, `MINIMAL` and the rest of the eighteen, by the names and in the
characters Term gives them - and which one is `CHROME[].box`, set beside the
faces it is painted in. Nothing here depends on Term. A box has eight lines, a
footer's rule and line among them, and `tablerows(cells, w; header, footer,
…)` lays a table out in one: columns at their widest or fitted to `w`, cells
wrapped or cut to them, padded and aligned, a row as tall as its tallest cell,
and the rules between - what `markdown_rows` draws a table with, for a host
with cells of its own, or rows it drew of something else.

The measuring is this package's own, and deliberately so. Term's `Panel`
measures *markup*, which is wrong here in both directions at once. A title or a
note a host has already styled is counted as characters, so a line that fits
is wrapped and the panel elides its own tail. And a buffer full of prose is not
markup at all, so a `{` somebody typed is read as a tag and silently deleted -
which is the more damaging half, because what is lost is what was written.

So a row is faces rather than escapes: a `Row`, which is an
`AnnotatedString{String}` with StyledStrings `Face`s over ranges of it, and
which StyledStrings writes. `rowwidth`, `rowfit`, `rowpad`, `rowmid`,
`rowhead`, `rowtail`, `rowwrap` and `rowwraplines` measure one by its text and
keep the faces over whatever they keep: a cut through a bold title ends in a
bold `…`, and a face across a wrap is on both rows, each closing it. `faced(s,
face)` draws `s` in a face, under the faces it has, `overlaid` lays one over a
range, `linked` makes it a hyperlink, `pinned` puts it at its column however
the terminal drew what came before, and `rowcat` is `*` for rows, which on
1.10 drops the faces. And `verbatim(text, w)` is a piece of a row that is
somebody else's escapes, drawn as it is and `w` wide - a program's screen as a
multiplexer gave it: its width is never measured and nothing cuts or wraps
inside it. They are exported, since a host laying a widget out beside
something else has the same problem one step out.

A tab in a row is one column, written as a space - what a `TextArea` draws one
as. `textwidth` says a tab is no columns and a terminal moves it to its next
stop, so a row measured one way and drawn the other is wider than its box.
Where the stops are counted from is the host's to know - the start of a line
of a diff, prefix and all - so a host that wants a tab to line text up draws
it as its spaces before the row is made, as `markdown_rows` does in a code
block; in prose it draws a tab as a space, as GitHub does.

## How this differs from `Term.Live`'s `InputBox`

Term has a widget of its own, and the honest summary is that they are not the
same widget. `InputBox` collects keystrokes; this edits text.

| | `InputBox` | here |
|---|---|---|
| cursor | none - characters append at the end | a cursor you can move |
| arrows, home, end | not bound | bound |
| readline keys | none | `^a` `^e` `^k` `^u` `^w` `^d`, alt-backspace, alt-arrows |
| delete | the last character only | before the cursor, under it, by word, by line |
| multi-line | `↵` appends a newline; no wrapping, no row mapping | soft wrap, and the cursor mapped onto the wrapped row |
| finishing | `esc` quits the app; the text is read off the field | the host's - the key comes back and the host says what it meant |
| measuring | `Panel`, so markup | display width, of text under faces |
| input | `readkey` under `bytesavailable`, polled | one key code, from whatever loop the host has - `readevent`'s, or its own |

The last row is the one that decides the others: a widget cannot have a cursor
until something can tell Left from Escape-then-`[`-then-`D`, and this one takes
a key code from a host that has already done that.

## What is exported, and what is only public

Exported is what a host driving a widget writes on every call, under names
specific enough that it is unlikely to have them already: the four widgets and
their hints, `submission`, `isblank`, `picked`, `answer`, `listwindow`, `listmove`,
`TextBuffer`, `suspend` and `compose_external`, the escape sequences for the
mouse, bracketed paste and the focus, rows of faces and their measuring (`rowwidth`,
`rowfit`, `rowpad`, `rowmid`, `rowwrap`, `rowcat`, `faced`), `markdown_rows`, the key vocabulary, and what reads it from a
terminal: the events, `readevent`, `scheme_reports`, `enter_terminal`,
`leave_terminal`, `InputReader`, `arm!`, `frame_bytes`, `frame_bytes!` with its
`Screen` and `forget!`, and `input_waiting`. A host that has a
`KeyEvent` of its own imports what it wants by name instead of `using`.

Public and not exported is the rest of the API, which is either a name a host
is likely to have already or one it uses once, where it sets a widget up:

* the widget protocol - `render`, `caret`, `handle!`, `text`, `paste!`, `click!` - and a
  `Choice`'s `query`, `query!`, `selected`, `select!`, `chosen` and `matches`
* `TextBuffer`'s operations - `settext!`, `curline`, `move!`, `newline!`,
  `insertblock!`, `backspace!`, `deletechar!`, `killline!`, `killtostart!`,
  `deleteword!`, `killwordforward!`, `kill!`, `yank!`, `transpose!`,
  `wordstart`, `wordend`, `bufferrows`
* the box - `dialogbox`, `centred`, `boxstyle`, `Box`, `BoxLine`, `BOXES`,
  `CHROME`, `DIALOG_WIDTH` - and
  what a host drawing a field or a list of its own shares with the widgets:
  `field`, `drawfield`, `drawcursor`, `column`, `oneline`, `notetext`, `doubled`,
  `DOUBLECLICK`, `WHEEL_ROWS`, `writerow` and `tablerows`,
  and for rows of faces `Row`, `row`, `rowhead`, `rowtail`,
  `rowlines`, `rowwraplines`, `rowrstrip`, `rowvpad`, `overlaid`, `linked`,
  `pinned`, `verbatim` and the break they wrap at, `wrapspans`
* `MarkdownStyle`, `MDRow`, `highlight`, `codemime` and `highlighted_lines`,
  which a host drawing markdown builds, reads, extends and borrows
* `ACTIONS`, which is what `handle!` answers
* `HeldTerminal`, what `enter_terminal` returns, whose `mouse` a host that
  toggles the mouse sets
* `BG_QUERY`, `SCHEME_REPORT`, `BG_REPORT` and `FOCUS_REPORT`: the background
  question on its own, and the three reports as patterns, for a host that reads
  some of its input undecoded and takes a report out of it

```julia
import TermInput: render, handle!, text
```

`public` is Julia 1.11's; on 1.10 the same names are there, and simply not
marked.

## Configuration

Every widget is `Widget(title, note, ...)`. `note` is what is said under the
title, a string or a vector of rows (`notetext`), and is optional where nothing
follows it. Every widget has a `hint` - the keys it owns, which a host adds its
own to - and a `maxwidth`, `DIALOG_WIDTH` but for the `TextArea`.

| | |
|---|---|
| `TextArea(title, note = ""; initial, hint, maxwidth, focused, filename, words)` | the composer, `TEXTAREA_HINT` and 100 columns by default; `filename` names the file `$EDITOR` is handed, `message` unless the host knows what kind of text it is; `words`, a `Vector{Set{String}}`, is what is spelt right, and a word of prose none of them has is drawn in `CHROME[].misspelt` - marked, never corrected, and nothing marked with none |
| `handle!(ta, k; suspend)` | how the terminal is handed back while `$EDITOR` runs |
| `LineInput(title, note = ""; initial, hint, maxwidth)` | one line in a box, `LINEINPUT_HINT` |
| `Choice(title, note, labels; numbered, ranged, filter, horizontal, selected, anchor, hint, maxwidth)` | one of a list, narrowed by a `LineInput` at its head, `CHOICE_HINT`; `picked(c, k)` says which option `↵` or a digit picks, and `click!(c, kind, x, y, at; window)` is the mouse. With `filter = false` a menu, with no query and its letters the host's; `horizontal` moves it with `←`/`→`; `selected` and `select!(c, i)` put the cursor on an option, and `anchor` lights a run to it from the start |
| `Confirm(title, note, keys = ["yY"]; hint, maxwidth)` | a question only named keys answer, `CONFIRM_HINT`; `answer(c, k)` is which, 0 for no |
| `listwindow(hs, sel, top, inner)` | the rows of a list, `hs[i]` lines each, that fit a box with the cursor's whole; or `n` rows of a line each, in place of `hs` |
| `listmove(k, sel, n, page; lo)`, `listmove(kind, sel, n; lo)` | where a pager's key - `j` `k` space `b` `g` `G`, the arrows, the page keys, `^f` `^b` - or the wheel moves a cursor in `lo:n`, or `nothing` for a key that is the host's |
| `v.status` | a line the footer shows instead of the hints, cleared by the next key; not on a `Confirm`, which the next key ends |
| `ta.focused` | whether a `TextArea` has the keyboard: the terminal's cursor, from `caret`, while it does, and a block in reverse video where the cursor is while it does not. Only there, because it is the one widget a host draws beside something else; a dialog is always the thing that has the keyboard |
| `v.hint` | those hints, which name only the keys the widget owns; a host has to add its own |
| `isblank(v)` | whether there is anything in it - what to ask before deciding what escape costs, or whether an empty one may be sent |
| `CHROME[]` | the faces it is painted in - `strong`, `quiet`, `focus` (a `Choice`'s cursor) and `misspelt` (a word a `TextArea` does not know), StyledStrings `Face`s that end only what they begin - and the `box` it is drawn with, one of `BOXES` |

## Tests

```bash
julia --project=. test/runtests.jl
```

Everything, with no tty and no setup: `render` is pure, `handle!` takes a key
code, `readevent` reads an `IOBuffer` as well as a terminal, and the one thing that touches a real terminal - `suspend` - is asserted
on the escape sequences it writes. The `$EDITOR` path is driven through
`InteractiveUtils.define_editor` rather than by installing an editor.

## Documentation

```bash
julia --project=docs -e 'using Pkg; Pkg.instantiate()'
julia --project=docs docs/make.jl
```

builds the site into `docs/build`: this README as its first page, and
every docstring after it. CI builds it on every push and publishes `main`'s at
the link at the top.

## License

MIT. Copyright (c) 2026 JuliaHub, Inc. and Jameson Nash.
