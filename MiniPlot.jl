module MiniPlot
using  Printf
using  Base64
export Figure
export plot, plot!, scatter, scatter!, hline!, vline!
export title!, xlabel!, ylabel!, xlims!, ylims!, grid!, legend!
export savefig, showtty

include("font5x7.jl")

struct RGBf
    r::Float64
    g::Float64
    b::Float64
end

@inline blend(dst::RGBf, src::RGBf, a::Float64) =
    RGBf(dst.r + (src.r - dst.r) * a,
         dst.g + (src.g - dst.g) * a,
         dst.b + (src.b - dst.b) * a)

rgb255(r, g, b) = RGBf(r / 255, g / 255, b / 255)

const WHITE = RGBf(1, 1, 1)
const BLACK = RGBf(0, 0, 0)
const FRAME_COLOR  = RGBf(0.15, 0.15, 0.15)
const GRID_COLOR   = RGBf(0.87, 0.87, 0.87)
const LEGEND_EDGE  = RGBf(0.60, 0.60, 0.60)

const COLORS = Dict{Symbol,RGBf}(
    :black   => BLACK,
    :white   => WHITE,
    :red     => rgb255(214, 39, 40),
    :green   => rgb255(44, 160, 44),
    :blue    => rgb255(31, 119, 180),
    :orange  => rgb255(255, 127, 14),
    :purple  => rgb255(148, 103, 189),
    :brown   => rgb255(140, 86, 75),
    :pink    => rgb255(227, 119, 194),
    :gray    => rgb255(127, 127, 127),
    :olive   => rgb255(188, 189, 34),
    :cyan    => rgb255(23, 190, 207),
    :magenta => rgb255(255, 0, 255),
    :yellow  => rgb255(230, 200, 0),
)

const PALETTE = RGBf[
    rgb255( 31, 119, 180), rgb255(255, 127,  14), rgb255( 44, 160, 44),
    rgb255(214,  39,  40), rgb255(148, 103, 189), rgb255(140,  86, 75),
    rgb255(227, 119, 194), rgb255(127, 127, 127), rgb255(188, 189, 34),
    rgb255( 23, 190, 207),
]

resolve_color(c::RGBf) = c
resolve_color(c::NTuple{3,<:Integer}) = RGBf(c[1] / 255, c[2] / 255, c[3] / 255)
resolve_color(c::NTuple{3,<:Real}) =
    RGBf(clamp(c[1], 0, 1), clamp(c[2], 0, 1), clamp(c[3], 0, 1))
function resolve_color(c::Symbol)
    haskey(COLORS, c) || throw(ArgumentError(
        "unknown color :$c (known: $(join(sort(collect(keys(COLORS))), ", ")))"))
    return COLORS[c]
end

text_width(s::AbstractString, scale::Integer) =
    isempty(s) ? 0 : (GLYPH_ADV * length(s) - 1) * scale

mutable struct Canvas
    px::Matrix{RGBf}
    clip::NTuple{4,Int}
end

Canvas(w::Integer, h::Integer, bg::RGBf=WHITE) =
    Canvas(fill(bg, h, w), (1, 1, Int(w), Int(h)))

cwidth(cv::Canvas)  = size(cv.px, 2)
cheight(cv::Canvas) = size(cv.px, 1)

setclip!(cv::Canvas, x1, y1, x2, y2) =
    (cv.clip = (Int(x1), Int(y1), Int(x2), Int(y2)); cv)
resetclip!(cv::Canvas) = (cv.clip = (1, 1, cwidth(cv), cheight(cv)); cv)

@inline function putpx!(cv::Canvas, x::Int, y::Int, col::RGBf, a::Float64)
    a <= 0.0 && return nothing
    c = cv.clip
    (c[1] <= x <= c[3] && c[2] <= y <= c[4]) || return nothing
    cv.px[y, x] = a >= 1.0 ? col : blend(cv.px[y, x], col, a)
    return nothing
end

