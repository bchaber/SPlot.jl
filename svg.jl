_svg_hex(c::RGBf) = string("#",
    string(round(UInt8, clamp(c.r, 0.0, 1.0) * 255), base=16, pad=2),
    string(round(UInt8, clamp(c.g, 0.0, 1.0) * 255), base=16, pad=2),
    string(round(UInt8, clamp(c.b, 0.0, 1.0) * 255), base=16, pad=2))

_svg_esc(s::AbstractString) =
    replace(replace(replace(s, "&" => "&amp;"), "<" => "&lt;"), ">" => "&gt;")

function _n(x::Real)
    v = round(Float64(x); digits=2)
    return v == round(v) ? string(round(Int, v)) : string(v)
end

function _svg_dash(style::Symbol, lw::Real)
    style === :solid && return ""
    pat = LINESTYLES[style] .* max(Float64(lw), 1.0)
    return string(" stroke-dasharray=\"", join(map(_n, pat), ","), "\"")
end

function _svg_line(io::IO, x1::Real, y1::Real, x2::Real, y2::Real, col::RGBf;
                   lw::Real=1.0, style::Symbol=:solid)
    println(io, "<line x1=\"", _n(x1), "\" y1=\"", _n(y1),
            "\" x2=\"", _n(x2), "\" y2=\"", _n(y2),
            "\" stroke=\"", _svg_hex(col), "\" stroke-width=\"", _n(lw),
            "\" stroke-linecap=\"round\"", _svg_dash(style, lw), "/>")
end

function _svg_tick_text(io::IO, scale::Symbol, v::Float64, lab::AbstractString,
                        x::Real, y::Real; size::Real, anchor::Symbol=:start)
    if scale === :log10 && v > 0
        k = round(Int, log10(v))
        if isapprox(v, exp10(k); rtol=1e-9)
            a = anchor === :middle ? "middle" : anchor === :end ? "end" : "start"
            println(io, "<text x=\"", _n(x), "\" y=\"", _n(y),
                    "\" font-family=\"DejaVu Sans Mono, Menlo, Consolas, monospace\"",
                    " font-size=\"", _n(size), "\" fill=\"", _svg_hex(FRAME_COLOR),
                    "\" text-anchor=\"", a, "\">10<tspan dy=\"", _n(-0.45 * size),
                    "\" font-size=\"", _n(0.7 * size), "\">", k, "</tspan></text>")
            return
        end
    end
    _svg_text(io, lab, x, y; size=size, anchor=anchor)
end

function _svg_text(io::IO, s::AbstractString, x::Real, y::Real;
                   size::Real, color::RGBf=FRAME_COLOR,
                   anchor::Symbol=:start, rotate::Bool=false)
    a = anchor === :middle ? "middle" : anchor === :end ? "end" : "start"
    tr = rotate ? string(" transform=\"rotate(-90 ", _n(x), " ", _n(y), ")\"") : ""
    println(io, "<text x=\"", _n(x), "\" y=\"", _n(y),
            "\" font-family=\"DejaVu Sans Mono, Menlo, Consolas, monospace\"",
            " font-size=\"", _n(size), "\" fill=\"", _svg_hex(color),
            "\" text-anchor=\"", a, "\"", tr, ">", _svg_esc(s), "</text>")
end

