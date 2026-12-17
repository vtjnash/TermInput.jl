# Words a text area does not know, marked where they are written.
#
# Marking and nothing else: no suggestion, no replacement, no key. A word is
# known when one of the host's sets has it, and the sets are the host's -
# a dictionary it downloaded, the logins of the people it talks to, the
# words a user added - because which words are right is a fact about the
# writing and not about the widget. With no sets nothing is marked, so a
# host that has none pays nothing for this.
#
# What is prose is the markdown parser's. The stdlib's tree says what is text
# and what is a code span, a fence, a link's url or a tag, as GitHub reads
# them - but not where any of it was written, since it keeps no positions. So
# the tree is walked in document order against the source, each piece of it
# searched for from where the last one ended: a word of prose is found and
# kept, and everything else is found and stepped over. In order, a word in a
# code span before the same word in a sentence is passed over as the span,
# and a piece that cannot be found - an escape, an entity - is left unmarked
# rather than guessed at. What no parser marks is left to the word itself: a
# bare url, a path, an address, a `:shortcode:`, a name with a digit or an
# `_` in it.

import Markdown

"""
    prose(lines) -> Vector{Vector{UnitRange{Int}}}

For each of `lines`, read together as GitHub-flavoured markdown, the words of
prose in it, as ranges of **character** indices into the line - what a cursor
counts in, and what survives the text area's wrap, which cuts by characters.
A word is a run of letters, with an apostrophe inside it allowed, so `don't` is
one word and `well-known` two; one after `@` is a login, hyphens and all.

Not here: the words of code blocks, code spans, links' urls, HTML tags and
maths; a url, a path or a dotted name (`src/parse.jl`, `e.g`), an address or a
`:shortcode:` in the text; a word with a digit or an `_` in it, which is
somebody's name for a thing; and a letter alone.

The expensive half of [`misspelt`](@ref), a parse of the whole text, which a
`TextArea` keeps until the text changes.
"""
function prose(lines::AbstractVector{<:AbstractString})
    out = Vector{UnitRange{Int}}[UnitRange{Int}[] for _ in lines]
    text = parsable(lines)
    md = try
        Markdown.parse(text; flavor = :github)
    catch
        return out              # a parser that throws marks nothing
    end
    w = Walk(text, 1, UnitRange{Int}[])
    walk!(w, md)
    # Byte ranges of the whole text, as character ranges of its lines.
    starts = Int[1]
    for i in eachindex(text)
        text[i] == '\n' && push!(starts, i + 1)
    end
    for r in w.words
        l = searchsortedlast(starts, first(r))
        c = length(text, starts[l], prevind(text, first(r))) + 1
        push!(out[l], c:(c + length(text, first(r), last(r)) - 1))
    end
    out
end

"""`lines` as the text to parse: as written, but for what GitHub, after
CommonMark, reads differently from the stdlib.

- A fence that closes a code block with more backticks or tildes than opened
  it is written as the one that opened it. CommonMark closes a block on a fence
  at least as long, and the stdlib only on one as long - it reads on past it,
  and every line after as code.
- A link reference definition, `[label]: url "title"`, on a line of its own
  where a paragraph could begin, is left out. GitHub draws nothing for it,
  and the stdlib, which has no such thing, reads it as a paragraph's words.

Each is written over in spaces to its length, so that every other word is
where it was written - the walk finds words in this text, not the one typed -
and a word of a definition is not there to be found in place of one of
prose."""
function parsable(lines::AbstractVector{<:AbstractString})
    out = IOBuffer()
    fence = ""                          # the fence a block is open under
    open = false                        # a paragraph goes on to the next line
    for (i, l) in enumerate(lines)
        i > 1 && write(out, '\n')
        m = match(r"^( {0,3})(`{3,}|~{3,})\s*$", l)
        if !isempty(fence) && m !== nothing && m[2][1] == fence[1] &&
           length(m[2]) >= length(fence)
            write(out, m[1], fence, ' '^(ncodeunits(l) - ncodeunits(m[1]) - ncodeunits(fence)))
            fence = ""
            continue
        end
        if isempty(fence)
            if !open && occursin(REFDEF, l)
                write(out, ' '^ncodeunits(l))
                continue
            end
            o = match(r"^ {0,3}(`{3,}|~{3,})", l)
            o !== nothing && (fence = String(o[1]))
            open = isempty(fence) && !isempty(strip(l)) &&
                   !occursin(r"^ {0,3}#{1,6}(?:\s|$)", l)
        end
        write(out, l)
    end
    String(take!(out))
end

# A link reference definition on one line: a label (not a footnote's `^`), a
# destination, and perhaps a title.
const REFDEF = r"^ {0,3}\[(?!\^)(?:[^\]\\]|\\.)+\]:[ \t]*(?:<[^>]*>|\S+)(?:[ \t]+(?:\"[^\"]*\"|'[^']*'|\([^)]*\)))?[ \t]*$"