@inline function _seg_coverage(px, py, x0, y0, x1, y1, len2, hw)
    t = clamp(((px - x0) * (x1 - x0) + (py - y0) * (y1 - y0)) / len2, 0.0, 1.0)
    d = hypot(px - (x0 + t * (x1 - x0)), py - (y0 + t * (y1 - y0)))
    return clamp(hw + 0.5 - d, 0.0, 1.0)
end

function draw_line!(cv::Canvas, ax::Real, ay::Real, bx::Real, by::Real,
                    col::RGBf; lw::Real=1.0, alpha::Real=1.0)
    x0, y0, x1, y1 = Float64(ax), Float64(ay), Float64(bx), Float64(by)
    hw = max(Float64(lw), 0.1) / 2
    len2 = (x1 - x0)^2 + (y1 - y0)^2
    if len2 < 1e-12
        draw_disc!(cv, x0, y0, hw, col; alpha=alpha)
        return cv
    end
    pad = hw + 1.0
    cx1, cy1, cx2, cy2 = cv.clip
    if abs(x1 - x0) >= abs(y1 - y0)   # mostly horizontal: sweep columns
        if x0 > x1
            x0, x1 = x1, x0
            y0, y1 = y1, y0
        end
        m = (y1 - y0) / (x1 - x0)
        band = pad * sqrt(1 + m^2)
        for ix in max(floor(Int, x0 - pad), cx1):min(ceil(Int, x1 + pad), cx2)
            yc = y0 + m * (clamp(ix, x0, x1) - x0)
            for iy in max(floor(Int, yc - band), cy1):min(ceil(Int, yc + band), cy2)
                a = _seg_coverage(ix, iy, x0, y0, x1, y1, len2, hw)
                a > 0 && putpx!(cv, ix, iy, col, a * alpha)
            end
        end
    else                              # mostly vertical: sweep rows
        if y0 > y1
            x0, x1 = x1, x0
            y0, y1 = y1, y0
        end
        m = (x1 - x0) / (y1 - y0)
        band = pad * sqrt(1 + m^2)
        for iy in max(floor(Int, y0 - pad), cy1):min(ceil(Int, y1 + pad), cy2)
            xc = x0 + m * (clamp(iy, y0, y1) - y0)
            for ix in max(floor(Int, xc - band), cx1):min(ceil(Int, xc + band), cx2)
                a = _seg_coverage(ix, iy, x0, y0, x1, y1, len2, hw)
                a > 0 && putpx!(cv, ix, iy, col, a * alpha)
            end
        end
    end
    return cv
end

function draw_disc!(cv::Canvas, cx::Real, cy::Real, r::Real, col::RGBf;
                    alpha::Real=1.0)
    r = max(Float64(r), 0.5)
    kx1, ky1, kx2, ky2 = cv.clip
    for iy in max(floor(Int, cy - r - 1), ky1):min(ceil(Int, cy + r + 1), ky2)
        for ix in max(floor(Int, cx - r - 1), kx1):min(ceil(Int, cx + r + 1), kx2)
            a = clamp(r + 0.5 - hypot(ix - cx, iy - cy), 0.0, 1.0)
            a > 0 && putpx!(cv, ix, iy, col, a * alpha)
        end
    end
    return cv
end

function fill_rect!(cv::Canvas, x1::Integer, y1::Integer, x2::Integer,
                    y2::Integer, col::RGBf; alpha::Real=1.0)
    for iy in y1:y2, ix in x1:x2
        putpx!(cv, Int(ix), Int(iy), col, Float64(alpha))
    end
    return cv
end

function draw_rect!(cv::Canvas, x1, y1, x2, y2, col::RGBf)
    draw_line!(cv, x1, y1, x2, y1, col)
    draw_line!(cv, x1, y2, x2, y2, col)
    draw_line!(cv, x1, y1, x1, y2, col)
    draw_line!(cv, x2, y1, x2, y2, col)
    return cv
end

const LINESTYLES = Dict{Symbol,Vector{Float64}}(
    :dash    => [6.0, 3.50],
    :dot     => [1.0, 2.75],
    :dashdot => [6.0, 3.00, 1.0, 3.0],
)