function vectorize(fig::Figure, io::IO)
    L = _layout(fig)
    fs, ts, ch = L.fs, L.ts, L.ch
    pad, ticklen = L.pad, L.ticklen
    left, top, x2, y2 = L.left, L.top, L.x2, L.y2
    plotw, ploth = L.plotw, L.ploth
    tx, ty = L.tx, L.ty
    FS, TS = 10 * fs, 10 * ts       # SVG font sizes (see docstring)

    println(io, "<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
    println(io, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"", L.W,
            "\" height=\"", L.H, "\" viewBox=\"0 0 ", L.W, " ", L.H, "\">")
    println(io, "<rect width=\"", L.W, "\" height=\"", L.H, "\" fill=\"",
            _svg_hex(fig.background), "\"/>")
    println(io, "<defs><clipPath id=\"plotarea\"><rect x=\"", left,
            "\" y=\"", top, "\" width=\"", plotw, "\" height=\"", ploth,
            "\"/></clipPath></defs>")

    # grid (under the data)
    if fig.grid
        for t in L.xticks
            g = round(tx(t))
            _svg_line(io, g, top + 1, g, y2 - 1, GRID_COLOR)
        end
        for t in L.yticks
            g = round(ty(t))
            _svg_line(io, left + 1, g, x2 - 1, g, GRID_COLOR)
        end
    end

    # series, clipped to the plot area
    println(io, "<g clip-path=\"url(#plotarea)\">")
    for s in fig.series
        if s.kind === :line
            pts = String[]
            function flush_run()
                length(pts) >= 2 && println(io,
                    "<polyline fill=\"none\" points=\"", join(pts, " "),
                    "\" stroke=\"", _svg_hex(s.color),
                    "\" stroke-width=\"", _n(s.lw),
                    "\" stroke-linecap=\"round\" stroke-linejoin=\"round\"",
                    _svg_dash(s.linestyle, s.lw), "/>")
                empty!(pts)
            end
            for i in eachindex(s.x)          # non-drawable point splits the polyline
                px, py = tx(s.x[i]), ty(s.y[i])
                if isfinite(px) && isfinite(py)
                    push!(pts, string(_n(px), ",", _n(py)))
                else
                    flush_run()
                end
            end
            flush_run()
        elseif s.kind === :scatter
            for i in eachindex(s.x)
                px, py = tx(s.x[i]), ty(s.y[i])
                (isfinite(px) && isfinite(py)) || continue
                println(io, "<circle cx=\"", _n(px), "\" cy=\"",
                        _n(py), "\" r=\"", _n(s.markersize),
                        "\" fill=\"", _svg_hex(s.color), "\"/>")
            end
        elseif s.kind === :hline
            for v in s.y
                g = ty(v)
                isfinite(g) || continue
                _svg_line(io, left + 1, g, x2 - 1, g, s.color;
                          lw=s.lw, style=s.linestyle)
            end
        else # :vline
            for v in s.x
                g = tx(v)
                isfinite(g) || continue
                _svg_line(io, g, top + 1, g, y2 - 1, s.color;
                          lw=s.lw, style=s.linestyle)
            end
        end
    end
    println(io, "</g>")

    # frame, ticks, labels (on top of the data)
    println(io, "<rect x=\"", left, "\" y=\"", top, "\" width=\"", plotw,
            "\" height=\"", ploth, "\" fill=\"none\" stroke=\"",
            _svg_hex(FRAME_COLOR), "\" stroke-width=\"1\"/>")
    for (t, lab) in zip(L.xticks, L.xlabels)
        g = round(tx(t))
        _svg_line(io, g, y2, g, y2 + ticklen, FRAME_COLOR)
        w = text_width(lab, fs)
        gx = clamp(g, 2 + w / 2, L.W - 2 - w / 2)   # keep label on the canvas
        # _svg_text(io, lab, gx, y2 + ticklen + pad + 0.7 * FS;
        #           size=FS, anchor=:middle)
        _svg_tick_text(io, fig.xscale, t, lab, gx, y2 + ticklen + pad + 0.7 * FS;
                       size=FS, anchor=:middle)
    end
    for (t, lab) in zip(L.yticks, L.ylabels)
        g = round(ty(t))
        _svg_line(io, left - ticklen, g, left, g, FRAME_COLOR)
        # _svg_text(io, lab, left - ticklen - pad, g + 0.35 * FS;
        #           size=FS, anchor=:end)
        _svg_tick_text(io, fig.yscale, t, lab, left - ticklen - pad, g + 0.35 * FS;
                       size=FS, anchor=:end)
    end
    isempty(fig.title) || _svg_text(io, fig.title, left + plotw / 2,
        max(2, (top - GLYPH_H * ts) ÷ 2) + 0.7 * TS; size=TS, anchor=:middle)
    isempty(fig.xlabel) || _svg_text(io, fig.xlabel, left + plotw / 2,
        y2 + ticklen + pad + ch + pad + 0.7 * FS; size=FS, anchor=:middle)
    isempty(fig.ylabel) || _svg_text(io, fig.ylabel, pad + 0.7 * FS,
        top + ploth / 2; size=FS, anchor=:middle, rotate=true)

    # legend (same geometry as the raster backend)
    entries = [s for s in fig.series if !isempty(s.label)]
    if fig.legend && !isempty(entries)
        sample = 22
        rowh = ch + 6
        boxw = maximum(text_width(s.label, fs) for s in entries) + sample + 18
        boxh = rowh * length(entries) + 6
        bx2 = x2 - 10
        bx1 = bx2 - boxw
        by1 = top + 10
        println(io, "<rect x=\"", bx1, "\" y=\"", by1, "\" width=\"", boxw,
                "\" height=\"", boxh,
                "\" fill=\"#ffffff\" fill-opacity=\"0.85\" stroke=\"",
                _svg_hex(LEGEND_EDGE), "\"/>")
        for (k, s) in enumerate(entries)
            cy = by1 + 3 + (k - 1) * rowh + rowh ÷ 2
            if s.kind === :scatter
                println(io, "<circle cx=\"", _n(bx1 + 6 + sample / 2),
                        "\" cy=\"", cy, "\" r=\"", _n(s.markersize),
                        "\" fill=\"", _svg_hex(s.color), "\"/>")
            else
                _svg_line(io, bx1 + 6, cy, bx1 + 6 + sample, cy, s.color;
                          lw=s.lw, style=s.linestyle)
            end
            _svg_text(io, s.label, bx1 + 6 + sample + 6, cy + 0.35 * FS;
                      size=FS)
        end
    end

    println(io, "</svg>")
    return io
end

function save_svg(fig::Figure, path::AbstractString)
    open(io -> vectorize(fig, io), path, "w")
    return path
end
