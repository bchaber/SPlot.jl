@inline _fwd(scale::Symbol, v::Real) =
    scale === :log10 ? (v > 0 ? log10(Float64(v)) : NaN) : Float64(v)
_gfmt(v::Float64) = Printf.format(Printf.Format("%g"), v)

function _log_ticks(lo::Float64, hi::Float64)
    k0 = ceil(Int, log10(lo) - 1e-9)
    k1 = floor(Int, log10(hi) + 1e-9)
    k1 - k0 >= 1 || return nothing
    step = max(1, round(Int, nicenum((k1 - k0 + 1) / 6, true)))
    return [exp10(Float64(k)) for k in k0:step:k1]
end

function _axis_ticks(scale::Symbol, lo::Float64, hi::Float64, n::Integer)
    if scale === :log10
        t = _log_ticks(lo, hi)
        t !== nothing && return t, [_gfmt(v) for v in t]
    end
    step, ticks = nice_ticks(lo, hi, n)
    return ticks, [tick_label(v, step) for v in ticks]
end

function xscale!(fig::Figure, s::Symbol)
    s in (:linear, :log10) ||
        throw(ArgumentError("scale must be :linear or :log10 (got :$s)"))
    fig.xscale = s
    return fig
end
function yscale!(fig::Figure, s::Symbol)
    s in (:linear, :log10) ||
        throw(ArgumentError("scale must be :linear or :log10 (got :$s)"))
    fig.yscale = s
    return fig
end

semilogx(args...; kw...) = plot!(Figure(xscale=:log10), args...; kw...)
semilogy(args...; kw...) = plot!(Figure(yscale=:log10), args...; kw...)
loglog(args...; kw...) = plot!(Figure(xscale=:log10, yscale=:log10), args...; kw...)