function _check_linestyle(style::Symbol)
    (style === :solid || haskey(LINESTYLES, style)) || throw(ArgumentError(
        "unknown linestyle :$style (use :solid, :dash, :dot, or :dashdot)"))
    return style
end

function draw_dashed_line!(cv::Canvas, ax::Real, ay::Real, bx::Real, by::Real,
                           col::RGBf; lw::Real=1.0,
                           pattern::Vector{Float64}, phase::Real=0.0)
    x0, y0, x1, y1 = Float64(ax), Float64(ay), Float64(bx), Float64(by)
    L = hypot(x1 - x0, y1 - y0)
    L < 1e-9 && return Float64(phase)
    ux, uy = (x1 - x0) / L, (y1 - y0) / L
    T = sum(pattern)
    k, rem = 1, mod(Float64(phase), T)   # pattern element and offset into it
    while rem >= pattern[k]
        rem -= pattern[k]
        k = mod1(k + 1, length(pattern))
    end
    s = 0.0
    while s < L - 1e-9
        seg = min(pattern[k] - rem, L - s)
        isodd(k) && draw_line!(cv, x0 + ux * s, y0 + uy * s,
                               x0 + ux * (s + seg), y0 + uy * (s + seg),
                               col; lw=lw)
        s += seg
        rem += seg
        if rem >= pattern[k] - 1e-9
            rem = 0.0
            k = mod1(k + 1, length(pattern))
        end
    end
    return mod(Float64(phase) + L, T)
end

function _styled_line!(cv::Canvas, ax::Real, ay::Real, bx::Real, by::Real,
                       col::RGBf; lw::Real=1.0, linestyle::Symbol=:solid,
                       phase::Real=0.0)
    if linestyle === :solid
        draw_line!(cv, ax, ay, bx, by, col; lw=lw)
        return Float64(phase)
    end
    pattern = LINESTYLES[linestyle] .* max(Float64(lw), 1.0)
    return draw_dashed_line!(cv, ax, ay, bx, by, col;
                             lw=lw, pattern=pattern, phase=phase)
end

@inline function _glyph_base(ch::Char)
    code = Int(ch)
    (32 <= code <= 126) || (code = Int('?'))
    return (code - 32) * GLYPH_W
end

function draw_char!(cv::Canvas, ch::Char, x::Int, y::Int, scale::Int, col::RGBf)
    base = _glyph_base(ch)
    for gc in 0:GLYPH_W-1
        bits = FONT5x7[base + gc + 1]
        for gr in 0:GLYPH_H-1
            (bits >> gr) & 0x01 == 0x01 || continue
            for sy in 0:scale-1, sx in 0:scale-1
                putpx!(cv, x + gc * scale + sx, y + gr * scale + sy, col, 1.0)
            end
        end
    end
end

function draw_text!(cv::Canvas, s::AbstractString, x::Integer, y::Integer;
                    scale::Integer=1, color::RGBf=FRAME_COLOR,
                    halign::Symbol=:left, valign::Symbol=:top)
    x, y, scale = Int(x), Int(y), Int(scale)
    w, h = text_width(s, scale), GLYPH_H * scale
    halign === :center && (x -= w ÷ 2)
    halign === :right  && (x -= w)
    valign === :middle && (y -= h ÷ 2)
    valign === :bottom && (y -= h)
    for (i, ch) in enumerate(s)
        draw_char!(cv, ch, x + (i - 1) * GLYPH_ADV * scale, y, scale, color)
    end
    return cv
end

function draw_vtext!(cv::Canvas, s::AbstractString, x::Integer, ycenter::Integer;
                     scale::Integer=1, color::RGBf=FRAME_COLOR)
    x, scale = Int(x), Int(scale)
    len = (GLYPH_ADV * length(s) - 1) * scale
    ystart = Int(ycenter) + len ÷ 2
    for (i, ch) in enumerate(s)
        yi = ystart - (i - 1) * GLYPH_ADV * scale
        base = _glyph_base(ch)
        for gc in 0:GLYPH_W-1
            bits = FONT5x7[base + gc + 1]
            for gr in 0:GLYPH_H-1
                (bits >> gr) & 0x01 == 0x01 || continue
                for sy in 0:scale-1, sx in 0:scale-1
                    # rotate: glyph row -> +x, glyph column (advance) -> -y
                    putpx!(cv, x + gr * scale + sy, yi - gc * scale - sx, color, 1.0)
                end
            end
        end
    end
    return cv
