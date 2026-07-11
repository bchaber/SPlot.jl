_is_tty(io::IO) = io isa Base.TTY
_is_tty(io::IOContext) = _is_tty(io.io)

function _kitty_available(io::IO)
    _is_tty(io) || return false
    term = lowercase(get(ENV, "TERM", ""))
    prog = lowercase(get(ENV, "TERM_PROGRAM", ""))
    return occursin("kitty", term) || occursin("ghostty", term) ||
           haskey(ENV, "KITTY_WINDOW_ID") || haskey(ENV, "KITTY_PID") ||
           prog == "wezterm" || prog == "ghostty"
end

function _show_kitty(cv::Canvas, io::IO)
    h, w = size(cv.px)
    data = Vector{UInt8}(undef, 3 * w * h)
    k = 1
    for y in 1:h, x in 1:w
        p = cv.px[y, x]
        data[k + 0] = round(UInt8, clamp(p.r, 0.0, 1.0) * 255)
        data[k + 1] = round(UInt8, clamp(p.g, 0.0, 1.0) * 255)
        data[k + 2] = round(UInt8, clamp(p.b, 0.0, 1.0) * 255)
        k += 3
    end
    payload = base64encode(data)
    n = ncodeunits(payload)
    i = 1
    first = true
    while i <= n
        j = min(i + 4096 - 1, n)
        m = j == n ? 0 : 1
        if first
            print(io, "\e_Ga=T,f=24,s=", w, ",v=", h, ",m=", m, ";")
            first = false
        else
            print(io, "\e_Gm=", m, ";")
        end
        print(io, SubString(payload, i, j))
        print(io, "\e\\")
        i = j + 1
    end
    println(io)
    return nothing
end

function _boxavg(cv::Canvas, i::Int, j::Int, pw::Int, ph::Int)
    H, W = size(cv.px)
    x0 = (i - 1) * W ÷ pw + 1
    x1 = max(x0, i * W ÷ pw)
    y0 = (j - 1) * H ÷ ph + 1
    y1 = max(y0, j * H ÷ ph)
    r = g = b = 0.0
    n = 0
    for y in y0:y1, x in x0:x1
        p = cv.px[y, x]
        r += p.r
        g += p.g
        b += p.b
        n += 1
    end
    return RGBf(r / n, g / n, b / n)
end

function _show_blocks(cv::Canvas, io::IO; width::Integer=0)
    H, W = size(cv.px)
    cols = width > 0 ? Int(width) :
        (try displaysize(io)[2] - 1 catch; 80 end)
    cols = clamp(cols, 4, W)            # never upscale past native pixels
    rows = max(1, round(Int, H * cols / W / 2))
    pw, ph = cols, 2 * rows
    to255(v) = round(Int, clamp(v, 0.0, 1.0) * 255)
    for j in 1:rows
        lastfg = lastbg = (-1, -1, -1)
        for i in 1:pw
            t = _boxavg(cv, i, 2j - 1, pw, ph)
            b = _boxavg(cv, i, 2j, pw, ph)
            fg = (to255(t.r), to255(t.g), to255(t.b))
            bg = (to255(b.r), to255(b.g), to255(b.b))
            if fg != lastfg
                print(io, "\e[38;2;", fg[1], ";", fg[2], ";", fg[3], "m")
                lastfg = fg
            end
            if bg != lastbg
                print(io, "\e[48;2;", bg[1], ";", bg[2], ";", bg[3], "m")
                lastbg = bg
            end
            print(io, '\u2580')
        end
        print(io, "\e[0m\n")            # reset colors at end of each row
    end
    return nothing
end

function showtty(cv::Canvas; io::IO=stdout, graphics::Symbol=:auto,
                       width::Integer=0)
    graphics in (:auto, :kitty, :blocks) ||
        throw(ArgumentError("graphics must be :auto, :kitty, or :blocks"))
    g = graphics === :auto ? (_kitty_available(io) ? :kitty : :blocks) : graphics
    g === :kitty ? _show_kitty(cv, io) : _show_blocks(cv, io; width=width)
    return nothing
end

showtty(fig::Figure; kw...) = showtty(rasterize(fig); kw...)