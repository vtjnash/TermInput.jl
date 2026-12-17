# Words a text area does not know, marked where they are written.
#
# Marking and nothing else: no suggestion, no replacement, no key. A word is
# known when one of the host's sets has it, and the sets are the host's -
# a dictionary it downloaded, the logins of the people it talks to, the
# words a user added - because which words are right is a fact about the
# writing and not about the widget. With no sets nothing is marked, so a
# host that has none pays nothing for this.
#
# What is not prose is not checked: a code block, fenced or indented, a code
# span, a url, an emoji shortcode, and a word with a digit or an underscore
# in it, which is a name somebody gave something.

"""
    misspelt(lines, words) -> Vector{Vector{UnitRange{Int}}}

For each of `lines`, the words in it that no set in `words` holds, as ranges
of **character** indices into the line - what a cursor counts in, and what
survives the text area's wrap, which cuts by characters.

A word is a run of letters, with an apostrophe inside it allowed, so
`don't` is one word and `well-known` two. It is known as written, or in lower
case - the first word of a sentence, a word in capitals - or without a
possessive `'s`. One after `@` is a login, hyphens and all, asked of the same
sets as it is.

Skipped: the lines of a code block - fenced, or indented four columns after a
blank line - code spans, urls, `:shortcodes:`, and a word with a digit or an
`_` in it, which is somebody's name for a thing rather than a word.
"""
function misspelt(lines::AbstractVector{<:AbstractString}, words::AbstractVector{<:AbstractSet{String}})
    out = Vector{UnitRange{Int}}[UnitRange{Int}[] for _ in lines]
    isempty(words) && return out
    fence = ""                            # the fence a code block opened with
    prevblank = true
    incode = false                        # inside an indented block
    for (i, l) in enumerate(lines)
        s = String(l)
        m = match(r"^ {0,3}(`{3,}|~{3,})", s)
        if !isempty(fence)
            # Closed by a run of the same character at least as long.
            m !== nothing && m[1][1] == fence[1] && length(m[1]) >= length(fence) &&
                isempty(strip(s[m.offset + ncodeunits(m.match):end])) && (fence = "")
            prevblank = false
            continue
        elseif m !== nothing
            fence = String(m[1])
            prevblank = false
            continue
        end
        blank = isempty(strip(s))
        incode = !blank && (incode || prevblank) && occursin(r"^( {4}|\t)", s)
        prevblank = blank
        incode && continue
        out[i] = wordsof(s, words)
    end
    out
end

# Everything on one line that is not prose: a code span (a run of backticks
# to the same run), a url, an autolink, an `:emoji:`, an address, and a path
# or a dotted name - `src/parse.jl`, `e.g`, `and/or` - which is two words
# only by accident. Byte ranges into the line.
const NOT_PROSE = r"(`+).*?\1|[A-Za-z][A-Za-z0-9+.-]*://\S*|<[^>\s]*[:@][^>\s]*>|:[a-z0-9_+-]+:|[\w.+-]+@[\w-]+\.[\w.-]+|[\p{L}\p{N}_~-]+(?:[/.\\][\p{L}\p{N}_~-]+)+"

# A word, or a login after `@`: letters, apostrophes inside, and digits and
# underscores so that a name with them in it is one token and skipped whole.
const WORD = r"(?<![\p{L}\p{N}_'’])@[\p{L}\p{N}_-]+|[\p{L}\p{M}\p{N}_]+(?:['’][\p{L}\p{M}\p{N}_]+)*"

function wordsof(s::String, words)
    skip = UnitRange{Int}[m.offset:(m.offset + ncodeunits(m.match) - 1) for m in eachmatch(NOT_PROSE, s)]
    out = UnitRange{Int}[]
    for m in eachmatch(WORD, s)
        lo = m.offset
        any(r -> lo in r, skip) && continue
        w = m.match
        login = startswith(w, '@')
        login && (w = SubString(w, 2))
        any(c -> isdigit(c) || c == '_', w) && continue
        # One letter is a list's `a)`, a variable, an initial - never a typo
        # anyone would want pointed at.
        length(w) < 2 && continue
        known(w, words) && continue
        # Character indices, from the byte offset the match is at.
        c = length(s, 1, prevind(s, lo)) + 1
        push!(out, c:(c + length(m.match) - 1))
    end
    out
end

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