end

function nicenum(x::Real, round_::Bool)
    (isfinite(x) && x > 0) || return 1.0
    e = floor(log10(Float64(x)))
    f = Float64(x) / exp10(e)
    nf = if round_
        f < 1.5 ? 1.0 : f < 3.0 ? 2.0 : f < 7.0 ? 5.0 : 10.0
    else
        f <= 1.0 ? 1.0 : f <= 2.0 ? 2.0 : f <= 5.0 ? 5.0 : 10.0
    end
    return nf * exp10(e)
end

function nice_ticks(lo::Float64, hi::Float64, n::Integer)
    step = nicenum(nicenum(hi - lo, false) / max(n - 1, 1), true)
    t0 = ceil(lo / step - 1e-9) * step
    ticks = Float64[]
    i = 0
    while i <= 1000
        t = t0 + i * step          # recompute from t0 to avoid FP accumulation
        t > hi + 1e-9 * step && break
        push!(ticks, t)
        i += 1
    end
    return step, ticks
end

function tick_decimals(step::Float64)
    nd = 0
    while nd < 10 && abs(step * exp10(nd) - round(step * exp10(nd))) > 1e-6
        nd += 1
    end
    return nd
end

function tick_label(v::Float64, step::Float64)
    abs(v) < step * 1e-6 && (v = 0.0)   # avoid "-0"
    if step >= 1e6 || step < 1e-4
        return Printf.format(Printf.Format("%g"), v)
    end
    return Printf.format(Printf.Format("%." * string(tick_decimals(step)) * "f"), v)
end

"Tick positions and labels for one axis, honoring its scale."
function _axis_ticks(scale::Symbol, lo::Float64, hi::Float64, n::Integer)
    if scale === :log10
        t = _log_ticks(lo, hi)
        t !== nothing && return t, [_gfmt(v) for v in t]
    end
    step, ticks = nice_ticks(lo, hi, n)
    return ticks, [tick_label(v, step) for v in ticks]
end

# ---------------------------------------------------------------------------
# Figure and user-facing API
# ---------------------------------------------------------------------------

struct Series
    x::Vector{Float64}
    y::Vector{Float64}
    kind::Symbol          # :line, :scatter, :hline, or :vline
    color::RGBf
    lw::Float64           # line width in pixels
    linestyle::Symbol     # :solid, :dash, :dot, or :dashdot
    markersize::Float64   # marker radius in pixels
    label::String
end

Base.@kwdef mutable struct Figure
    width::Int = 800
    height::Int = 600
    series::Vector{Series} = Series[]
    title::String = ""
    xlabel::String = ""
    ylabel::String = ""
    xlims::Union{Nothing,Tuple{Float64,Float64}} = nothing
    ylims::Union{Nothing,Tuple{Float64,Float64}} = nothing
    xscale::Symbol = :linear
    yscale::Symbol = :linear
    grid::Bool = true
    legend::Bool = true
    fontscale::Int = 2
    background::RGBf = WHITE
end

include("logscale.jl")

function plot!(fig::Figure, x::AbstractVector, y::AbstractVector;
               kind::Symbol=:line, color=nothing, lw::Real=1.5,
               linestyle::Symbol=:solid, markersize::Real=3.0,
               label::AbstractString="")
    length(x) == length(y) ||
        throw(ArgumentError("x and y must have the same length ($(length(x)) vs $(length(y)))"))
    kind in (:line, :scatter) ||
        throw(ArgumentError("kind must be :line or :scatter"))
    _check_linestyle(linestyle)
    col = color === nothing ?
        PALETTE[mod1(length(fig.series) + 1, length(PALETTE))] :
        resolve_color(color)
    push!(fig.series, Series(Float64.(collect(x)), Float64.(collect(y)),
                             kind, col, Float64(lw), linestyle,
                             Float64(markersize), String(label)))
    return fig
