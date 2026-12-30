// LoomGPU/Shader.swift
// The one shader, and one that blurs.

enum Shader {
    /// Places for pages of the atlas, of each kind.
    static let pages = 8, colorPages = 12
    /// How many films can be seen at once. Where textures have to be bound, there is only room for two of them.
    static let films = 8, boundFilms = 2

    /// Corners are cut off at the clip before there are any pixels, so that clips cost nothing and never split the draw.
    /// Distances are computed in pixels of the screen, so that edges are one pixel soft at any scale.
    ///
    /// What is painted already is read from the tile that is being worked on. So glass takes the light from behind it as it is,
    /// in eight bands, and nothing has to be copied. Only floating glass looks at a small, blurred picture of what is behind it.
    ///
    /// Textures are found by their addresses. Where there are none, as in simulators, they are bound: those with masks first.
    static func metal(isBound: Bool) -> String { (isBound ? "#define BOUND\n" : "") + source }

    private static let source: String = """
    #include <metal_stdlib>
    using namespace metal;

    enum { box, gradient, shadow, mask, distances, picture, glass, blend, symbol, film };

    struct Instance {
        short4 frame;          // left, top, right, bottom, in quarters of a pixel
        uchar4 color, other;
        ushort4 source;        // in the atlas: x, y, width, height
        ushort space;
        uchar kind, detail;
        ushort radius, blur;
    };
    struct Space { float2 offset; float scale, opacity; float4 clip; float radius, frost; float2 turn; };

    struct Films {
        float4 mixes[32];                // for each film, how its numbers become red, green and blue, and what light those are
    #ifndef BOUND
        texture2d<float> planes[24];     // brightness and both colours of each film
    #endif
    };
    struct Arguments {
        const device Instance* instances;
        const device Space* spaces;
        const device float4* light;      // the light, and tables that begin at `materials`, `panes` and so on
        float2 size;
        float grain;                     // pixels of the screen in one that is drawn
        uint materials, panes, meshes, signs, lines;
        constant Films* films;           // only if there are any
    #ifndef BOUND
        texture2d<half> masks[8];
        texture2d<half> colors[12];
        texture2d<half> frosts[3];
    #else
        ulong bound[29];
    #endif
    };

    struct Corner {
        float4 position [[position]];
        float2 at;                       // from the middle of a box, or in the atlas
        half4 color [[flat]];            // premultiplied
        half4 other [[flat]];
        float2 extent [[flat]];          // half of its size. For films, how much of them is in a pixel
        float4 shape [[flat]];           // radius, border or blur or height, scale, radius of the clip
        ushort2 which [[flat]];          // kind and page
        ushort space [[flat]];
        uint2 pane [[flat]];             // kind of glass, and its place among those that run together, from 1
    };

    // The shadow of glass: how far it reaches, and where it is, for a height.
    static float2 fall(float height, const device float4* light) { return -light[0].xy * height * 0.7; }

    vertex Corner loom_vertex(uint v [[vertex_id]], uint n [[instance_id]], constant Arguments& a [[buffer(0)]]) {
        const device Instance& i = a.instances[n];
        const device Space& s = a.spaces[i.space];
        float4 f = float4(i.frame) / 4;
        float2 unit = float2(v & 1, v >> 1), size = f.zw - f.xy;
        float blur = float(i.blur) / 4, grow = i.kind == shadow ? blur * 3 : i.kind <= gradient ? 0.5 / s.scale : 0;
        uint other4 = as_type<uint>(i.other);
        if (i.kind == glass) {
            grow = i.detail & 8 ? 0.5 / s.scale : blur * 2.6 + 1;
            if (other4 >> 16) { grow = max(grow, a.light[a.panes + ((other4 >> 16) - 1) * 5 + 1].y / s.scale + 1); }
        }
        if (i.kind == symbol) { grow = size.x * 0.2; }
        bool isTurned = s.turn.y != 0;
        float2 q = (f.xy + unit * size + (unit * 2 - 1) * grow) * s.scale;
        float2 p = s.offset + (isTurned ? float2(q.x * s.turn.x - q.y * s.turn.y, q.x * s.turn.y + q.y * s.turn.x) : q);
        // What is turned is cut off pixel by pixel.
        if (!isTurned) { p = clamp(p, s.clip.xy, max(s.clip.zw, s.clip.xy)); q = p - s.offset; }

        Corner c;
        c.position = float4(p.x / a.size.x * 2 - 1, 1 - p.y / a.size.y * 2, 0, 1);
        float2 inside = q / s.scale - f.xy;
        c.extent = size / 2;
        if ((i.kind == picture && i.other.x == 1) || (i.kind == film && (i.other.x & 4))) { inside.x = size.x - inside.x; }
        c.at = i.kind >= mask && i.kind <= picture ? float2(i.source.xy) + inside * float2(i.source.zw) / max(size, 0.01) : inside - c.extent;
        if (i.kind == film) {
            // From the corner of what is seen to that of what is stored.
            float2 u = (float2(i.source.xy) + inside * float2(i.source.zw) / max(size, 0.01)) / 65535, grain = float2(i.source.zw) / 65535 / max(size * s.scale, 0.01);
            uint turns = i.other.x & 3;
            c.at = turns == 1 ? float2(u.y, 1 - u.x) : turns == 2 ? 1 - u : turns == 3 ? float2(1 - u.y, u.x) : u;
            c.extent = turns & 1 ? grain.yx : grain;
        }
        half4 color = half4(i.color) / 255, other = half4(i.other) / 255;
        half opacity = s.opacity;
        c.color = half4(color.rgb * color.a, color.a) * opacity;
        c.other = half4(other.rgb * other.a, other.a) * opacity;
        float range = i.kind == distances ? as_type<float>(i.other) * s.scale : 0;
        c.shape = float4(min(float(i.radius) / 4, min(c.extent.x, c.extent.y)), i.kind == shadow || i.kind == glass ? blur : i.kind == distances ? range : float(i.detail) / 4, s.scale, isTurned ? max(s.radius, 0.01) : s.radius);
        c.which = ushort2(i.kind, i.kind >= mask ? i.detail : 0);
        c.pane = uint2(other4 & 0xFFFF, other4 >> 16);
        c.space = i.space;
        if (s.opacity <= 0) { c.position = float4(2, 2, 0, 1); }
        return c;
    }

    // How far a point is outside of a box, and which way its edge faces there.
    struct Edge { float d; float2 n; };

    // Corners as Apple draws them. A circle meets a straight line with a jump: all at once the edge is bent, and light that
    // runs along it stops there. This one bends slowly. It begins 1.53 radii before the corner, or later if there is no room, for each
    // side on its own, and lies up to 1.4 % of the radius inside of the circle. Up to a few millionths of the radius it is the
    // curve of `RoundedRectangle(style: .continuous)`: the middle as a polynomial, and the way there as the cubic it is, in two steps
    // of Newton's method. Farther inside than `depth`, nobody asks.
    static Edge edge(float2 p, float2 extent, float r, float depth) {
        float2 a = abs(p) - extent, q = a + r, side = select(float2(-1), float2(1), p >= 0);
        float d = length(max(q, 0)) + min(max(q.x, q.y), 0.0) - r;
        float2 n = max(q.x, q.y) > 0 ? normalize(max(q, 1e-4)) : q.x > q.y ? float2(1, 0) : float2(0, 1);
        if (r <= 0 || d < -depth || max(q.x, q.y) <= 0) { return { d, n * side }; }
        bool isSteep = q.x > q.y;
        float2 rooms = saturate((extent / r - 1) / 0.52866), u = (isSteep ? q.yx : q) / r;
        float room = isSteep ? rooms.y : rooms.x;
        if (u.x <= -0.52866 * room) { return { d, n * side }; }
        float2 h = normalize(float2(max(u.x, 0.0), u.y)), m;
        float w = (h.y - h.x) * 0.70710678, e;
        if (w < 0.39549) {
            float w2 = w * w, turn = (0.07562172 + 0.04472888 * w2) * w * (h.x + h.y) * -0.70710678;
            e = -0.00196382 + (0.03781086 + 0.01118222 * w2) * w2;
            m = h + turn * float2(h.y, -h.x);
        } else {
            float start = 1 + 0.52866 * room, b1 = 0.96 + 0.12849 * room, b2 = 0.82 + 0.04841 * room, off = min(u.x, 0.0);
            float3 k = float3(3 * (b1 - start), 3 * (start - 2 * b1 + b2), 0.63149 - start + 3 * (b1 - b2));
            float t = saturate((start - 1 + (u.x < 0 ? u.x : h.x)) / (start - 0.63149)), x, y, dx, dy;
            for (int i = 0; i < 3; i++) {
                x = start + t * (k.x + t * (k.y + t * k.z)); y = 0.07491 * t * t * t;
                dx = k.x + t * (2 * k.y + 3 * k.z * t); dy = 0.22473 * t * t;
                if (i < 2) { t = saturate(t - ((1 - x) * h.y - (1 - y) * h.x - off) / (-dx * h.y + dy * h.x)); }
            }
            e = u.x < 0 ? y : 1 - length(1 - float2(x, y));
            m = normalize(float2(dy, -dx));
        }
        // What is as round as it can be on all sides is a circle.
        float share = saturate(max(rooms.x, rooms.y) * 20);
        m = mix(n, isSteep ? m.yx : m, share);
        return { d + e * r * share, m * side };
    }

    // How much of a blurred step is on one side.
    static float2 steps(float2 x) {
        float2 s = sign(x), a = abs(x);
        x = 1 + (0.278393 + (0.230389 + 0.078108 * (a * a)) * a) * a;
        x *= x;
        return s - s / (x * x);
    }
    static float gauss(float x, float sigma) { return exp(-(x * x) / (2 * sigma * sigma)) / (2.50662827 * sigma); }

    // A row of the shadow is exact. The rows are added up in four steps.
    static float blurred(float2 p, float2 extent, float r, float sigma) {
        sigma = max(sigma, 0.25);
        float low = p.y - extent.y, high = p.y + extent.y;
        float start = clamp(-3 * sigma, low, high), end = clamp(3 * sigma, low, high), h = (end - start) / 4, y = start + h / 2, sum = 0;
        for (int i = 0; i < 4; i++) {
            float d = min(extent.y - r - abs(p.y - y), 0.0), wide = extent.x - r + sqrt(max(0.0, r * r - d * d));
            float2 part = 0.5 + 0.5 * steps((p.x + float2(-wide, wide)) * (0.70710678 / sigma));
            sum += (part.y - part.x) * gauss(y, sigma) * h;
            y += h;
        }
        return sum;
    }

    // Light in eight bands, as `Spectrum` has it.
    constant float4 red0 = float4(0.071546, -0.050098, -0.193851, -0.227322), red1 = float4(0.116366, 0.329446, 0.601943, 0.35197);
    constant float4 green0 = float4(-0.081427, 0.025924, 0.198313, 0.423909), green1 = float4(0.359939, 0.103115, 0.001338, -0.031111);
    constant float4 blue0 = float4(0.799622, 0.239053, 0.076119, -0.033791), blue1 = float4(-0.046062, -0.019395, -0.012297, -0.003249);
    constant float4 ofRed0 = float4(0.05616, -0.042194, -0.131971, -0.101876), ofRed1 = float4(0.143053, 0.482872, 0.765458, 0.876889);
    constant float4 ofGreen0 = float4(-0.061264, 0.334074, 0.78568, 1.05326), ofGreen1 = float4(0.916326, 0.536932, 0.188804, 0.044564);
    constant float4 ofBlue0 = float4(1.005104, 0.70812, 0.346291, 0.048616), ofBlue1 = float4(-0.059379, -0.019804, 0.045738, 0.078547);

    struct Light { float4 a, b; };
    static Light light(float3 c) { return { ofRed0 * c.r + ofGreen0 * c.g + ofBlue0 * c.b, ofRed1 * c.r + ofGreen1 * c.g + ofBlue1 * c.b }; }
    static float3 seen(Light l) { return float3(dot(l.a, red0) + dot(l.b, red1), dot(l.a, green0) + dot(l.b, green1), dot(l.a, blue0) + dot(l.b, blue1)); }
    static float bright(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }
    // Lightness, and two axes of colour, as eyes have them (OKLab).
    static float3 lab(float3 c) {
        c = max(c, 0);
        float3 q = pow(float3(dot(c, float3(0.4122215, 0.5363325, 0.0514460)), dot(c, float3(0.2119035, 0.6806995, 0.1073970)), dot(c, float3(0.0883025, 0.2817188, 0.6299787))), 1.0 / 3);
        return float3(dot(q, float3(0.2104543, 0.7936178, -0.0040720)), dot(q, float3(1.9779985, -2.4285922, 0.4505937)), dot(q, float3(0.0259040, 0.7827718, -0.8086758)));
    }
    static float3 unlab(float3 c) {
        float3 q = float3(c.x + 0.3963378 * c.y + 0.2158038 * c.z, c.x - 0.1055613 * c.y - 0.0638542 * c.z, c.x - 0.0894842 * c.y - 1.2914855 * c.z);
        q = q * q * q;
        return float3(dot(q, float3(4.0767417, -3.3077116, 0.2309699)), dot(q, float3(-1.2684380, 2.6097574, -0.3413194)), dot(q, float3(-0.0041961, -0.7034186, 1.7076147)));
    }
    static float3 opened(float3 c) { return select(pow((c + 0.055) / 1.055, 2.4), c / 12.92, c <= 0.04045); }
    static float3 closed(float3 c) { c = saturate(c); return select(1.055 * pow(c, 1 / 2.4) - 0.055, c * 12.92, c <= 0.0031308); }

    // What a sheet does in four bands: how much passes, and how much comes back. The same as `Sheet`.
    static void sheet(float4 k, float s, thread float4& passes, thread float4& returns) {
        float4 a = k + s, b = max(sqrt(k * (k + 2 * s)), 1e-3), x = exp(-b), e = x * x, whole = a * (1 - e) + b * (1 + e);
        passes = 2 * x * b / whole; returns = s * (1 - e) / whole;
    }

    // Hides the steps between 8-bit colours.
    static float noise(float2 p) { return fract(52.9829189 * fract(dot(p, float2(0.06711056, 0.00583715)))) - 0.5; }

    // Colours on a grid, at a place from 0 to 1. Between them goes a curve without corners.
    static float3 blended(float2 u, const device float4* m) {
        int columns = m[0].x, rows = m[0].y;
        float2 p = saturate(u) * float2(columns - 1, rows - 1), i = floor(p), f = p - i, g = 1 - f;
        float2 w[4] = { g * g * g / 6, (3 * f * f * f - 6 * f * f + 4) / 6, (3 * g * g * g - 6 * g * g + 4) / 6, f * f * f / 6 };
        float3 sum = 0;
        for (int y = 0; y < 4; y++) {
            float3 row = 0;
            int r = clamp(int(i.y) + y - 1, 0, rows - 1) * columns;
            for (int x = 0; x < 4; x++) { row += w[x].x * m[2 + r + clamp(int(i.x) + x - 1, 0, columns - 1)].rgb; }
            sum += w[y].y * row;
        }
        return sum;
    }

    // MARK: - Symbols

    // How far a point is from the drawn part of a stroke, and whether the stroke goes around it.
    static float along(float2 p, const device float4* line, int count, float2 drawn, thread bool& isInside) {
        float d = 1e9;
        for (int i = 0; i < count; i++) {
            float4 g = line[i * 2], h = line[i * 2 + 1];
            float2 t = saturate((drawn - h.y) / max(h.z - h.y, 1e-6));
            if (t.y <= t.x) { continue; }
            if (h.x == 0) {
                float2 a = mix(g.xy, g.zw, t.x), b = mix(g.xy, g.zw, t.y), e = b - a, q = p - a;
                d = min(d, length(q - e * saturate(dot(q, e) / max(dot(e, e), 1e-6))));
                if ((a.y > p.y) != (b.y > p.y) && p.x < a.x + (p.y - a.y) / (b.y - a.y) * e.x) { isInside = !isInside; }
            } else {
                float start = g.z + g.w * t.x, sweep = g.w * (t.y - t.x), r = h.x;
                if (sweep < 0) { start += sweep; sweep = -sweep; }
                float2 q = p - g.xy;
                #define WITHIN(a) (fmod(fmod((a) - start, 6.2831853) + 6.2831853, 6.2831853) <= sweep)
                float2 a = r * float2(cos(start), sin(start)), b = r * float2(cos(start + sweep), sin(start + sweep));
                d = min(d, sweep >= 6.283 || WITHIN(atan2(q.y, q.x)) ? abs(length(q) - r) : min(length(q - a), length(q - b)));
                if (abs(q.y) < r) {
                    float x = sqrt(r * r - q.y * q.y);
                    if (q.x < x && WITHIN(atan2(q.y, x))) { isInside = !isInside; }
                    if (q.x < -x && WITHIN(atan2(q.y, -x))) { isInside = !isInside; }
                }
            }
        }
        return d;
    }
    // How much ink there is at a place in the square of a symbol, which is 24 units wide. `pixel` is how many of them a pixel has.
    static float drawn(float2 p, float pixel, const device float4* sign, const device float4* lines) {
        float weight = sign[0].x, soft = pixel + sign[0].z, ink = 0;
        float2 q = (p - 12) / sign[1].x, turn = sign[1].yz;
        q = float2(q.x * turn.x + q.y * turn.y, q.y * turn.x - q.x * turn.y) * float2(sign[0].w, 1) + 12;
        for (int i = 0; i < int(sign[0].y); i++) {
            const device float4* l = sign + 2 + i * 3;
            if (l[0].w <= 0) { continue; }
            bool isInside = false;
            float2 at = (q - 12) / l[1].z + 12;
            float d = along(at, lines + int(l[0].x), int(l[0].y), l[1].xy, isInside) * l[1].z;
            if (l[0].z == 2) { ink *= 1 - saturate(0.5 - (d - weight * 1.5) / soft); continue; }
            float cover = saturate(0.5 - (l[0].z == 1 ? (isInside ? -d : d) : d - weight / 2) / soft) * l[0].w;
            ink = max(ink, cover) + min(ink, cover) * (1 - max(ink, cover)) * (l[0].w < 1 ? 0.5 : 0);
        }
        return ink * sign[1].w;
    }

    // Makes sure that light or dark ink can be read.
    static float3 readable(float3 c, bool isLight, const device float4* l) {
        float y = bright(c), least = l[2].x, most = l[2].y;
        if (isLight) { return y > most ? c * (most / y) : c; }
        if (y >= least) { return c; }
        // More of the same light, and white only when a screen has no more of it: so yellow stays yellow.
        c *= min(least / max(y, 1e-4), max(1 / max(max(c.r, max(c.g, c.b)), 1e-4), 1.0)); y = bright(c);
        return y < least ? c + (1 - c) * ((least - y) / (1 - y)) : c;
    }

    // What glass looks like with nothing but the canvas behind it.
    static float3 bare(float4 k0, float4 k1, float s, float lamp, const device float4* light0) {
        float4 pass0, pass1, back0, back1;
        sheet(k0, s, pass0, back0); sheet(k1, s, pass1, back1);
        Light l = light(light0[5].rgb + lamp * saturate(1 - bright(light0[5].rgb) * 4));
        return seen({ pass0 * l.a + back0 * light0[3], pass1 * l.b + back1 * light0[4] });
    }

    struct Body { Edge edge; float4 k0, k1; float s, ink, lamp; bool isMine; float2 clean; };

    // Glass that runs together. How near each one is, on a scale that falls off by `e`, says three things at once: where the
    // common edge is, which way it faces, and how much of whose pigment is there.
    static Body body(float2 at, uint me, const device float4* panes, const device float4* materials, const device float4* light0) {
        const device float4* own = panes + me * 5;
        int count = own[1].w;
        float d[9]; float2 n[9]; uint which[9];
        float least = 1e9; bool isMine = true;
        for (int i = 0; i <= count; i++) {
            uint k = i == 0 ? me : uint(i <= 4 ? own[3][i - 1] : own[4][i - 5]);
            const device float4* p = panes + k * 5;
            Edge e = edge(at - (p[0].xy + p[0].zw) / 2, (p[0].zw - p[0].xy) / 2, p[1].x, 40);
            d[i] = e.d; n[i] = e.n; which[i] = uint(p[1].z);
            least = min(least, e.d);
            // Each pixel belongs to the nearest, so that none is painted twice.
            if (i > 0 && (e.d < d[0] || (e.d == d[0] && k < me))) { isMine = false; }
        }
        float soft = max(own[1].y / 1.386, 0.01), sum = 0, share = 0;
        Body b = { { 0, 0 }, 0, 0, 0, 0, 0, isMine, 1 };
        float2 look = 0; float most = 0; bool isMixed = false;
        if (!isMine) { return b; }
        for (int i = 0; i <= count; i++) {
            // Like exp(-x), and 0 from 2.5 on: who is far away doesn't pull at the edge.
            float w = pow(saturate(1 - (d[i] - least) / (2.5 * soft)), 2.5), c = pow(w, 0.6);
            const device float4* m = materials + which[i] * 3;
            sum += w; b.edge.n += w * n[i];
            share += c; b.k0 += c * m[0]; b.k1 += c * m[1]; b.s += c * m[2].x; b.ink += c * m[2].y; b.lamp += c * m[2].z;
            if (i > 0 && c > 0 && which[i] != which[0]) { isMixed = true; }
        }
        b.edge.d = least - soft * log(sum);
        b.edge.n = length(b.edge.n) > 1e-3 ? normalize(b.edge.n) : 0;
        b.k0 /= share; b.k1 /= share; b.s /= share; b.ink /= share; b.lamp /= share;
        if (isMixed) {
            // Paint gets darker and greyer than what it is mixed of. The hue is that of paint; how light and how colourful it is stays between both.
            for (int i = 0; i <= count; i++) {
                float c = pow(saturate(1 - (d[i] - least) / (2.5 * soft)), 1.5);
                if (c <= 0) { continue; }
                const device float4* m = materials + which[i] * 3;
                float3 l = lab(bare(m[0], m[1], m[2].x, m[2].z, light0));
                look += c * float2(l.x, length(l.yz)); most = max(most, c);
            }
            float3 l = lab(bare(b.k0, b.k1, b.s, b.lamp, light0));
            b.clean = clamp(look * float2(1, 0.8 + 0.2 * most / share) / share / max(float2(l.x, length(l.yz)), 1e-3), 0.5, float2(2, 2.5));
        }
        // Where they lie side by side, their edge stays straight.
        Edge hull = edge(at - (own[2].xy + own[2].zw) / 2, (own[2].zw - own[2].xy) / 2, own[1].x, 40);
        if (hull.d > b.edge.d) { b.edge = hull; }
        return b;
    }

    // Light that was meant for brighter screens, or for more colours than sRGB has. `kind.x` is how it was written down: 1 as it is on usual
    // screens, 2 as what the eye can just tell apart, up to 10000 candelas, 3 as a camera sees it. `kind.y` is 1 for the colours of Display P3 and 2 for those of BT.2020.
    static float3 shown(float3 c, float4 kind) {
        if (kind.x == 0) { return saturate(c); }
        c = max(c, 0);
        float peak = 1;
        if (kind.x == 2) {
            float3 p = pow(c, 1 / 78.84375);
            c = pow(max(p - 0.8359375, 0) / (18.8515625 - 18.6875 * p), 1 / 0.1593017578125) * (10000.0 / 203); peak = 1000.0 / 203;
        } else if (kind.x == 3) {
            c = select((exp((c - 0.55991073) / 0.17883277) + 0.28466892) / 12, c * c / 3, c <= 0.5);
            c *= pow(max(dot(c, float3(0.2627, 0.678, 0.0593)), 1e-6), 0.2) * (1000.0 / 203); peak = 1000.0 / 203;
        } else { c = opened(c); }
        if (kind.y == 1) { c = float3(1.2249402 * c.r - 0.2249402 * c.g, -0.0420570 * c.r + 1.0420570 * c.g, -0.0196376 * c.r - 0.0786361 * c.g + 1.0982736 * c.b); }
        if (kind.y == 2) { c = float3(dot(c, float3(1.6604910, -0.5876411, -0.0728499)), dot(c, float3(-0.1245505, 1.1328999, -0.0083494)), dot(c, float3(-0.0181508, -0.1005789, 1.1187297))); }
        if (peak > 1) {
            // Up to half as bright as white, all stays as it is. What is brighter comes closer and closer to white, and keeps its hue.
            float most = max(max(c.r, max(c.g, c.b)), 1e-5), knee = 0.5;
            if (most > knee) { float x = (most - knee) / (1 - knee), end = (peak - knee) / (1 - knee); c *= (knee + (1 - knee) * x * (1 + x / (end * end)) / (1 + x)) / most; }
        }
        // Colours that there aren't get a little greyer instead of being cut off.
        float y = dot(max(c, 0), float3(0.2126, 0.7152, 0.0722)), low = min(c.r, min(c.g, c.b)), high = max(c.r, max(c.g, c.b)), k = 1;
        if (low < 0) { k = min(k, y / max(y - low, 1e-5)); }
        if (high > 1) { k = min(k, max(1 - y, 0.0) / max(high - y, 1e-5)); }
        return closed(y + (c - y) * k);
    }

    #ifdef BOUND
    // Simulators can't read what is painted already. There, glass at rest takes the light of the canvas, whatever is behind it.
    #define UNDER
    #define TEXTURES , array<texture2d<half>, 8> masks [[texture(0)]], array<texture2d<half>, 12> colors [[texture(8)]], array<texture2d<half>, 3> frosts [[texture(20)]], array<texture2d<float>, 6> planes [[texture(23)]]
    #else
    #define UNDER , half4 under [[color(0)]]
    #define TEXTURES
    #endif
    fragment half4 loom_fragment(Corner c [[stage_in]] UNDER, constant Arguments& a [[buffer(0)]] TEXTURES) {
    #ifndef BOUND
        constant auto& masks = a.masks;
        constant auto& colors = a.colors;
        constant auto& frosts = a.frosts;
        constant auto& planes = a.films->planes;
    #endif
        constexpr sampler smooth(coord::pixel, filter::linear, address::clamp_to_edge);
        constexpr sampler wide(coord::normalized, filter::linear, address::clamp_to_edge);
        half4 out;
        float2 at = c.position.xy * a.grain;
    #ifdef BOUND
        half4 under = 0;
        if (c.which.x == glass) { under = half4(half3(closed(a.light[5].rgb)), 1); }
    #endif
        switch (c.which.x) {
        case mask: {
            // Four looks between pixels see all sixteen that a small pixel covers.
            half m = a.grain == 1 ? masks[c.which.y].sample(smooth, c.at).r
                : (masks[c.which.y].sample(smooth, c.at + float2(-1, -1)).r + masks[c.which.y].sample(smooth, c.at + float2(1, -1)).r + masks[c.which.y].sample(smooth, c.at + float2(-1, 1)).r + masks[c.which.y].sample(smooth, c.at + 1).r) / 4;
            out = c.color * m;
            break;
        }
        case picture: out = colors[c.which.y].sample(smooth, c.at) * c.color; break;
        case film: {
            uint n = c.which.y;
    #ifdef BOUND
            if (n > 1) { out = half4(0, 0, 0, 1) * c.color.a; break; }
    #endif
            texture2d<float> bright = planes[n * 3], blue = planes[n * 3 + 1], red = planes[n * 3 + 2];
            float2 size = float2(bright.get_width(), bright.get_height());
            // If there are fewer of the colours, they lie over every other column, and between two rows.
            float2 u = c.at, v = u + float2(blue.get_width() < bright.get_width() ? 0.25 / float(blue.get_width()) : 0, 0), grain = c.extent * a.grain;
            float3 t = float3(0, blue.sample(wide, v).r, red.sample(wide, v).r);
            // Where a pixel of the screen covers more than one of the film, one look isn't enough.
            float2 far = select(float2(0), grain / 4, grain * size > 1.25);
            if (any(far > 0)) {
                for (int i = 0; i < 4; i++) { t.x += bright.sample(wide, u + far * float2(i & 1 ? 1 : -1, i & 2 ? 1 : -1)).r / 4; }
            } else { t.x = bright.sample(wide, u).r; }
            constant float4* m = a.films->mixes + n * 4;
            float3 rgb = float3(dot(m[0], float4(t, 1)), dot(m[1], float4(t, 1)), dot(m[2], float4(t, 1)));
            out = half4(half3(shown(rgb, m[3])), 1) * c.color;
            break;
        }
        case distances: out = c.color * half(saturate((float(masks[c.which.y].sample(smooth, c.at).r) * 255 - 128) / 127 * c.shape.y / a.grain + 0.5)); break;
        case shadow: out = c.color * half(blurred(c.at, c.extent, c.shape.x, c.shape.y)); break;
        case blend: {
            const device float4* m = a.light + a.meshes + c.pane.x + (c.pane.y << 16);
            float2 size = c.extent * 2, u = c.at / size + 0.5;
            float far = length((u - m[0].zw) * size / max(size.x, size.y));
            float3 light = blended(u, m) + m[1].rgb * (0.5 * exp(-far * 14) + 0.16 * exp(-far * 4));
            // A lamp never makes what is written there hard to read.
            if (any(m[1].rgb > 0)) { light = readable(light, a.light[0].z == 0, a.light); }
            float cover = c.shape.x > 0 ? saturate(0.5 - edge(c.at, c.extent, c.shape.x, 2 / c.shape.z).d * c.shape.z / a.grain) : 1;
            out = half4(half3(closed(light) + noise(at) / 255), 1) * half(cover) * c.color.a;
            break;
        }
        case symbol: {
            float unit = c.extent.x / 12;
            out = c.color * half(drawn(c.at / unit + 12, a.grain / (unit * c.shape.z), a.light + a.signs + (c.pane.x + (c.pane.y << 16)) * 26, a.light + a.lines));
            break;
        }
        case glass: {
            const device float4* light0 = a.light;
            const device float4* materials = a.light + a.materials;
            const device float4* own = materials + c.pane.x * 3;
            Body b;
            if (c.pane.y) {
                b = body(at, c.pane.y - 1, a.light + a.panes, materials, light0);
                if (!b.isMine) { discard_fragment(); return 0; }
            } else {
                b = { edge(c.at, c.extent, c.shape.x, 40 / c.shape.z), own[0], own[1], own[2].x, own[2].y, own[2].z, true, 1 };
                b.edge.d *= c.shape.z;
            }
            bool isHollow = c.which.y & 8, isLight = b.ink > 0.5, isDay = light0[0].z > 0;
            float d = b.edge.d, height = c.shape.y * c.shape.z, cover = saturate(0.5 - d / a.grain);
            float2 sun = light0[0].xy;
            float3 behind = opened(float3(under.rgb));

            // Its shadow lies away from the sun, and has some of the colour that comes through.
            float4 pass0, pass1, back0, back1;
            float dark = 0;
            if (cover < 1 && !isHollow) {
                sheet(b.k0, b.s, pass0, back0); sheet(b.k1, b.s, pass1, back1);
                float3 tint = max(seen({ pass0, pass1 }), 0);
                float2 q = fall(height, light0);
                float far = d + dot(b.edge.n, -q), wide = height * 0.85 + 0.5;
                dark = (isDay ? 0.34 : 0.5) * (1 - smoothstep(-wide, wide, far)) + 0.12 * (1 - smoothstep(-1.0, wide * 0.4, d));
                behind *= 1 - dark * (1 - tint / max(max(tint.r, max(tint.g, tint.b)), 1e-3) * 0.35);
            }
            float3 result = behind;
            if (cover > 0) {
                float3 from = opened(float3(under.rgb));
                float s = b.s, bevel = clamp(height * 0.9, 1.5, 9.0 * max(c.shape.z, 1.0) * 2), rim = saturate(1 + d / bevel), bend = rim * rim * rim;
                uint frost = uint(a.spaces[c.space].frost);
                if ((c.which.y & 1) && frost > 0) {
                    // Bent at the rim, as by a drop.
                    float4 f = float4(frosts[frost - 1].sample(wide, (at - b.edge.n * bend * bevel * 1.6) / a.size));
                    from = f.rgb;
                    // The more there is going on behind it, the milkier it gets.
                    float busy = sqrt(max(f.a - bright(from) * bright(from), 0.0));
                    s += busy * 5 + 0.15;
                }
                sheet(b.k0, s, pass0, back0); sheet(b.k1, s, pass1, back1);
                // The lamp behind it is seen where nothing brighter is.
                Light l = light(from + b.lamp * saturate(1 - bright(from) * 4));
                float3 lit = seen({ pass0 * l.a + back0 * light0[3], pass1 * l.b + back1 * light0[4] });
                if (any(b.clean != 1)) { lit = max(unlab(lab(lit) * b.clean.xyy), 0); }
                if (c.which.y & 2) { lit += isLight ? 0.05 : 0.06; }
                if (c.which.y & 4) { lit *= 0.86; }
                // Its edge faces the light on one side and not on the other. In a hollow, it is the other way round.
                float facing = dot(b.edge.n, sun) * (isHollow || (c.which.y & 4) ? -1 : 1);
                float3 shine = mix(float3(isDay ? 1.0 : 0.55), light0[1].rgb, 0.5 * saturate(max(light0[1].r, light0[1].b)));
                lit += shine * bend * max(facing, 0.0) * (isDay ? 0.22 : 0.07);
                lit *= 1 - bend * max(-facing, 0.0) * (isHollow ? 0.35 : 0.2);
                lit = max(lit, 0);
                lit = mix(readable(lit, false, light0), readable(lit, true, light0), b.ink);
                // A thin line of light runs along it, brightest towards the sun, and weaker where it leaves on the other side.
                float line = smoothstep(-2.2, -0.6, d) * (isHollow ? 0.35 : 1);
                float glint = 0.16 + 0.6 * pow(max(facing, 0.0), 2.0) + 0.22 * pow(max(-facing, 0.0), 2.0);
                lit = mix(lit, max(lit, shine * (isDay ? 1.0 : 0.75)), line * glint * (isLight && isDay ? 0.7 : 1));
                result = mix(behind, lit, cover);
            }
            out = half4(half3(closed(result) + noise(at) / 255), 1);
    #ifdef BOUND
            out = half4(out.rgb * half(cover), half(cover + dark * (1 - cover)));
    #endif
            break;
        }
        default: {
            float d = edge(c.at, c.extent, c.shape.x, c.shape.y + 2 / c.shape.z).d * c.shape.z;
            half4 fill = c.color;
            if (c.which.x == gradient) { fill = mix(c.color, c.other, half(saturate(c.at.y / (2 * c.extent.y) + 0.5))); }
            else if (c.shape.y > 0) {
                half edge = saturate(d + c.shape.y * c.shape.z + 0.5);
                fill = fill * (1 - c.other.a * edge) + c.other * edge;
            }
            out = fill * half(saturate(0.5 - d / a.grain));
        }
        }
    #ifdef BOUND
        if (c.which.x == glass) { out *= c.color.a; }
        if (c.shape.w > 0) {
            float4 k = a.spaces[c.space].clip;
            out *= half(saturate(0.5 - edge(at - (k.xy + k.zw) / 2, (k.zw - k.xy) / 2, c.shape.w, 2).d / a.grain));
        }
        return out;
    #else
        // Glass knows what it is over. It shows as much as its space does.
        if (c.which.x == glass) { half o = c.color.a; out = half4(mix(under.rgb, out.rgb, o), 1); }
        if (c.shape.w > 0) {
            float4 k = a.spaces[c.space].clip;
            half inside = half(saturate(0.5 - edge(at - (k.xy + k.zw) / 2, (k.zw - k.xy) / 2, c.shape.w, 2).d / a.grain));
            if (c.which.x == glass) { return half4(mix(under.rgb, out.rgb, inside), 1); }
            out *= inside;
        }
        return out + under * (1 - out.a);
    #endif
    }

    // MARK: - Frost

    struct BlurArguments {
        float2 step;                     // from one pixel to the next, along the way in which it is blurred
        float sigma; uint isFirst;
    #ifndef BOUND
        texture2d<half> from;
    #else
        ulong from;
    #endif
    };
    struct Whole { float4 position [[position]]; float2 at; };
    vertex Whole loom_whole(uint v [[vertex_id]]) {
        float2 u = float2(v & 1, v >> 1);
        return { float4(u.x * 2 - 1, 1 - u.y * 2, 0, 1), u };
    }
    // Colours become light on the way. Next to them is the square of how bright it is: its mean, less the square of the mean, tells how much is going on there.
    fragment half4 loom_blur(Whole c [[stage_in]], constant BlurArguments& a [[buffer(0)]]
    #ifdef BOUND
        , texture2d<half> from [[texture(0)]]
    #endif
    ) {
    #ifndef BOUND
        texture2d<half> from = a.from;
    #endif
        constexpr sampler wide(coord::normalized, filter::linear, address::clamp_to_edge);
        float4 sum = 0; float all = 0;
        int n = min(int(ceil(a.sigma * 1.4)), 14);
        for (int i = -n; i <= n; i++) {
            float x = i * 2 + 0.5, w = exp(-x * x / (2 * a.sigma * a.sigma));
            float4 t = float4(from.sample(wide, c.at + a.step * x));
            if (a.isFirst) { t.rgb = opened(t.rgb); float y = bright(t.rgb); t.a = y * y; }
            sum += t * w; all += w;
        }
        return half4(sum / all);
    }

    // MARK: - From one light to another

    struct WipeArguments {
        float2 size, place;
        float radius, opacity, scale, unused;
    #ifndef BOUND
        texture2d<half> from;
    #else
        ulong from;
    #endif
    };
    /// The picture before, with a hole in it. The edge of the hole is a little soft, as that of a drop.
    fragment half4 loom_wipe(Whole c [[stage_in]], constant WipeArguments& a [[buffer(0)]]
    #ifdef BOUND
        , texture2d<half> from [[texture(0)]]
    #endif
    ) {
    #ifndef BOUND
        texture2d<half> from = a.from;
    #endif
        constexpr sampler near(coord::normalized, filter::nearest);
        float edge = a.radius > 0 ? saturate((distance(c.at * a.size, a.place) - a.radius) / (a.scale * 3) + 0.5) : 1;
        half k = half(edge * a.opacity);
        return half4(from.sample(near, c.at).rgb * k, k);
    }
    """
}