"""
    misspelt(lines, words) -> Vector{Vector{UnitRange{Int}}}

The words of [`prose`](@ref) in `lines` that no set in `words` holds. A word is
known as written, in lower case - the first word of a sentence, a word in
capitals - or without a possessive `'s`, with a typographer's apostrophe read as
a typist's. A login is asked of the same sets without its `@`. With no sets,
nothing is parsed and nothing is marked.
"""
function misspelt(lines::AbstractVector{<:AbstractString}, words::AbstractVector{<:AbstractSet{String}})
    isempty(words) && return Vector{UnitRange{Int}}[UnitRange{Int}[] for _ in lines]
    unknown(lines, prose(lines), words)
end

"The ranges of `ranges`, a `prose` of `lines`, whose word no set in `words` holds."
function unknown(lines::AbstractVector{<:AbstractString}, ranges::Vector{Vector{UnitRange{Int}}}, words)
    out = Vector{UnitRange{Int}}[UnitRange{Int}[] for _ in lines]
    for (i, rs) in enumerate(ranges)
        i > length(lines) && break
        l = String(lines[i])
        for r in rs
            last(r) > length(l) && continue
            w = SubString(l, nextind(l, 0, first(r)), nextind(l, 0, last(r)))
            known(startswith(w, '@') ? SubString(w, 2) : w, words) || push!(out[i], r)
        end
    end
    out
end

"""Where a walk of the tree has got to in the source: everything before `at`
is accounted for, and `words` are the byte ranges of the prose found so far."""
mutable struct Walk
    text::String
    at::Int
    words::Vector{UnitRange{Int}}
end

"""Find `s`, a piece of the tree that is not prose, and step over it - line by
line, since a code block's lines lose their indent in the tree."""
function skip!(w::Walk, s::AbstractString)
    for piece in split(s, '\n')
        p = strip(piece)
        isempty(p) && continue
        r = findnext(p, w.text, w.at)
        r === nothing || (w.at = nextind(w.text, last(r)))
    end
end

# What is not prose inside a piece the tree calls text: a url, an address, a
# path or a dotted name - `src/parse.jl`, `e.g`, `and/or` - which is two
# words only by accident, an `:emoji:`, and the label of a reference link,
# `[text][label]`, which the stdlib has no such thing as and GitHub does not
# draw.
const NOT_PROSE = r"\]\[[^\]\n]*\]|[A-Za-z][A-Za-z0-9+.-]*://\S*|[\w.+-]+@[\w-]+\.[\w.-]+|[\p{L}\p{N}_~-]+(?:[/.\\][\p{L}\p{N}_~-]+)+|:[a-z0-9_+-]+:"

# A word, or a login after `@`: letters, apostrophes inside, and digits and
# underscores so that a name with them in it is one token and skipped whole.
const WORD = r"(?<![\p{L}\p{N}_'’])@[\p{L}\p{N}_-]+|[\p{L}\p{M}\p{N}_]+(?:['’][\p{L}\p{M}\p{N}_]+)*"

"Part of a word, for where a word of prose begins and ends in the source."
wordchar(c::Char) = isletter(c) || isdigit(c) || c == '_' || ismark(c)
ismark(c::Char) = Base.Unicode.category_code(c) in
    (Base.Unicode.UTF8PROC_CATEGORY_MN, Base.Unicode.UTF8PROC_CATEGORY_MC)

"""Find each word of `s`, a piece of prose, in the source, and keep the ones
that are words to check. Every one found moves the walk on, kept or not."""
function prose!(w::Walk, s::AbstractString)
    skip = UnitRange{Int}[m.offset:(m.offset + ncodeunits(m.match) - 1) for m in eachmatch(NOT_PROSE, s)]
    for m in eachmatch(WORD, s)
        tok = m.match
        r = findword(w, tok)
        r === nothing && continue
        isempty(r) && continue                  # found, inside a name
        w.at = nextind(w.text, last(r))
        any(x -> m.offset in x, skip) && continue
        bare = startswith(tok, '@') ? SubString(tok, 2) : tok
        any(c -> isdigit(c) || c == '_', bare) && continue
        # One letter is a list's `a)`, a variable, an initial - never a typo
        # anyone would want pointed at.
        length(bare) < 2 && continue
        push!(w.words, r)
    end
end

"""The next place `tok` is written as a word of its own, from where the walk
is: not the middle of a longer word, which is searched past. Where it is
written against an `_` that joins it to more of a name - `parse_args`, which
the tree may have read as emphasis - the answer is empty, after the walk has
been moved past it: found, and not a word."""
function findword(w::Walk, tok::AbstractString)
    t = w.text
    from = w.at
    n = ncodeunits(t)
    at(i) = 1 <= i <= n ? t[i] : ' '
    while true
        r = findnext(tok, t, from)
        r === nothing && return nothing
        a, b = first(r), last(r)
        pa = a > 1 ? prevind(t, a) : 0
        nb = nextind(t, b)
        before, after = at(pa), at(nb)
        if (before != '_' && wordchar(before)) || (after != '_' && wordchar(after))
            from = nextind(t, a)
            continue
        end
        if (before == '_' && joined(t, pa, -1)) || (after == '_' && joined(t, nb, 1))
            w.at = nb
            return 1:0
        end
        return r
    end