end

plot!(fig::Figure, y::AbstractVector; kw...) = plot!(fig, 1:length(y), y; kw...)
scatter!(fig::Figure, args...; kw...) = plot!(fig, args...; kind=:scatter, kw...)
plot(args...; kw...) = plot!(Figure(), args...; kw...)
scatter(args...; kw...) = scatter!(Figure(), args...; kw...)

function hline!(fig::Figure, ys::AbstractVector; color=nothing, lw::Real=1.5,
                linestyle::Symbol=:solid, label::AbstractString="")
    _check_linestyle(linestyle)
    col = color === nothing ?
        PALETTE[mod1(length(fig.series) + 1, length(PALETTE))] :
        resolve_color(color)
    push!(fig.series, Series(Float64[], Float64.(collect(ys)), :hline, col,
                             Float64(lw), linestyle, 3.0, String(label)))
    return fig
end
hline!(fig::Figure, y::Real; kw...) = hline!(fig, [y]; kw...)

function vline!(fig::Figure, xs::AbstractVector; color=nothing, lw::Real=1.5,
                linestyle::Symbol=:solid, label::AbstractString="")
    _check_linestyle(linestyle)
    col = color === nothing ?
        PALETTE[mod1(length(fig.series) + 1, length(PALETTE))] :
        resolve_color(color)
    push!(fig.series, Series(Float64.(collect(xs)), Float64[], :vline, col,
                             Float64(lw), linestyle, 3.0, String(label)))
    return fig
end
vline!(fig::Figure, x::Real; kw...) = vline!(fig, [x]; kw...)

title!(fig::Figure, s::AbstractString)  = (fig.title = String(s); fig)
xlabel!(fig::Figure, s::AbstractString) = (fig.xlabel = String(s); fig)
ylabel!(fig::Figure, s::AbstractString) = (fig.ylabel = String(s); fig)
xlims!(fig::Figure, lo::Real, hi::Real) = (fig.xlims = (Float64(lo), Float64(hi)); fig)
ylims!(fig::Figure, lo::Real, hi::Real) = (fig.ylims = (Float64(lo), Float64(hi)); fig)
grid!(fig::Figure, on::Bool=true)   = (fig.grid = on; fig)
legend!(fig::Figure, on::Bool=true) = (fig.legend = on; fig)

function _data_extents(series::Vector{Series}, xlog::Bool, ylog::Bool)
    xmn, xmx, ymn, ymx = Inf, -Inf, Inf, -Inf
    okx(v) = isfinite(v) && (!xlog || v > 0)
    oky(v) = isfinite(v) && (!ylog || v > 0)
    for s in series
        if s.kind === :hline
            for v in s.y
                oky(v) || continue
                ymn = min(ymn, v); ymx = max(ymx, v)
            end
        elseif s.kind === :vline
            for v in s.x
                okx(v) || continue
                xmn = min(xmn, v); xmx = max(xmx, v)
            end
        else
            for i in eachindex(s.x)
                xv, yv = s.x[i], s.y[i]
                (okx(xv) && oky(yv)) || continue
                xmn = min(xmn, xv); xmx = max(xmx, xv)
                ymn = min(ymn, yv); ymx = max(ymx, yv)
            end
        end
    end
    return xmn, xmx, ymn, ymx
end

function _axis_range(scale::Symbol, dlo::Float64, dhi::Float64,
                     user::Union{Nothing,Tuple{Float64,Float64}})
    if scale === :log10
        if user !== nothing
            lo, hi = minmax(user[1], user[2])
            lo > 0 || throw(ArgumentError(
                "limits on a log-scale axis must be positive (got $lo)"))
            lo == hi && return (lo / 2, hi * 2)
            return (lo, hi)
        end
        (isfinite(dlo) && isfinite(dhi) && dlo > 0) || return (0.1, 10.0)
        dlo == dhi && return (dlo / 10, dhi * 10)
        r = (dhi / dlo)^0.04
        return (dlo / r, dhi * r)
    end
    if user !== nothing
        lo, hi = minmax(user[1], user[2])
        lo == hi && return (lo - 0.5, hi + 0.5)
        return (lo, hi)
    end
    (isfinite(dlo) && isfinite(dhi)) || return (0.0, 1.0)   # empty figure
    if dlo == dhi
        d = dlo == 0 ? 1.0 : abs(dlo) * 0.5
        return (dlo - d, dhi + d)
    end
    pad = (dhi - dlo) * 0.04
    return (dlo - pad, dhi + pad)
