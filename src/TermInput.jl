"""
    TermInput

Text input for the terminal: a line to answer a question in, a box to write a
paragraph in, a list to pick one of and a question only a named key answers,
drawn wherever your own TUI puts them.

The name is the design. An HTML `<input>`, `<textarea>` and `<select>` are a
place to type or choose inside a page that is not about typing: the page owns
the layout, the element owns the caret and the keys, and what comes back out is
a string or an option. This is that, for a terminal.

    using TermInput
    import TermInput: render, handle!, text

    ta = TextArea("Comment", "on src/parse.jl:42")
    write(stdout, frame_bytes(render(ta, 80, 24)))  # `h` rows of `w` columns
    if handle!(ta, key) === :unhandled      # not an edit, so it is yours
        key == 19 && post(submission(ta))   # ...and this is what `^s` means
    end

No widget reads stdin, holds raw mode, or runs a loop. A host has all three
already, and a widget that insisted on its own would be one you cannot put in
the program you are writing - so `render` is a pure function of the widget and a
size, and `handle!` takes one key code.

What a loop needs around the widgets is here as well, for a host that has none
of it yet: `enter_terminal` and `leave_terminal` put the terminal into raw
mode and the rest and back, `readevent` turns its bytes into keys, pastes and
mouse reports, `InputReader` reads them from a task onto a channel the host's
loop waits on, and `frame_bytes` writes a frame so that the terminal does not
draw half of it. Each helper is usable alone and none of them owns the loop - what a key
means, when to draw and what else wakes it stay the host's - and a host that
already has a decoder takes none of them.

Nor does it decide when you are finished. The keys it claims are the ones that
*edit text*; what `^s` or `↵` or escape mean over the top of that is the host's,
because a text box that answered it would be answering it for every program that
embeds one.

## The pieces

  * `rows.jl`      a row of faces - an annotated string - measured, cut and
                   wrapped by its text, with pieces of it drawn verbatim
  * `keys.jl`      the key vocabulary: one code per key, as a submodule
  * `events.jl`    `readevent`: a terminal's bytes as keys, pastes, mouse
                   reports and colour-scheme reports
  * `buffer.jl`    `TextBuffer` - lines, a cursor, and readline's operations,
                   with no view attached
  * `border.jl`    the box: its characters, and the weights it is painted in
  * `suspend.jl`   handing the terminal to `\$EDITOR` and taking it back
  * `terminal.jl`  `enter_terminal` and `leave_terminal`: the modes a loop
                   needs, set and undone
  * `fence.jl`     a cut in the input, asked of the terminal, so that what it
                   sent before raw mode went is read before it does
  * `reader.jl`    `InputReader`: a task reading one event each time it is
                   armed, onto a channel the host's loop waits on
  * `frame.jl`     `frame_bytes`, a frame as one write; `frame_bytes!`, only
                   what changed since the last, against a `Screen`; and
                   `input_waiting`, when not to write one
  * `scroll.jl`    `listwindow` and `listmove`: a cursor in a list taller
                   than its box, and the box scrolled to keep it
  * `spell.jl`     `prose` and `misspelt`: the words of markdown that are
                   prose, and those no set of words has, which a `TextArea`
                   given sets marks
  * `textarea.jl`  `TextArea`, the multi-line composer
  * `lineinput.jl` `LineInput`, one line in a box
  * `choice.jl`    `Choice`, one of a list narrowed by typing, and `Confirm`,
                   a question only named keys answer
  * `table.jl`     `tablerows`: cells of rows in columns, in a box
  * `markdown.jl`  `markdown_rows`: a parsed `Markdown.MD` as rows of exactly
                   `w` columns, each knowing the line it came from

## What it draws with

Rows of faces: an annotated string, StyledStrings faces over ranges of its
text, measured by the text - `rowwidth`, `rowfit`, `rowpad`, `rowwrap` - and
written by StyledStrings at the frame. A title a host styled, a note, a
buffer somebody typed braces into are all measured the same way, and no
escape is written until the frame is.
"""
module TermInput

import REPL
import InteractiveUtils
import Markdown

# Exported: what a host driving a widget writes on every call, with names
# specific enough that it is unlikely to have them already.
export rowwidth, rowfit, rowpad, rowmid, rowwrap, rowcat, faced
export TextBuffer
export suspend, compose_external, mouse_reporting, bracketed_paste,
       focus_reporting
export TextArea, LineInput, Choice, Confirm, submission, isblank, picked, answer,
       listwindow, listmove, TEXTAREA_HINT, LINEINPUT_HINT, CHOICE_HINT, CONFIRM_HINT
export markdown_rows
export KeyEvent, PasteEvent, MouseEvent, SchemeEvent, FocusEvent, LegacyMouseEvent,
       FenceEvent, readevent, scheme_reports
export enter_terminal, leave_terminal, InputReader, arm!, suspend!, resume!, EndEvent, frame_bytes,
       frame_bytes!, Screen, forget!, input_waiting
# The key vocabulary is `readevent`'s or a host's to produce and every widget's
# to bind, so it is re-exported rather than left behind the submodule: a program
# that reads a keystroke has to be able to say `K_LEFT` without knowing where it
# lives.
export Keys
export K_BASE, K_LEFT, K_RIGHT, K_UP, K_DOWN, K_DEL, K_HOME, K_END, K_PGUP,
       K_PGDN, K_INS, K_NONE, printable, keychar, keycode, unmodified
