function save_ppm(fig::Figure, path::AbstractString)
    cv = rasterize(fig)
    h, w = size(cv.px)
    open(path, "w") do io
        write(io, "P6\n$w $h\n255\n")
        buf = Vector{UInt8}(undef, 3 * w * h)
        k = 1
        for y in 1:h, x in 1:w
            p = cv.px[y, x]
            buf[k]     = round(UInt8, clamp(p.r, 0.0, 1.0) * 255)
            buf[k + 1] = round(UInt8, clamp(p.g, 0.0, 1.0) * 255)
            buf[k + 2] = round(UInt8, clamp(p.b, 0.0, 1.0) * 255)
            k += 3
        end
        write(io, buf)
    end
    return path
end