end

function _layout(fig::Figure)
    W, H = fig.width, fig.height
    fs = max(1, fig.fontscale)      # tick/label font scale
    ts = fs + 1                     # title font scale
    ch = GLYPH_H * fs               # character height in pixels
    pad, ticklen = 4, 5

    # axis ranges and ticks (y first: its labels set the left margin)
    dxmn, dxmx, dymn, dymx = _data_extents(fig.series,
        fig.xscale === :log10, fig.yscale === :log10)
    xlo, xhi = _axis_range(fig.xscale, dxmn, dxmx, fig.xlims)
    ylo, yhi = _axis_range(fig.yscale, dymn, dymx, fig.ylims)

    top    = isempty(fig.title) ? 12 : GLYPH_H * ts + 14
    bottom = ticklen + pad + ch + (isempty(fig.xlabel) ? 0 : pad + ch) + 4
    right  = 12

    ny = clamp((H - top - bottom) ÷ 70, 3, 9)
    yticks, ylabels = _axis_ticks(fig.yscale, ylo, yhi, ny)
    maxyw = isempty(ylabels) ? 0 : maximum(text_width(l, fs) for l in ylabels)
    left = pad + (isempty(fig.ylabel) ? 0 : ch + pad) + maxyw + pad + ticklen + 2

    plotw, ploth = W - left - right, H - top - bottom
    (plotw > 10 && ploth > 10) ||
        error("figure too small for its decorations ($(W)x$(H))")

    nx = clamp(plotw ÷ 90, 3, 10)
    xticks, xlabels = _axis_ticks(fig.xscale, xlo, xhi, nx)

    x2, y2 = left + plotw, top + ploth
    xs, ys = fig.xscale, fig.yscale
    Lxlo, Lxhi = _fwd(xs, xlo), _fwd(xs, xhi)
    Lylo, Lyhi = _fwd(ys, ylo), _fwd(ys, yhi)
    sx, sy = plotw / (Lxhi - Lxlo), ploth / (Lyhi - Lylo)
    tx = v -> left + (_fwd(xs, v) - Lxlo) * sx
    ty = v -> top + ploth - (_fwd(ys, v) - Lylo) * sy

    return (W=W, H=H, fs=fs, ts=ts, ch=ch, pad=pad, ticklen=ticklen,
            left=left, top=top, x2=x2, y2=y2, plotw=plotw, ploth=ploth,
            xticks=xticks, xlabels=xlabels, yticks=yticks, ylabels=ylabels,
            tx=tx, ty=ty)
end