end

"""Is there more of a name past the run of `_` at `i`, going the way `dir`
says: `parse_args`. A run with nothing past it is emphasis: `__bold__`."""
function joined(t::AbstractString, i::Int, dir::Int)
    while 1 <= i <= ncodeunits(t) && t[i] == '_'
        i = dir < 0 ? prevind(t, i) : nextind(t, i)
    end
    1 <= i <= ncodeunits(t) && wordchar(t[i])
end

walk!(w::Walk, s::AbstractString) = prose!(w, s)
walk!(w::Walk, xs::AbstractVector) = (foreach(x -> walk!(w, x), xs); nothing)
walk!(w::Walk, @nospecialize(x)) = nothing          # a rule, a line break, nothing
walk!(w::Walk, x::Markdown.MD) = walk!(w, x.content)
walk!(w::Walk, x::Markdown.Paragraph) = walk!(w, x.content)
walk!(w::Walk, x::Markdown.BlockQuote) = walk!(w, x.content)
walk!(w::Walk, x::Markdown.Header) = walk!(w, x.text)
walk!(w::Walk, x::Markdown.Bold) = walk!(w, x.text)
walk!(w::Walk, x::Markdown.Italic) = walk!(w, x.text)
walk!(w::Walk, x::Markdown.List) = walk!(w, x.items)
walk!(w::Walk, x::Markdown.Table) = walk!(w, x.rows)
walk!(w::Walk, x::Markdown.Link) = (walk!(w, x.text); skip!(w, x.url))
walk!(w::Walk, x::Markdown.Image) = (prose!(w, x.alt); skip!(w, x.url))
walk!(w::Walk, x::Markdown.Code) = (skip!(w, x.language); skip!(w, x.code))
walk!(w::Walk, x::Markdown.LaTeX) = skip!(w, x.formula)
walk!(w::Walk, x::Markdown.Footnote) = (skip!(w, x.id); walk!(w, x.text))
walk!(w::Walk, x::Markdown.Admonition) =
    (skip!(w, x.category); prose!(w, x.title); walk!(w, x.content))
@static if isdefined(Markdown, :Strikethrough)
    walk!(w::Walk, x::Markdown.Strikethrough) = walk!(w, x.text)
end
@static if isdefined(Markdown, :HTMLInline)
    walk!(w::Walk, x::Markdown.HTMLInline) = skip!(w, x.content)
end
@static if isdefined(Markdown, :HTMLBlock)
    # The tags are not prose and what is between them is: the words inside a
    # `<details>`, which GitHub draws. A tag's attributes may run on over
    # lines, so the block is read whole.
    function walk!(w::Walk, x::Markdown.HTMLBlock)
        s = join(x.content, '\n')
        at = 1
        for m in eachmatch(NOT_DRAWN, s)
            prose!(w, SubString(s, at, prevind(s, m.offset)))
            skip!(w, m.match)
            at = m.offset + ncodeunits(m.match)
        end
        prose!(w, SubString(s, at))
    end
end

# What in a block of html is not drawn as prose: a comment, a processing
# instruction, a CDATA section or declaration, everything inside a `<pre>`,
# `<script>`, `<style>` or `<textarea>`, and a tag. Each of these runs to the
# end of the block when it is never closed, as CommonMark reads them.
const NOT_DRAWN = r"<!--.*?(?:-->|\z)|<\?.*?(?:\?>|\z)|<!\[CDATA\[.*?(?:\]\]>|\z)|<![A-Za-z].*?(?:>|\z)|<(pre|script|style|textarea)\b.*?(?:</\1\s*>|\z)|</?[A-Za-z][^>]*>?"si

"""Is `w` in one of `words`: as written, in lower case, or without a
possessive `'s`, with a typographer's apostrophe read as a typist's."""
function known(w::AbstractString, words)
    w = replace(w, '’' => '\'')
    has(x) = any(set -> x in set, words)
    has(w) && return true
    lw = lowercase(w)
    lw != w && has(lw) && return true
    if endswith(lw, "'s")
        b = SubString(w, 1, prevind(w, lastindex(w), 2))
        return has(b) || has(lowercase(b))
    end
    false
end

"""
    marked(row, from, ranges, face) -> Row

`row` - a piece of a line that starts at the line's character `from` and holds
one character for each of the line's, as a text area draws it - with `face`
over the characters of `ranges` that fall in it. A word the wrap cut in two is
marked on both rows.
"""
function marked(r, from::Int, ranges::Vector{UnitRange{Int}}, face::Face)
    x = row(r)
    s = x.string
    n = length(s)
    for rg in ranges
        lo, hi = max(first(rg), from), min(last(rg), from + n - 1)
        lo > hi && continue
        a = nextind(s, 0, lo - from + 1)
        b = nextind(s, 0, hi - from + 1)
        x = overlaid(x, a:(nextind(s, b) - 1), face)
    end
    x
end
