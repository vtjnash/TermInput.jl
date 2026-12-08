# One line of text, asked for in a box.
#
# The same editing model as the text area with the line-splitting keys left out,
# which is what makes the two agree about `^w` and alt-backspace without anybody
# having to keep two tables in step.
#
# A widget and not a `readline`, because a TUI holds the terminal in raw mode
# for the whole of its run: anything that wants a line of input has to go
# through the host's own event stream rather than reaching for stdin, and a
# program that reached for stdin here would race its own reader task for the
# keystrokes.

"""
    LineInput

Ask for one line of text.

    li = LineInput("Snooze until", "a date, or a number of days")
    write(stdout, frame_bytes(render(li, 80, 24)))
    if handle!(li, key) === :unhandled     # not an edit, so it is yours
        key in (13, 10) && accept(submission(li))
    end

`↵` is not bound, which is the one place this differs from [`TextArea`](@ref)
for a reason other than the second line: there it splits the line, and here
there is no line to split, so it comes back like every other key the widget has
no edit for. What it *means* - accept, or accept-unless-empty, or nothing - is
the host's, the same as everywhere else.
"""
mutable struct LineInput
    title::Row
    note::Row
    buf::TextBuffer
    status::String
    hint::String
    maxwidth::Int
end

"""
    LINEINPUT_HINT

The key hints under a line input: the keys it actually owns, and no others.

How to accept and how to give up are not here because they are not the widget's
- a host that has bound them has to say so, which is what `hint` is for.
"""
const LINEINPUT_HINT = "^w word · ^a/^e line · ^y yank"

"""
    LineInput(title, note = ""; initial = "", hint = LINEINPUT_HINT,
              maxwidth = DIALOG_WIDTH)

A field titled `title` - a string, or a [`Row`](@ref) whose faces are kept
under the title's weight - with `note` - what the answer is for, or what shape
it takes: a string, or a vector of rows, see [`notetext`](@ref) - drawn quietly
between the title and the field.

  * `initial`  what the field starts with, the cursor after it: a value that is
               usually a small edit of something the host already knows is
               faster to correct than to type. As one line, see [`oneline`](@ref)
  * `hint`     the key hints under the box; how to accept and how to give up
               are the host's, and a host that has bound them says so here
  * `maxwidth` the widest the box is drawn, however wide the screen

`status`, a line shown instead of the hint until the next key, and `hint` are
fields a host may set afterwards, as on a [`TextArea`](@ref).
"""
LineInput(title, note = ""; initial::AbstractString = "",
          hint::AbstractString = LINEINPUT_HINT, maxwidth::Int = DIALOG_WIDTH) =
    LineInput(row(title), notetext(note), TextBuffer(oneline(initial)), "",
              String(hint), maxwidth)

"""
    oneline(s) -> String

Whatever arrived, as one line: each line break - `\\r\\n`, `\\r` or `\\n` - a
space. A newline in a one-row field is not a character to draw: the frame is
clamped by *element*, so one element holding a newline prints as two rows, the
screen scrolls, and every mouse report after it names a row that has moved.
"""
oneline(s::AbstractString) = replace(replace(String(s), "\r\n" => " "), '\n' => ' ', '\r' => ' ')

text(v::LineInput) = text(v.buf)

"""
    paste!(v::LineInput, s) -> LineInput

A paste, as one line: the line breaks inside it become spaces, the one it
ends on - a copied line nearly always carries it - goes, and nothing that is
not a character is kept. A tab too, which a `TextArea` keeps: in one row of a
field it is a jump of columns the field does not draw, and nothing a question
on one line is asking for.
"""
paste!(v::LineInput, s::AbstractString) =
    (paste!(v.buf, filter(!iscntrl, oneline(rstrip(String(s), ('\r', '\n'))))); v)
isblank(v::LineInput) = isblank(v.buf)

"""
    column(v::LineInput) -> Int

Where the cursor is, as a character column in the line: 1 is before the first
character. With [`text`](@ref), what a host that draws the field itself hands
[`field`](@ref).
"""
column(v::LineInput) = v.buf.col

render(v::LineInput, w::Int, h::Int) = first(framed(v, w, h))
caret(v::LineInput, w::Int, h::Int) = last(framed(v, w, h))
render(v::LineInput, w::Int) = first(framed(v, w, nothing))
caret(v::LineInput, w::Int) = last(framed(v, w, nothing))

function framed(v::LineInput, w::Int, h::Union{Nothing,Int})
    b = dialogbox(w; width = v.maxwidth)
    line = curline(v.buf)
    out = Row[b.top(), b.row(v.title, b.chrome.strong), b.row("")]
    for l in rowwraplines(v.note, b.iw; hang = true)
        push!(out, b.row(l, b.chrome.quiet))
    end
    f, fc = field(line, v.buf.col, b.iw - 2)
    push!(out, b.row(rowcat("> ", f)))
    k = length(out)
    push!(out, b.foot())
    push!(out, b.hint(isempty(v.status) ? v.hint : v.status))
    (centred(out, w, h), centredat(out, k, 2 + fc, b, w, h))
end

"""
    handle!(v::LineInput, k) -> Symbol

Hand one key code to the line input. See [`ACTIONS`](@ref) for what comes back.

The same keys as [`TextArea`](@ref) less the ones that need a second line: `↵`
has no line to split, and `^p`/`^n` have no line to move to. There is no history
here for them to walk either, which is what readline gives them, so all of them
are handed back for a host that has somewhere to go.
"""
function handle!(v::LineInput, k::Int)
    v.status = ""
    b = v.buf
    # The word's chords first, and then every other modifier on a named key
    # is the key alone.
    if k in (K_ALT | 127, K_ALT | 8)
        deleteword!(b; alnum = true)
    elseif k == K_ALT | Int('d') || byword(k, K_DEL)
        killwordforward!(b)
    elseif k == K_ALT | Int('b') || byword(k, K_LEFT)
        move!(b, :wordleft)
    elseif k == K_ALT | Int('f') || byword(k, K_RIGHT)
        move!(b, :wordright)
    elseif (k = unmodified(k)) in (127, 8)
        backspace!(b)
    elseif k in (K_DEL, C_D)
        deletechar!(b)
    elseif k == C_U
        killtostart!(b)
    elseif k == C_W
        deleteword!(b; alnum = false)
    elseif k == C_K
        killline!(b)
    elseif k == C_Y
        yank!(b)
    elseif k == C_T
        transpose!(b)
    elseif k in (C_A, K_HOME)
        move!(b, :home)
    elseif k in (C_E, K_END)
        move!(b, :end)
    elseif k in (K_LEFT, C_B)
        move!(b, :left)
    elseif k in (K_RIGHT, C_F)
        move!(b, :right)
    elseif printable(k)
        insert!(b, keychar(k))
    else
        return :unhandled
    end
    :ok
end