function rasterize(fig::Figure)
    L = _layout(fig)
    W, H = L.W, L.H
    fs, ts, ch = L.fs, L.ts, L.ch
    pad, ticklen = L.pad, L.ticklen
    left, top, x2, y2 = L.left, L.top, L.x2, L.y2
    plotw, ploth = L.plotw, L.ploth
    xticks, xlabels = L.xticks, L.xlabels
    yticks, ylabels = L.yticks, L.ylabels
    tx, ty = L.tx, L.ty
    cv = Canvas(W, H, fig.background)

    if fig.grid
        for t in xticks
            g = round(tx(t))
            draw_line!(cv, g, top + 1, g, y2 - 1, GRID_COLOR)
        end
        for t in yticks
            g = round(ty(t))
            draw_line!(cv, left + 1, g, x2 - 1, g, GRID_COLOR)
        end
    end

    setclip!(cv, left + 1, top + 1, x2 - 1, y2 - 1)
    for s in fig.series
        if s.kind === :line
            phase = 0.0   # dash phase flows along the whole polyline
            for i in 1:length(s.x)-1
                ax, ay = tx(s.x[i]), ty(s.y[i])
                bx, by = tx(s.x[i+1]), ty(s.y[i+1])
                (isfinite(ax) && isfinite(ay) &&
                 isfinite(bx) && isfinite(by)) || continue
                phase = _styled_line!(cv, ax, ay, bx, by, s.color;
                                      lw=s.lw, linestyle=s.linestyle,
                                      phase=phase)
            end
        elseif s.kind === :scatter
            for i in eachindex(s.x)
                cx, cy = tx(s.x[i]), ty(s.y[i])
                (isfinite(cx) && isfinite(cy)) || continue
                draw_disc!(cv, cx, cy, s.markersize, s.color)
            end
        elseif s.kind === :hline
            for v in s.y
                g = ty(v)
                isfinite(g) || continue
                _styled_line!(cv, left + 1, g, x2 - 1, g, s.color;
                              lw=s.lw, linestyle=s.linestyle)
            end
        else # :vline
            for v in s.x
                g = tx(v)
                isfinite(g) || continue
                _styled_line!(cv, g, top + 1, g, y2 - 1, s.color;
                              lw=s.lw, linestyle=s.linestyle)
            end
        end
    end
    resetclip!(cv)

    draw_rect!(cv, left, top, x2, y2, FRAME_COLOR)
    for (t, lab) in zip(xticks, xlabels)
        g = round(Int, tx(t))
        draw_line!(cv, g, y2, g, y2 + ticklen, FRAME_COLOR)
        w = text_width(lab, fs)
        xleft = clamp(g - w ÷ 2, 2, W - w - 2)   # keep labels on the canvas
        draw_text!(cv, lab, xleft, y2 + ticklen + pad; scale=fs)
    end
    for (t, lab) in zip(yticks, ylabels)
        g = round(Int, ty(t))
        draw_line!(cv, left - ticklen, g, left, g, FRAME_COLOR)
        draw_text!(cv, lab, left - ticklen - pad, g;
                   scale=fs, halign=:right, valign=:middle)
    end
    isempty(fig.title) || draw_text!(cv, fig.title, left + plotw ÷ 2,
        max(2, (top - GLYPH_H * ts) ÷ 2); scale=ts, halign=:center)
    isempty(fig.xlabel) || draw_text!(cv, fig.xlabel, left + plotw ÷ 2,
        y2 + ticklen + pad + ch + pad; scale=fs, halign=:center)
    isempty(fig.ylabel) || draw_vtext!(cv, fig.ylabel, pad, top + ploth ÷ 2;
        scale=fs)

    entries = [s for s in fig.series if !isempty(s.label)]
    if fig.legend && !isempty(entries)
        sample = 22
        rowh = ch + 6
        boxw = maximum(text_width(s.label, fs) for s in entries) + sample + 18
        boxh = rowh * length(entries) + 6
        bx2 = x2 - 10
        bx1 = bx2 - boxw
        by1 = top + 10
        fill_rect!(cv, bx1, by1, bx2, by1 + boxh, WHITE; alpha=0.85)
        draw_rect!(cv, bx1, by1, bx2, by1 + boxh, LEGEND_EDGE)
        for (k, s) in enumerate(entries)
            cy = by1 + 3 + (k - 1) * rowh + rowh ÷ 2
            if s.kind === :scatter
                draw_disc!(cv, bx1 + 6 + sample / 2, cy, s.markersize, s.color)
            else
                _styled_line!(cv, bx1 + 6, cy, bx1 + 6 + sample, cy, s.color;
                              lw=s.lw, linestyle=s.linestyle)
            end
            draw_text!(cv, s.label, bx1 + 6 + sample + 6, cy;
                       scale=fs, valign=:middle)
        end
    end

    return cv
end
include("ppm.jl")
include("svg.jl")
include("tty.jl")
function savefig(fig::Figure, path::AbstractString)
    lp = lowercase(path)
    endswith(lp, ".ppm") && return save_ppm(fig, path)
    endswith(lp, ".svg") && return save_svg(fig, path)
    throw(ArgumentError("unsupported extension (use .ppm or .svg): \"$path\""))
end
end # module MiniPlot