export K_SHIFT, K_ALT, K_CTRL, K_META, K_MODS
export K_F1, K_F2, K_F3, K_F4, K_F5, K_F6, K_F7, K_F8, K_F9, K_F10, K_F11, K_F12,
       K_F13, K_F14, K_F15, K_F16, K_F17, K_F18, K_F19, K_F20
export C_A, C_B, C_D, C_E, C_F, C_G, C_K, C_N, C_O, C_P, C_R, C_S, C_T, C_U,
       C_W, C_Y

# Public and not exported: API, but a name a host is likely to have already -
# `render`, `text`, `move!` - or one it uses once, where it sets a widget up,
# rather than on every call. `import TermInput: render, handle!` where they are
# wanted. `public` is 1.11's, so it is parsed only where it exists.
@static if VERSION >= v"1.11.0-DEV.469"
    eval(Meta.parse("""public render, caret, field, handle!, text, paste!, click!, column,
        query, query!, selected, select!, chosen, matches, unspaced, doubled, DOUBLECLICK, WHEEL_ROWS,
        ACTIONS, oneline, notetext, drawfield, drawcursor, writerow, pinned, bufferrows, bufferspans, settext!,
        curline, move!,
        newline!, insertblock!, backspace!, deletechar!, killline!,
        killtostart!, deleteword!, killwordforward!, kill!, yank!, transpose!,
        wordstart, wordend, boxstyle, Box, BoxLine, BOXES, dialogbox, centred, CHROME,
        DIALOG_WIDTH, MDRow, copytext, MarkdownStyle, highlight, codemime,
        highlighted_lines,
        BG_QUERY, SCHEME_REPORT, BG_REPORT, FOCUS_REPORT, FENCE_QUERY, FENCE_REPORT, FENCE_PATIENCE, fence_in,
        HeldTerminal,
        Row, row, rowhead, rowtail, rowlines, rowwraplines, rowrstrip, rowvpad, overlaid,
        linked, verbatim, wrapspans, tablerows, misspelt, prose"""))
end

include("rows.jl")
include("keys.jl")
using .Keys

include("events.jl")
include("buffer.jl")
include("border.jl")
include("suspend.jl")
include("terminal.jl")
include("fence.jl")
include("reader.jl")
include("frame.jl")
include("scroll.jl")
include("spell.jl")
include("textarea.jl")
include("lineinput.jl")
include("choice.jl")
include("table.jl")
include("markdown.jl")

"""
    render(widget, w, h) -> Vector{Row}
    render(widget, w) -> Vector{Row}

The whole frame: `h` rows of exactly `w` display columns, each a [`Row`](@ref)
in the faces of [`CHROME`](@ref), for [`frame_bytes`](@ref) to write. Pure -
the same widget and the same size give the same rows - bar that a `Choice`
notes where it put its rows, for [`click!`](@ref).

Without `h`, the widget at its own height: the box and the hint under it and
no blank rows round them, each row still `w` columns - for a widget drawn
under the cursor rather than on a screen of its own (`frame_bytes(rows;
inline = n)`). Its own height is every option of a `Choice` and every line
written in a `TextArea`, so a host with a screen to fit gives `h`.

Public and not exported, because `render` is a name a host is likely to have
already; `import TermInput: render` where it is not.
"""
render

"""
    caret(widget, w, h) -> Union{Nothing, Tuple{Int,Int}}
    caret(widget, w) -> Union{Nothing, Tuple{Int,Int}}

Where the terminal's own cursor goes in the frame `render(widget, w, h)` draws -
or `render(widget, w)`, without `h`: 1-based `(row, col)`, for
[`frame_bytes`](@ref) to put it and show it, or `nothing` when the widget has
nowhere for typing to go - a `Confirm`, a `Choice` with no `filter`, or a
`TextArea` that is not `focused`.

    write(stdout, frame_bytes(render(ta, w, h), "", caret(ta, w, h)))

The real cursor rather than a block drawn in reverse video, because a terminal
has one of them and it is the one the user set up: it blinks or does not, it is
the shape they chose, and it is where an input method opens and a screen reader
reads. A widget that draws one draws no block where it is, so a host that does
not pass it on shows no cursor at all. Any second mark - a `TextArea` beside
the thing that has the keys, a field a host draws with [`drawfield`](@ref) - is
a block in reverse video, since the cursor is spoken for.

The same layout as `render` and computed the same way, so it is right for the
frame drawn at the same size; a `TextArea` that scrolled to keep its cursor on
screen has scrolled by the time either is asked.
"""
caret

"""
    handle!(widget, key) -> Symbol

Hand one key code to a `TextArea`, a `LineInput` or a `Choice` - see
[`ACTIONS`](@ref) for what comes back, and `Keys` for the codes. A `Confirm`
has none: any key ends a question, so its key goes to [`answer`](@ref), which
says what it answered.

Public and not exported, for the same reason as [`render`](@ref).
"""
handle!

"""
    text(widget) -> String

What is written, exactly as it is written. [`submission`](@ref) is the same with
the whitespace round it taken off, which is usually what a host wants when it
decides the widget is finished.

Public and not exported, for the same reason as [`render`](@ref).
"""
text

end # module TermInput
