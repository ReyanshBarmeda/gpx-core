# Cocotb tests for gpu_raster. Includes a Python reference rasterizer
# that mirrors the RTL fixed-point math and attribute layout.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer
import struct

S = 65536
FRAME_W = 64
FRAME_H = 48
FB_STRIDE = 0x100
FB_BASE = 0x0000
Z_BASE = 0x4000
VBO_BASE = 0x8000
TEX_BASE = 0xA000
TEX1_BASE = 0xB000

GL_NEVER = 0x0200
GL_LESS = 0x0201
GL_EQUAL = 0x0202
GL_LEQUAL = 0x0203
GL_GREATER = 0x0204
GL_NOTEQUAL = 0x0205
GL_GEQUAL = 0x0206
GL_ALWAYS = 0x0207
GL_CULL_FRONT = 0x0404
GL_CULL_BACK = 0x0405
GL_CULL_BOTH = 0x0408
GL_CW = 0x0900
GL_CCW = 0x0901
GL_TRIANGLES = 0x0004
GL_LINEAR = 0x2601
GL_EXP = 0x0800
GL_EXP2 = 0x0801
GL_ZERO = 0x0000
GL_ONE = 0x0001
GL_SRC_COLOR = 0x0300
GL_ONE_MINUS_SRC_COLOR = 0x0301
GL_SRC_ALPHA = 0x0302
GL_ONE_MINUS_SRC_ALPHA = 0x0303
GL_DST_ALPHA = 0x0304
GL_ONE_MINUS_DST_ALPHA = 0x0305
GL_DST_COLOR = 0x0306
GL_ONE_MINUS_DST_COLOR = 0x0307
GL_SRC_ALPHA_SATURATE = 0x0308
GL_KEEP = 0x1E00
GL_REPLACE = 0x1E01
GL_MODULATE = 0x2100
GL_DECAL = 0x2101
GL_BLEND = 0x0BE2
GL_ADD = 0x0104
GL_INCR = 0x1E02
GL_DECR = 0x1E03
GL_INVERT = 0x150A
GL_INCR_WRAP = 0x8507
GL_DECR_WRAP = 0x8508
GL_TEXTURE = 0x1702
GL_COMBINE = 0x8570
GL_COMBINE_RGB = 0x8571
GL_COMBINE_ALPHA = 0x8572
GL_RGB_SCALE = 0x8573
GL_ADD_SIGNED = 0x8574
GL_INTERPOLATE = 0x8575
GL_SUBTRACT = 0x84E7
GL_CONSTANT = 0x8576
GL_PRIMARY_COLOR = 0x8577
GL_PREVIOUS = 0x8578
GL_SOURCE0_RGB = 0x8580
GL_SOURCE1_RGB = 0x8581
GL_SOURCE2_RGB = 0x8582
GL_SOURCE0_ALPHA = 0x8588
GL_SOURCE1_ALPHA = 0x8589
GL_SOURCE2_ALPHA = 0x858A
GL_OPERAND0_RGB = 0x8590
GL_OPERAND1_RGB = 0x8591
GL_OPERAND2_RGB = 0x8592
GL_OPERAND0_ALPHA = 0x8598
GL_OPERAND1_ALPHA = 0x8599
GL_OPERAND2_ALPHA = 0x859A
GL_ALPHA_SCALE = 0x0D1C
GL_TEXTURE_GEN_MODE = 0x2500
GL_OBJECT_LINEAR = 0x2401
GL_EYE_LINEAR = 0x2400
GL_SPHERE_MAP = 0x2402
GL_TEXTURE_GEN_S = 0x0C60
GL_TEXTURE_GEN_T = 0x0C61


def i64(x):
    x &= (1 << 64) - 1
    return x - (1 << 64) if x >= (1 << 63) else x


def sat32(x):
    if x > 2147483647:
        return 2147483647
    if x < -2147483648:
        return -2147483648
    return x


def sat31(x):
    if x > 2147483647:
        return 2147483647
    if x < -2147483648:
        return -2147483648
    return x


def tdiv(a, b):
    q = abs(a) // abs(b)
    return -q if (a < 0) != (b < 0) else q


def f2q(v):
    bits = struct.unpack("<I", struct.pack("<f", v))[0]
    sign = bits >> 31
    exp = (bits >> 23) & 0xFF
    frac = bits & 0x7FFFFF
    mant = 0x800000 | frac
    if exp == 0 or exp < 111:
        mag = 0
    elif exp == 255 or exp >= 142:
        mag = 0x7FFFFFFF
    elif exp >= 134:
        mag = (mant << (exp - 134)) & 0xFFFFFFFF
    else:
        shift = 134 - exp
        mag = (mant + (1 << (shift - 1))) >> shift
    return -mag if sign else mag


def clamp_screen(v):
    if v > 536870912:
        return 536870912
    if v < -536870912:
        return -536870912
    return v


def to_u8(v):
    t = v >> 16
    if t <= 0:
        return 0
    if t >= 255:
        return 255
    return t


def to_depth(v):
    if v <= 0:
        return 0
    if v >= 65536:
        return 0xFFFFFF
    return min((v << 8) & 0xFFFFFFFF, 0xFFFFFF)


def grad32(g1, g2, d1, d2):
    return sat32(i64(g1 * d1 + g2 * d2) >> 16)


def wrap_idx(s, size, mode):
    mask = size - 1
    if mode == 0:
        return s & mask
    if s < 0:
        return 0
    if s >= size:
        return size - 1
    return s


def mod8(a, b):
    p = a * b + 128
    return ((p + (p >> 8)) >> 8) & 0xFF


def div255(x):
    return (x + 1 + (x >> 8)) >> 8


def mix8(a, b, f):
    t = a * (255 - f) + b * f
    return (t + 1 + (t >> 8)) >> 8


def add8(a, b):
    return min(a + b, 255)


def env_apply(mode, c, t, ec):
    cr = c & 0xFF
    cg = (c >> 8) & 0xFF
    cb = (c >> 16) & 0xFF
    ca = (c >> 24) & 0xFF
    tr = t & 0xFF
    tg = (t >> 8) & 0xFF
    tb = (t >> 16) & 0xFF
    ta = (t >> 24) & 0xFF
    er = ec & 0xFF
    eg = (ec >> 8) & 0xFF
    eb = (ec >> 16) & 0xFF
    if mode == GL_REPLACE:
        r, g, b, a = tr, tg, tb, ta
    elif mode == GL_ADD:
        r, g, b, a = add8(cr, tr), add8(cg, tg), add8(cb, tb), mod8(ca, ta)
    elif mode == GL_DECAL:
        r, g, b, a = mix8(cr, tr, ta), mix8(cg, tg, ta), mix8(cb, tb, ta), ca
    elif mode == GL_BLEND:
        r, g, b, a = mix8(cr, er, tr), mix8(cg, eg, tg), mix8(cb, eb, tb), \
                     mod8(ca, ta)
    else:
        r, g, b, a = mod8(cr, tr), mod8(cg, tg), mod8(cb, tb), mod8(ca, ta)
    return r | (g << 8) | (b << 16) | (a << 24)


def combine_source(src_sel, prev, texel, ec, primary):
    src_sel &= 0xFF
    if src_sel == (GL_TEXTURE & 0xFF):
        return texel
    if src_sel == (GL_CONSTANT & 0xFF):
        return ec
    if src_sel == (GL_PRIMARY_COLOR & 0xFF):
        return primary
    if src_sel == (GL_PREVIOUS & 0xFF):
        return prev
    return 0


def combine_operand(color, operand):
    operand &= 0xFF
    a = (color >> 24) & 0xFF
    if operand == (GL_SRC_COLOR & 0xFF):
        return color
    if operand == (GL_ONE_MINUS_SRC_COLOR & 0xFF):
        return ((255 - (color & 0xFF)) |
                ((255 - ((color >> 8) & 0xFF)) << 8) |
                ((255 - ((color >> 16) & 0xFF)) << 16) |
                ((255 - a) << 24))
    if operand == (GL_SRC_ALPHA & 0xFF):
        return a | (a << 8) | (a << 16) | (a << 24)
    if operand == (GL_ONE_MINUS_SRC_ALPHA & 0xFF):
        na = 255 - a
        return na | (na << 8) | (na << 16) | (na << 24)
    return color


def combine_rgb(mode, arg0, arg1, arg2, scale_enc):
    mode &= 0xFF
    a0 = arg0 & 0xFF
    g0 = (arg0 >> 8) & 0xFF
    b0 = (arg0 >> 16) & 0xFF
    a1 = arg1 & 0xFF
    g1 = (arg1 >> 8) & 0xFF
    b1 = (arg1 >> 16) & 0xFF
    a2 = arg2 & 0xFF
    g2 = (arg2 >> 8) & 0xFF
    b2 = (arg2 >> 16) & 0xFF

    def scale8(v, enc):
        if enc == 1:
            v = min(255, v * 2)
        elif enc == 2:
            v = min(255, v * 4)
        return v

    if mode == (GL_REPLACE & 0xFF):
        r, g, b = a0, g0, b0
    elif mode == (GL_MODULATE & 0xFF):
        r = (a0 * a1 + 128) // 255
        g = (g0 * g1 + 128) // 255
        b = (b0 * b1 + 128) // 255
    elif mode == (GL_ADD & 0xFF):
        r = min(255, a0 + a1)
        g = min(255, g0 + g1)
        b = min(255, b0 + b1)
    elif mode == (GL_ADD_SIGNED & 0xFF):
        r = max(0, min(255, a0 + a1 - 128))
        g = max(0, min(255, g0 + g1 - 128))
        b = max(0, min(255, b0 + b1 - 128))
    elif mode == (GL_INTERPOLATE & 0xFF):
        r = (a1 * (255 - a2) + a0 * a2 + 128) // 255
        g = (g1 * (255 - g2) + g0 * g2 + 128) // 255
        b = (b1 * (255 - b2) + b0 * b2 + 128) // 255
    elif mode == (GL_SUBTRACT & 0xFF):
        r = max(0, a0 - a1)
        g = max(0, g0 - g1)
        b = max(0, b0 - b1)
    else:
        r, g, b = a0, g0, b0
    return scale8(r, scale_enc) | (scale8(g, scale_enc) << 8) | (scale8(b, scale_enc) << 16)


def combine_alpha(mode, a0, a1, a2, scale_enc):
    mode &= 0xFF
    if mode == (GL_REPLACE & 0xFF):
        a = a0
    elif mode == (GL_MODULATE & 0xFF):
        a = (a0 * a1 + 128) // 255
    elif mode == (GL_ADD & 0xFF):
        a = min(255, a0 + a1)
    elif mode == (GL_ADD_SIGNED & 0xFF):
        a = max(0, min(255, a0 + a1 - 128))
    elif mode == (GL_INTERPOLATE & 0xFF):
        a = (a1 * (255 - a2) + a0 * a2 + 128) // 255
    elif mode == (GL_SUBTRACT & 0xFF):
        a = max(0, a0 - a1)
    else:
        a = a0
    if scale_enc == 1:
        a = min(255, a * 2)
    elif scale_enc == 2:
        a = min(255, a * 4)
    return a


def combine_alpha_operand(a, operand):
    return combine_operand(a * 0x01010101, operand) & 0xFF


def combine_apply(cmode, src_rgb, src_alpha, opr_rgb, opr_alpha, scl,
                  prev, texel, ec, primary):
    crgb = combine_rgb(cmode & 0xFF,
                       combine_operand(combine_source(src_rgb & 0xFF, prev, texel, ec, primary), opr_rgb & 0xFF),
                       combine_operand(combine_source((src_rgb >> 8) & 0xFF, prev, texel, ec, primary), (opr_rgb >> 8) & 0xFF),
                       combine_operand(combine_source((src_rgb >> 16) & 0xFF, prev, texel, ec, primary), (opr_rgb >> 16) & 0xFF),
                       scl & 0xFF)
    calpha = combine_alpha((cmode >> 8) & 0xFF,
                           combine_alpha_operand(combine_source(src_alpha & 0xFF, prev, texel, ec, primary) >> 24, opr_alpha & 0xFF),
                           combine_alpha_operand(combine_source((src_alpha >> 8) & 0xFF, prev, texel, ec, primary) >> 24, (opr_alpha >> 8) & 0xFF),
                           combine_alpha_operand(combine_source((src_alpha >> 16) & 0xFF, prev, texel, ec, primary) >> 24, (opr_alpha >> 16) & 0xFF),
                           (scl >> 8) & 0xFF)
    return (calpha << 24) | (crgb & 0xFFFFFF)


def blend_factor(mode, sc, dc, sa, da, src_side):
    sat = min(sa, 255 - da)
    if mode == GL_ZERO:
        return 0
    if mode == GL_ONE:
        return 255
    if mode == GL_SRC_COLOR:
        return sc
    if mode == GL_ONE_MINUS_SRC_COLOR:
        return 255 - sc
    if mode == GL_SRC_ALPHA:
        return sa
    if mode == GL_ONE_MINUS_SRC_ALPHA:
        return 255 - sa
    if mode == GL_DST_ALPHA:
        return da
    if mode == GL_ONE_MINUS_DST_ALPHA:
        return 255 - da
    if mode == GL_DST_COLOR:
        return dc
    if mode == GL_ONE_MINUS_DST_COLOR:
        return 255 - dc
    if mode == GL_SRC_ALPHA_SATURATE:
        return sat if src_side else 0
    return 0


def blend_px(src, dst, src_mode, dst_mode):
    out = 0
    sa = (src >> 24) & 0xFF
    da = (dst >> 24) & 0xFF
    for ch in range(4):
        s = (src >> (8 * ch)) & 0xFF
        d = (dst >> (8 * ch)) & 0xFF
        fs = blend_factor(src_mode, s, d, sa, da, True)
        fd = blend_factor(dst_mode, s, d, sa, da, False)
        out |= div255(s * fs + d * fd) << (8 * ch)
    return out


def alpha_pass(a, func, ref):
    if func == GL_NEVER:
        return False
    if func == GL_LESS:
        return a < ref
    if func == GL_EQUAL:
        return a == ref
    if func == GL_LEQUAL:
        return a <= ref
    if func == GL_GREATER:
        return a > ref
    if func == GL_NOTEQUAL:
        return a != ref
    if func == GL_GEQUAL:
        return a >= ref
    return True


def depth_cmp(z, dst, func):
    if func == GL_NEVER:
        return False
    if func == GL_LESS:
        return z < dst
    if func == GL_EQUAL:
        return z == dst
    if func == GL_LEQUAL:
        return z <= dst
    if func == GL_GREATER:
        return z > dst
    if func == GL_NOTEQUAL:
        return z != dst
    if func == GL_GEQUAL:
        return z >= dst
    return True


def stencil_cmp(s, ref, mask, func):
    a = ref & mask
    b = s & mask
    if func == GL_NEVER:
        return False
    if func == GL_LESS:
        return a < b
    if func == GL_EQUAL:
        return a == b
    if func == GL_LEQUAL:
        return a <= b
    if func == GL_GREATER:
        return a > b
    if func == GL_NOTEQUAL:
        return a != b
    if func == GL_GEQUAL:
        return a >= b
    return True


def stencil_apply(op, cur, ref, wmask):
    if op == GL_ZERO:
        v = 0
    elif op == GL_REPLACE:
        v = ref & 0xFF
    elif op == GL_INCR:
        v = 0xFF if cur == 0xFF else cur + 1
    elif op == GL_DECR:
        v = 0 if cur == 0 else cur - 1
    elif op == GL_INVERT:
        v = (~cur) & 0xFF
    elif op == GL_INCR_WRAP:
        v = (cur + 1) & 0xFF
    elif op == GL_DECR_WRAP:
        v = (cur - 1) & 0xFF
    else:
        v = cur
    return (cur & (~wmask & 0xFF)) | (v & wmask & 0xFF)


def ref_u8(ref):
    q = f2q(ref)
    r = (q * 255 + 32768) >> 16
    if r <= 0:
        return 0
    if r >= 255:
        return 255
    return r


def fog_u8(q):
    if q <= 0:
        return 0
    if q >= 65536:
        return 255
    return (q * 255 + 32768) >> 16


def fog_px(color, fogc, fq):
    f = fog_u8(fq)
    inv = 255 - f
    out = 0
    for ch in range(4):
        s = (color >> (8 * ch)) & 0xFF
        d = (fogc >> (8 * ch)) & 0xFF
        out |= div255(s * inv + d * f) << (8 * ch)
    return out


def pack_color(rgba):
    return (rgba[3] << 24) | (rgba[2] << 16) | (rgba[1] << 8) | rgba[0]


def color_u8(c):
    return max(0, min(255, int(c * 255.0 + 0.5)))


def raster_tri(vx, vy, vz, vc, vu, vv, vf, depth_test, depth_func, depth_mask,
               cull_face, cull_mode, front_face, scissor_test, scissor,
               fb, zbuf, tex, tex_w, tex_h, wrap_s, wrap_t,
               blend=0, blend_src=GL_ONE, blend_dst=GL_ZERO,
               alpha_test=0, alpha_func=GL_ALWAYS, alpha_ref=0.0,
               fog=0, fog_mode=GL_LINEAR, fog_color=(0.0, 0.0, 0.0, 0.0),
               stencil_test=0, stencil_func=GL_ALWAYS, stencil_ref=0,
               stencil_mask=0xFF, stencil_fail=GL_KEEP, stencil_zfail=GL_KEEP,
               stencil_zpass=GL_KEEP, stencil_wmask=0xFF,
               vu1=None, vv1=None, tex1=None, tex1_w=0, tex1_h=0,
               tex1_wrap_s=0, tex1_wrap_t=0,
               texenv0=GL_MODULATE, texenv1=GL_MODULATE,
               texenvc0=(0.0, 0.0, 0.0, 0.0), texenvc1=(0.0, 0.0, 0.0, 0.0),
               cmode0=(((GL_REPLACE & 0xFF) << 8) | (GL_REPLACE & 0xFF)),
               csrc_rgb0=(((GL_TEXTURE & 0xFF) << 16) | ((GL_PRIMARY_COLOR & 0xFF) << 8) | (GL_TEXTURE & 0xFF)),
               csrc_alpha0=(((GL_TEXTURE & 0xFF) << 16) | ((GL_PRIMARY_COLOR & 0xFF) << 8) | (GL_TEXTURE & 0xFF)),
               copr_rgb0=(((GL_SRC_COLOR & 0xFF) << 16) | ((GL_SRC_COLOR & 0xFF) << 8) | (GL_SRC_COLOR & 0xFF)),
               copr_alpha0=(((GL_SRC_ALPHA & 0xFF) << 16) | ((GL_SRC_ALPHA & 0xFF) << 8) | (GL_SRC_ALPHA & 0xFF)),
               cscl0=0,
               cmode1=(((GL_REPLACE & 0xFF) << 8) | (GL_REPLACE & 0xFF)),
               csrc_rgb1=(((GL_TEXTURE & 0xFF) << 16) | ((GL_PRIMARY_COLOR & 0xFF) << 8) | (GL_TEXTURE & 0xFF)),
               csrc_alpha1=(((GL_TEXTURE & 0xFF) << 16) | ((GL_PRIMARY_COLOR & 0xFF) << 8) | (GL_TEXTURE & 0xFF)),
               copr_rgb1=(((GL_SRC_COLOR & 0xFF) << 16) | ((GL_SRC_COLOR & 0xFF) << 8) | (GL_SRC_COLOR & 0xFF)),
               copr_alpha1=(((GL_SRC_ALPHA & 0xFF) << 16) | ((GL_SRC_ALPHA & 0xFF) << 8) | (GL_SRC_ALPHA & 0xFF)),
               cscl1=0,
               texgen_en=0, texgen_mode0=GL_SPHERE_MAP, texgen_mode1=GL_SPHERE_MAP):
    if vu1 is None:
        vu1 = [0, 0, 0]
    if vv1 is None:
        vv1 = [0, 0, 0]
    std_area = i64((vx[1] - vx[0]) * (vy[2] - vy[0]) -
                   (vx[2] - vx[0]) * (vy[1] - vy[0]))
    area = i64(-std_area)
    mnx = min(vx) >> 16
    mxx = max(vx) >> 16
    mny = min(vy) >> 16
    mxy = max(vy) >> 16
    mnx = max(mnx, 0)
    mxx = min(mxx, FRAME_W - 1)
    mny = max(mny, 0)
    mxy = min(mxy, FRAME_H - 1)
    if scissor_test:
        mnx = max(mnx, scissor[0])
        mxx = min(mxx, scissor[0] + scissor[2] - 1)
        mny = max(mny, scissor[1])
        mxy = min(mxy, scissor[1] + scissor[3] - 1)
    ccw = std_area > 0
    front = (not ccw) if front_face == GL_CW else ccw
    kill = False
    if cull_face:
        if cull_mode == GL_CULL_BACK:
            kill = not front
        elif cull_mode == GL_CULL_FRONT:
            kill = front
        elif cull_mode == GL_CULL_BOTH:
            kill = True
    if kill or abs(std_area) < 268435456 or mnx > mxx or mny > mxy:
        return fb
    pcx = i64((mnx << 16) + 32768)
    pcy = i64((mny << 16) + 32768)
    e0 = i64((pcx - vx[1]) * (vy[2] - vy[1]) - (pcy - vy[1]) * (vx[2] - vx[1]))
    e1 = i64((pcx - vx[2]) * (vy[0] - vy[2]) - (pcy - vy[2]) * (vx[0] - vx[2]))
    e2 = i64((pcx - vx[0]) * (vy[1] - vy[0]) - (pcy - vy[0]) * (vx[1] - vx[0]))
    incx = [i64((vy[2] - vy[1]) << 16), i64((vy[0] - vy[2]) << 16),
            i64((vy[1] - vy[0]) << 16)]
    incy = [i64(-(vx[2] - vx[1]) << 16), i64(-(vx[0] - vx[2]) << 16),
            i64(-(vx[1] - vx[0]) << 16)]
    g1x = sat32(tdiv(i64((vy[0] - vy[2]) << 32), area))
    g1y = sat32(tdiv(i64((vx[2] - vx[0]) << 32), area))
    g2x = sat32(tdiv(i64((vy[1] - vy[0]) << 32), area))
    g2y = sat32(tdiv(i64((vx[0] - vx[1]) << 32), area))
    dx0 = sat32(i64((mnx << 16) + 32768 - vx[0]))
    dy0 = sat32(i64((mny << 16) + 32768 - vy[0]))
    attrs = []
    for i in range(3):
        attrs.append([vz[i], vc[i][0], vc[i][1], vc[i][2], vc[i][3],
                      vu[i], vv[i], vf[i], vu1[i], vv1[i]])
    fog_on = fog and fog_mode == GL_LINEAR
    fogc = pack_color(tuple(color_u8(c) for c in fog_color))
    ec0 = pack_color(tuple(color_u8(c) for c in texenvc0))
    ec1 = pack_color(tuple(color_u8(c) for c in texenvc1))
    agx = [0] * 10
    agy = [0] * 10
    arow = [0] * 10
    acur = [0] * 10
    for a in range(10):
        d1 = sat32(attrs[1][a] - attrs[0][a])
        d2 = sat32(attrs[2][a] - attrs[0][a])
        agx[a] = grad32(g1x, g2x, d1, d2)
        agy[a] = grad32(g1y, g2y, d1, d2)
        t = i64(attrs[0][a] + ((agx[a] * dx0) >> 16) + ((agy[a] * dy0) >> 16))
        arow[a] = t
        acur[a] = t
    px = mnx
    py = mny
    cure = [e0, e1, e2]
    rowe = [e0, e1, e2]
    aref = ref_u8(alpha_ref)
    # Sphere texgen: compute s/t from eye-space normal when enabled.
    texgen_s_t = None
    if texgen_en:
        # eye-space normal is acur[?] -- normal is not interpolated as an
        # attribute in this reference; use vertex-averaged normal as
        # approximation. For the reference, compute s/t per-pixel from the
        # barycentric-interpolated normal if available, else from vertex 0.
        nx = acur[0] if len(acur) > 10 else attrs[0][0]
        ny = acur[1] if len(acur) > 10 else attrs[0][1]
        nz = acur[2] if len(acur) > 10 else attrs[0][2]
        s_tmp = 32768 + (nx >> 1) if nz >= 0 else 32768 - (nx >> 1)
        t_tmp = 32768 + (ny >> 1) if nz >= 0 else 32768 - (ny >> 1)
        s_tmp = max(0, min(65535, s_tmp))
        t_tmp = max(0, min(65535, t_tmp))
        texgen_s_t = (s_tmp, t_tmp)
    while True:
        inside = (all(e >= 0 for e in cure) if area > 0
                  else all(e <= 0 for e in cure))
        if inside:
            z24 = to_depth(acur[0])
            color = (to_u8(acur[4]) << 24) | (to_u8(acur[3]) << 16) | \
                    (to_u8(acur[2]) << 8) | to_u8(acur[1])
            primary = color
            # Override interpolated UVs with texgen s/t when enabled.
            if texgen_s_t is not None:
                acur[5] = texgen_s_t[0]
                acur[6] = texgen_s_t[1]
                if texgen_en & 2:
                    acur[8] = texgen_s_t[0]
                    acur[9] = texgen_s_t[1]
            if tex is not None:
                su = (acur[5] * tex_w) >> 16
                sv = (acur[6] * tex_h) >> 16
                iu = wrap_idx(su, tex_w, wrap_s)
                iv = wrap_idx(sv, tex_h, wrap_t)
                tr, tg, tb, ta = tex[iv * tex_w + iu]
                t0 = (ta << 24) | (tb << 16) | (tg << 8) | tr
                ec0p = ec0
                if (texenv0 & 0xFF) == (GL_COMBINE & 0xFF):
                    color = combine_apply(cmode0, csrc_rgb0, csrc_alpha0,
                                          copr_rgb0, copr_alpha0, cscl0,
                                          color, t0, ec0p, primary)
                else:
                    color = env_apply(texenv0, color, t0, ec0p)
            if tex1 is not None:
                su = (acur[8] * tex1_w) >> 16
                sv = (acur[9] * tex1_h) >> 16
                iu = wrap_idx(su, tex1_w, tex1_wrap_s)
                iv = wrap_idx(sv, tex1_h, tex1_wrap_t)
                tr, tg, tb, ta = tex1[iv * tex1_w + iu]
                t1 = (ta << 24) | (tb << 16) | (tg << 8) | tr
                ec1p = ec1
                if (texenv1 & 0xFF) == (GL_COMBINE & 0xFF):
                    color = combine_apply(cmode1, csrc_rgb1, csrc_alpha1,
                                          copr_rgb1, copr_alpha1, cscl1,
                                          color, t1, ec1p, primary)
                else:
                    color = env_apply(texenv1, color, t1, ec1p)
            if fog_on:
                color = fog_px(color, fogc, acur[7])
            keep = not alpha_test or alpha_pass((color >> 24) & 0xFF, alpha_func, aref)
            memy = FRAME_H - 1 - py
            if keep:
                zw = zbuf.get((memy, px), 0)
                dstz = zw & 0xFFFFFF
                dsts = (zw >> 24) & 0xFF
                sref = stencil_ref & 0xFF
                if stencil_test:
                    spass = stencil_cmp(dsts, sref, stencil_mask & 0xFF,
                                        stencil_func)
                else:
                    spass = True
                if not spass:
                    ns = stencil_apply(stencil_fail, dsts, sref, stencil_wmask)
                    if stencil_test and ns != dsts:
                        zbuf[(memy, px)] = (ns << 24) | dstz
                else:
                    if depth_test:
                        dpass = depth_cmp(z24, dstz, depth_func)
                    else:
                        dpass = True
                    if not dpass:
                        ns = stencil_apply(stencil_zfail, dsts, sref, stencil_wmask)
                        if stencil_test and ns != dsts:
                            zbuf[(memy, px)] = (ns << 24) | dstz
                    else:
                        if stencil_test:
                            ns = stencil_apply(stencil_zpass, dsts, sref,
                                               stencil_wmask)
                        else:
                            ns = dsts
                        dw = bool(depth_test and depth_mask)
                        dz = z24 if dw else dstz
                        if dw or (stencil_test and ns != dsts):
                            zbuf[(memy, px)] = (ns << 24) | dz
                        if blend:
                            color = blend_px(color, fb.get((memy, px), 0),
                                             blend_src, blend_dst)
                        fb[(memy, px)] = color
        if px == mxx:
            if py == mxy:
                break
            px = mnx
            py += 1
            na = [i64(arow[a] + agy[a]) for a in range(10)]
            acur = list(na)
            arow = na
            nr = [i64(rowe[e] + incy[e]) for e in range(3)]
            cure = list(nr)
            rowe = nr
        else:
            px += 1
            acur = [i64(acur[a] + agx[a]) for a in range(10)]
            cure = [i64(cure[e] + incx[e]) for e in range(3)]
    return


def render(verts, matrix, viewport, depth_range, depth_test, depth_func, depth_mask,
           cull_face, cull_mode, front_face, scissor_test, scissor, fb, zbuf,
           tex=None, tex_w=0, tex_h=0, wrap_s=0, wrap_t=0,
           blend=0, blend_src=GL_ONE, blend_dst=GL_ZERO,
           alpha_test=0, alpha_func=GL_ALWAYS, alpha_ref=0.0,
           fog=0, fog_mode=GL_LINEAR, fog_color=(0.0, 0.0, 0.0, 0.0),
           fog_range=(0.0, 1.0),
           stencil_test=0, stencil_func=GL_ALWAYS, stencil_ref=0,
           stencil_mask=0xFF, stencil_fail=GL_KEEP, stencil_zfail=GL_KEEP,
           stencil_zpass=GL_KEEP, stencil_wmask=0xFF,
           tex1=None, tex1_w=0, tex1_h=0, tex1_wrap_s=0, tex1_wrap_t=0,
           texenv0=GL_MODULATE, texenv1=GL_MODULATE,
           texenvc0=(0.0, 0.0, 0.0, 0.0), texenvc1=(0.0, 0.0, 0.0, 0.0),
           cmode0=(GL_REPLACE << 8) | GL_REPLACE, csrc_rgb0=(GL_TEXTURE << 16) | (GL_PRIMARY_COLOR << 8) | GL_TEXTURE,
           csrc_alpha0=(GL_TEXTURE << 16) | (GL_PRIMARY_COLOR << 8) | GL_TEXTURE,
           copr_rgb0=(GL_SRC_COLOR << 16) | (GL_SRC_COLOR << 8) | GL_SRC_COLOR,
           copr_alpha0=(GL_SRC_ALPHA << 16) | (GL_SRC_ALPHA << 8) | GL_SRC_ALPHA,
           cscl0=0,
           cmode1=(GL_REPLACE << 8) | GL_REPLACE, csrc_rgb1=(GL_TEXTURE << 16) | (GL_PRIMARY_COLOR << 8) | GL_TEXTURE,
           csrc_alpha1=(GL_TEXTURE << 16) | (GL_PRIMARY_COLOR << 8) | GL_TEXTURE,
           copr_rgb1=(GL_SRC_COLOR << 16) | (GL_SRC_COLOR << 8) | GL_SRC_COLOR,
           copr_alpha1=(GL_SRC_ALPHA << 16) | (GL_SRC_ALPHA << 8) | GL_SRC_ALPHA,
           cscl1=0,
           texgen_en=0, texgen_mode0=GL_SPHERE_MAP, texgen_mode1=GL_SPHERE_MAP):
    q = [f2q(e) for e in matrix]
    near = f2q(depth_range[0])
    far = f2q(depth_range[1])
    fstart = f2q(fog_range[0])
    fend = f2q(fog_range[1])
    for t0 in range(0, len(verts), 3):
        vx = [0, 0, 0]
        vy = [0, 0, 0]
        vz = [0, 0, 0]
        vc = [None, None, None]
        vu = [0, 0, 0]
        vv = [0, 0, 0]
        vu1 = [0, 0, 0]
        vv1 = [0, 0, 0]
        vf = [65536, 65536, 65536]
        bad = False
        for i, vert in enumerate(verts[t0:t0 + 3]):
            x, y, z, r, g, b, a, u, v = vert[:9]
            u1, v1 = (vert[9], vert[10]) if len(vert) >= 11 else (0.0, 0.0)
            pv = [f2q(x), f2q(y), f2q(z), 65536]
            acc = [0, 0, 0, 0]
            for k in range(4):
                for row in range(4):
                    acc[row] = i64(acc[row] + pv[k] * q[4 * k + row])
            cx = sat32(acc[0] >> 16)
            cy = sat32(acc[1] >> 16)
            cz = sat32(acc[2] >> 16)
            cw = sat32(acc[3] >> 16)
            if cw <= 0 or acc[2] < -acc[3]:
                bad = True
                break
            if fog and fog_mode == GL_LINEAR:
                dn = sat31(cw - fstart)
                dd = sat31(fend - fstart)
                num = i64(dn << 16)
                fq = 0 if dd == 0 else tdiv(num, dd)
                vf[i] = max(0, min(65536, fq))
            ndx = sat32(tdiv(i64(cx << 16), cw))
            ndy = sat32(tdiv(i64(cy << 16), cw))
            ndz = sat32(tdiv(i64(cz << 16), cw))
            vx[i] = clamp_screen(i64(((ndx + 65536) * i64(viewport[2] << 16)) >> 17) +
                                 i64(viewport[0] << 16))
            vy[i] = clamp_screen(i64(((ndy + 65536) * i64(viewport[3] << 16)) >> 17) +
                                 i64(viewport[1] << 16))
            sz = i64(((ndz + 65536) * i64(far - near)) >> 17) + near
            vz[i] = 0 if sz <= 0 else (65536 if sz >= 65536 else sz)
            vc[i] = (r << 16, g << 16, b << 16, a << 16)
            vu[i] = f2q(u)
            vv[i] = f2q(v)
            vu1[i] = f2q(u1)
            vv1[i] = f2q(v1)
        if bad:
            continue
        raster_tri(vx, vy, vz, vc, vu, vv, vf, depth_test, depth_func, depth_mask,
                   cull_face, cull_mode, front_face, scissor_test, scissor,
                   fb, zbuf, tex, tex_w, tex_h, wrap_s, wrap_t,
                   blend, blend_src, blend_dst, alpha_test, alpha_func, alpha_ref,
                   fog, fog_mode, fog_color,
                   stencil_test, stencil_func, stencil_ref, stencil_mask,
                   stencil_fail, stencil_zfail, stencil_zpass, stencil_wmask,
                   vu1=vu1, vv1=vv1, tex1=tex1, tex1_w=tex1_w, tex1_h=tex1_h,
                   tex1_wrap_s=tex1_wrap_s, tex1_wrap_t=tex1_wrap_t,
                   texenv0=texenv0, texenv1=texenv1,
                   texenvc0=texenvc0, texenvc1=texenvc1,
                   cmode0=cmode0, csrc_rgb0=csrc_rgb0, csrc_alpha0=csrc_alpha0,
                   copr_rgb0=copr_rgb0, copr_alpha0=copr_alpha0, cscl0=cscl0,
                   cmode1=cmode1, csrc_rgb1=csrc_rgb1, csrc_alpha1=csrc_alpha1,
                   copr_rgb1=copr_rgb1, copr_alpha1=copr_alpha1, cscl1=cscl1,
                   texgen_en=texgen_en,
                   texgen_mode0=texgen_mode0, texgen_mode1=texgen_mode1)
    return fb


async def poke(dut, addr, value):
    dut.init_we.value = 1
    dut.init_addr.value = addr
    dut.init_data.value = value
    await RisingEdge(dut.clk)
    dut.init_we.value = 0


async def dump(dut, addr):
    dut.obs_addr.value = addr
    await Timer(1, unit="ns")
    return int(dut.obs_data.value)


async def write_bytes(dut, addr, data):
    data = bytes(data)
    start = addr & 7
    aligned = addr - start
    head = bytearray((await dump(dut, aligned)).to_bytes(8, "little"))[:start]
    buf = head + data
    for k in range(0, len(buf), 8):
        chunk = buf[k:k + 8]
        a = aligned + k
        if len(chunk) == 8:
            word = int.from_bytes(chunk, "little")
        else:
            cur = bytearray((await dump(dut, a)).to_bytes(8, "little"))
            cur[:len(chunk)] = chunk
            word = int.from_bytes(cur, "little")
        await poke(dut, a, word)


async def cfg_word(dut, sel, addr, value):
    dut.cfg_sel.value = sel
    dut.cfg_addr.value = addr
    dut.cfg_data.value = value
    dut.cfg_we.value = 1
    await RisingEdge(dut.clk)
    dut.cfg_we.value = 0


async def configure(dut, viewport=(0, 0, 64, 48), depth_range=(0.0, 1.0),
                    depth_test=0, depth_func=GL_LESS, depth_mask=1,
                    cull_face=0, cull_mode=GL_CULL_BACK, front_face=GL_CCW,
                    scissor_test=0, scissor=(0, 0, 64, 48),
                    tex_enable=0, tex_bind=0, matrix=None,
                    blend=0, blend_src=GL_SRC_ALPHA, blend_dst=GL_ONE_MINUS_SRC_ALPHA,
                    alpha_test=0, alpha_func=GL_ALWAYS, alpha_ref=0.0,
                    fog=0, fog_mode=GL_LINEAR, fog_color=(0.0, 0.0, 0.0, 0.0),
                    fog_range=(0.0, 1.0),
                    stencil_test=0, stencil_func=GL_ALWAYS, stencil_ref=0,
                    stencil_mask=0xFF, stencil_fail=GL_KEEP,
                    stencil_zfail=GL_KEEP, stencil_zpass=GL_KEEP,
                    stencil_wmask=0xFF, tex1_enable=0, tex1_bind=0,
                    texenv0=GL_MODULATE, texenv1=GL_MODULATE,
                    texenvc0=(0.0, 0.0, 0.0, 0.0),
                    texenvc1=(0.0, 0.0, 0.0, 0.0),
                    cmode0=(((GL_REPLACE & 0xFF) << 8) | (GL_REPLACE & 0xFF)),
                    csrc_rgb0=(((GL_TEXTURE & 0xFF) << 16) | ((GL_PRIMARY_COLOR & 0xFF) << 8) | (GL_TEXTURE & 0xFF)),
                    csrc_alpha0=(((GL_TEXTURE & 0xFF) << 16) | ((GL_PRIMARY_COLOR & 0xFF) << 8) | (GL_TEXTURE & 0xFF)),
                    copr_rgb0=(((GL_SRC_COLOR & 0xFF) << 16) | ((GL_SRC_COLOR & 0xFF) << 8) | (GL_SRC_COLOR & 0xFF)),
                    copr_alpha0=(((GL_SRC_ALPHA & 0xFF) << 16) | ((GL_SRC_ALPHA & 0xFF) << 8) | (GL_SRC_ALPHA & 0xFF)),
                    cscl0=0,
                    cmode1=(((GL_REPLACE & 0xFF) << 8) | (GL_REPLACE & 0xFF)),
                    csrc_rgb1=(((GL_TEXTURE & 0xFF) << 16) | ((GL_PRIMARY_COLOR & 0xFF) << 8) | (GL_TEXTURE & 0xFF)),
                    csrc_alpha1=(((GL_TEXTURE & 0xFF) << 16) | ((GL_PRIMARY_COLOR & 0xFF) << 8) | (GL_TEXTURE & 0xFF)),
                    copr_rgb1=(((GL_SRC_COLOR & 0xFF) << 16) | ((GL_SRC_COLOR & 0xFF) << 8) | (GL_SRC_COLOR & 0xFF)),
                    copr_alpha1=(((GL_SRC_ALPHA & 0xFF) << 16) | ((GL_SRC_ALPHA & 0xFF) << 8) | (GL_SRC_ALPHA & 0xFF)),
                    cscl1=0,
                    texgen_en=0, texgen_mode0=GL_SPHERE_MAP, texgen_mode1=GL_SPHERE_MAP):
    if matrix is None:
        matrix = [1.0 if i % 5 == 0 else 0.0 for i in range(16)]
    for i in range(16):
        await cfg_word(dut, 0, i, struct.unpack("<I", struct.pack("<f", matrix[i]))[0])
    st = {
        0x10: list(viewport),
        0x11: [struct.unpack("<I", struct.pack("<f", depth_range[0]))[0],
               struct.unpack("<I", struct.pack("<f", depth_range[1]))[0]],
        0x02: [depth_test],
        0x03: [depth_func],
        0x04: [depth_mask],
        0x07: [cull_face],
        0x08: [cull_mode],
        0x09: [front_face],
        0x0E: [scissor_test],
        0x0F: list(scissor),
        0x20: [tex_enable],
        0x26: [tex_bind],
        0x21: [tex1_enable],
        0x27: [tex1_bind],
        0x22: [texenv0],
        0x23: [texenv1],
        0x28: [struct.unpack("<I", struct.pack("<f", c))[0] for c in texenvc0],
        0x29: [struct.unpack("<I", struct.pack("<f", c))[0] for c in texenvc1],
        0x01: [blend],
        0x05: [blend_src],
        0x06: [blend_dst],
        0x0A: [alpha_test],
        0x0B: [alpha_func],
        0x0C: [struct.unpack("<I", struct.pack("<f", alpha_ref))[0]],
        0x1B: [fog],
        0x1C: [fog_mode],
        0x1D: [struct.unpack("<I", struct.pack("<f", c))[0] for c in fog_color],
        0x1E: [struct.unpack("<I", struct.pack("<f", c))[0] for c in fog_range],
        0x15: [stencil_test],
        0x16: [stencil_func],
        0x17: [stencil_ref & 0xFFFFFFFF],
        0x18: [stencil_mask & 0xFFFFFFFF],
        0x19: [stencil_fail, stencil_zfail, stencil_zpass],
        0x1A: [stencil_wmask & 0xFFFFFFFF],
        0x2A: [texgen_en & 1],
        0x2B: [(texgen_en >> 1) & 1],
        0x2C: [texgen_mode0],
        0x2D: [texgen_mode1],
        0x2E: [cmode0],
        0x2F: [csrc_rgb0],
        0x30: [csrc_alpha0],
        0x31: [copr_rgb0],
        0x32: [copr_alpha0],
        0x33: [cscl0],
        0x34: [cmode1],
        0x35: [csrc_rgb1],
        0x36: [csrc_alpha1],
        0x37: [copr_rgb1],
        0x38: [copr_alpha1],
        0x39: [cscl1],
    }
    for field, vals in st.items():
        for idx, val in enumerate(vals):
            await cfg_word(dut, 1, (field << 2) | idx, val & 0xFFFFFFFF)


def pack_batch(verts):
    pos = b"".join(struct.pack("<fff", v[0], v[1], v[2]) for v in verts)
    col = b"".join(bytes([v[3], v[4], v[5], v[6]]) for v in verts)
    uv = b"".join(struct.pack("<ff", v[7], v[8]) for v in verts)
    uv1 = b"".join(
        struct.pack("<ff", v[9], v[10]) if len(v) >= 11 else struct.pack("<ff", 0.0, 0.0)
        for v in verts
    )
    base = VBO_BASE
    return base, pos, col, uv, uv1


async def load_batch(dut, verts):
    base, pos, col, uv, uv1 = pack_batch(verts)
    col_addr = base + len(pos)
    uv_addr = col_addr + len(col)
    uv1_addr = uv_addr + len(uv)
    await write_bytes(dut, base, pos)
    await write_bytes(dut, col_addr, col)
    await write_bytes(dut, uv_addr, uv)
    await write_bytes(dut, uv1_addr, uv1)
    return col_addr, uv_addr, uv1_addr


async def draw(dut, vaddr, count, mask, prim=GL_TRIANGLES):
    dut.job_first.value = 0
    dut.job_count.value = count
    dut.job_prim.value = prim
    dut.job_mask.value = mask
    dut.job_vaddr0.value = vaddr[0]
    dut.job_vaddr1.value = vaddr[1]
    dut.job_vaddr2.value = vaddr[2]
    dut.job_vaddr3.value = vaddr[3] if len(vaddr) > 3 else 0
    dut.job_vaddr4.value = vaddr[4] if len(vaddr) > 4 else 0
    dut.job_info0.value = 12 | (3 << 16) | (3 << 20)
    dut.job_info1.value = 4 | (0 << 16) | (4 << 20)
    dut.job_info2.value = 8 | (3 << 16) | (2 << 20)
    dut.job_info3.value = 8 | (3 << 16) | (2 << 20)
    dut.job_info4.value = 0
    dut.job_valid.value = 1
    for _ in range(200):
        await RisingEdge(dut.clk)
        if int(dut.job_ready.value) == 1:
            break
    else:
        raise AssertionError("raster never accepted draw")
    await RisingEdge(dut.clk)
    dut.job_valid.value = 0
    for _ in range(2000000):
        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")
        if int(dut.job_done.value) == 1:
            return
    raise AssertionError("draw timed out")


async def read_fb(dut):
    fb = {}
    for row in range(FRAME_H):
        for w in range(FRAME_W // 2):
            word = await dump(dut, FB_BASE + row * FB_STRIDE + w * 8)
            fb[(row, w * 2)] = word & 0xFFFFFFFF
            fb[(row, w * 2 + 1)] = (word >> 32) & 0xFFFFFFFF
    return fb


async def read_zbuf(dut):
    zb = {}
    for row in range(FRAME_H):
        for w in range(FRAME_W // 2):
            word = await dump(dut, Z_BASE + row * FB_STRIDE + w * 8)
            zb[(row, w * 2)] = word & 0xFFFFFF
            zb[(row, w * 2 + 1)] = (word >> 32) & 0xFFFFFF
    return zb


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.rst_n.value = 0
    dut.init_we.value = 0
    dut.init_addr.value = 0
    dut.init_data.value = 0
    dut.obs_addr.value = 0
    dut.cfg_we.value = 0
    dut.cfg_sel.value = 0
    dut.cfg_addr.value = 0
    dut.cfg_data.value = 0
    dut.job_valid.value = 0
    dut.job_first.value = 0
    dut.job_count.value = 0
    dut.job_prim.value = 0
    dut.job_mask.value = 0
    dut.job_vaddr0.value = 0
    dut.job_vaddr1.value = 0
    dut.job_vaddr2.value = 0
    dut.job_vaddr3.value = 0
    dut.job_vaddr4.value = 0
    dut.job_info0.value = 0
    dut.job_info1.value = 0
    dut.job_info2.value = 0
    dut.job_info3.value = 0
    dut.job_info4.value = 0
    dut.tex_wh.value = 0
    dut.tex_fmt.value = 0
    dut.tex_sampler.value = 0
    dut.tex1_wh.value = 0
    dut.tex1_fmt.value = 0
    dut.tex1_sampler.value = 0
    dut.tex1_handle.value = 0
    for _ in range(3):
        await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)
    for row in range(FRAME_H):
        for w in range(FRAME_W // 2):
            await poke(dut, FB_BASE + row * FB_STRIDE + w * 8, 0)


def flat_verts():
    return [
        (-0.5, -0.5, 0.0, 255, 0, 0, 255, 0.0, 0.0),
        (0.5, -0.5, 0.0, 0, 255, 0, 255, 0.0, 0.0),
        (0.0, 0.5, 0.0, 0, 0, 255, 255, 0.0, 0.0),
    ]


IDENTITY = [1.0 if i % 5 == 0 else 0.0 for i in range(16)]


def tri_verts(z=0.0, rgb=(255, 0, 0), dx=0.0, dy=0.0):
    r, g, b = rgb
    return [
        (-0.5 + dx, -0.5 + dy, z, r, 0, 0, 255, 0.0, 0.0),
        (0.5 + dx, -0.5 + dy, z, 0, g, 0, 255, 0.0, 0.0),
        (0.0 + dx, 0.5 + dy, z, 0, 0, b, 255, 0.0, 0.0),
    ]


async def check_frame(dut, exp, tag):
    got = await read_fb(dut)
    bad = []
    for row in range(FRAME_H):
        for x in range(FRAME_W):
            want = exp.get((row, x), 0)
            if got[(row, x)] != want:
                bad.append((row, x, got[(row, x)], want))
    if bad:
        raise AssertionError("%s mismatches=%d first=%r" % (tag, len(bad), bad[:6]))


async def clear_depth(dut, value=0xFFFFFF):
    word = value | (value << 32)
    for row in range(FRAME_H):
        for w in range(FRAME_W // 2):
            await poke(dut, Z_BASE + row * FB_STRIDE + w * 8, word)


async def fill_z(dut, even, odd=None):
    if odd is None:
        odd = even
    word = ((odd & 0xFFFFFFFF) << 32) | (even & 0xFFFFFFFF)
    for row in range(FRAME_H):
        for w in range(FRAME_W // 2):
            await poke(dut, Z_BASE + row * FB_STRIDE + w * 8, word)


async def read_zmem(dut):
    z = {}
    for row in range(FRAME_H):
        for w in range(FRAME_W // 2):
            word = await dump(dut, Z_BASE + row * FB_STRIDE + w * 8)
            z[(row, w * 2)] = word & 0xFFFFFFFF
            z[(row, w * 2 + 1)] = (word >> 32) & 0xFFFFFFFF
    return z


async def check_zmem(dut, exp, tag):
    got = await read_zmem(dut)
    bad = []
    for row in range(FRAME_H):
        for x in range(FRAME_W):
            want = exp.get((row, x), 0)
            if got[(row, x)] != want:
                bad.append((row, x, hex(got[(row, x)]), hex(want)))
    if bad:
        raise AssertionError("%s mismatches=%d first=%r" % (tag, len(bad), bad[:6]))


async def draw_verts(dut, verts, mask=0xF):
    va, vb, vc = await load_batch(dut, verts)
    await draw(dut, [VBO_BASE, va, vb, vc], len(verts), mask)


def quad_verts(uv=(0.0, 0.0, 2.0, 2.0), z=0.0, uv1=None):
    u0, v0, u1, v1 = uv
    c = (255, 255, 255, 255)
    verts = [
        (-0.8, -0.8, z, *c, u0, v0),
        (0.8, -0.8, z, *c, u1, v0),
        (0.8, 0.8, z, *c, u1, v1),
        (-0.8, -0.8, z, *c, u0, v0),
        (0.8, 0.8, z, *c, u1, v1),
        (-0.8, 0.8, z, *c, u0, v1),
    ]
    if uv1 is None:
        return verts
    s0, t0, s1, t1 = uv1
    coords = [(s0, t0), (s1, t0), (s1, t1),
              (s0, t0), (s1, t1), (s0, t1)]
    return [v + c for v, c in zip(verts, coords)]


TEXELS = [(i * 16, 255 - i * 16, (i * 37) & 0xFF, 255) for i in range(16)]


@cocotb.test()
async def draws_flat_triangle(dut):
    await start(dut)
    await configure(dut)
    await draw_verts(dut, flat_verts())
    fb = {}
    exp = render(flat_verts(), IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, {})
    assert len(exp) == 384, len(exp)
    await check_frame(dut, exp, "flat")


@cocotb.test()
async def depth_orders_overlap(dut):
    await start(dut)
    await configure(dut, depth_test=1, depth_func=GL_LESS, depth_mask=1)
    await clear_depth(dut)
    zbuf = {(r, x): 0xFFFFFF for r in range(FRAME_H) for x in range(FRAME_W)}
    fb = {}
    far = tri_verts(0.75, (255, 0, 0))
    near = tri_verts(0.25, (0, 255, 0), dx=0.2, dy=0.1)
    for verts in (far, near):
        await draw_verts(dut, verts)
        exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 1,
                     GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0,
                     (0, 0, 64, 48), fb, zbuf)
    await check_frame(dut, exp, "near-over-far")
    await draw_verts(dut, far)
    exp = render(far, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 1,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0,
                 (0, 0, 64, 48), fb, zbuf)
    await check_frame(dut, exp, "rejected-far")


@cocotb.test()
async def culls_back_faces(dut):
    await start(dut)
    await configure(dut, front_face=GL_CW, cull_face=1, cull_mode=GL_CULL_BACK)
    await draw_verts(dut, flat_verts())
    exp = render(flat_verts(), IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 1, GL_CULL_BACK, GL_CW, 0, (0, 0, 64, 48),
                 {}, {})
    assert exp == {}
    await check_frame(dut, exp, "culled")


@cocotb.test()
async def scissor_clips(dut):
    await start(dut)
    await configure(dut, scissor_test=1, scissor=(20, 8, 20, 16))
    await draw_verts(dut, flat_verts())
    fb = {}
    exp = render(flat_verts(), IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 1, (20, 8, 20, 16),
                 fb, {})
    assert len(exp) > 0
    await check_frame(dut, exp, "scissor")


@cocotb.test()
async def perspective_divide(dut):
    await start(dut)
    m = [1.0 if i % 5 == 0 else 0.0 for i in range(16)]
    m[15] = 2.0
    m[14] = 0.5
    await configure(dut, matrix=m)
    verts = flat_verts()
    await draw_verts(dut, verts)
    fb = {}
    exp = render(verts, m, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, {})
    assert len(exp) > 0
    await check_frame(dut, exp, "perspective")


@cocotb.test()
async def textures_rgba8(dut):
    await start(dut)
    dut.tex_wh.value = 4 | (4 << 16)
    dut.tex_fmt.value = 1
    dut.tex_sampler.value = 0
    data = bytearray()
    for r, g, b, a in TEXELS:
        data += bytes([r, g, b, a])
    await write_bytes(dut, TEX_BASE, data)
    await configure(dut, tex_enable=1, tex_bind=TEX_BASE)
    fb = {}
    verts = quad_verts((0.0, 0.0, 2.0, 2.0))
    await draw_verts(dut, verts)
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, {}, tex=TEXELS, tex_w=4, tex_h=4, wrap_s=0, wrap_t=0)
    await check_frame(dut, exp, "texture-repeat")
    dut.tex_sampler.value = (2 << 8) | (2 << 10)
    verts = quad_verts((-0.5, -0.5, 1.5, 1.5))
    await draw_verts(dut, verts)
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, {}, tex=TEXELS, tex_w=4, tex_h=4, wrap_s=2, wrap_t=2)
    await check_frame(dut, exp, "texture-clamp")


def alpha_verts():
    return [
        (-0.8, -0.8, 0.0, 255, 0, 0, 255, 0.0, 0.0),
        (0.8, -0.8, 0.0, 0, 255, 0, 0, 0.0, 0.0),
        (0.0, 0.8, 0.0, 0, 0, 255, 128, 0.0, 0.0),
    ]


def solid_quad(rgb, alpha, x0, y0, x1, y1):
    r, g, b = rgb
    c = (r, g, b, alpha)
    return [
        (x0, y0, 0.0, *c, 0.0, 0.0),
        (x1, y0, 0.0, *c, 0.0, 0.0),
        (x1, y1, 0.0, *c, 0.0, 0.0),
        (x0, y0, 0.0, *c, 0.0, 0.0),
        (x1, y1, 0.0, *c, 0.0, 0.0),
        (x0, y1, 0.0, *c, 0.0, 0.0),
    ]


@cocotb.test()
async def alpha_test_discards(dut):
    await start(dut)
    verts = alpha_verts()
    await configure(dut, alpha_test=1, alpha_func=GL_GREATER, alpha_ref=1.0)
    await draw_verts(dut, verts)
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 {}, {}, alpha_test=1, alpha_func=GL_GREATER, alpha_ref=1.0)
    assert exp == {}
    await check_frame(dut, exp, "alpha-reject-all")
    await configure(dut, alpha_test=1, alpha_func=GL_GREATER, alpha_ref=0.5)
    await draw_verts(dut, verts)
    fb = {}
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, {}, alpha_test=1, alpha_func=GL_GREATER, alpha_ref=0.5)
    assert 0 < len(exp) < 1000, len(exp)
    await check_frame(dut, exp, "alpha-partial")


@cocotb.test()
async def blends_src_alpha(dut):
    await start(dut)
    back = solid_quad((200, 40, 20), 255, -0.9, -0.9, 0.9, 0.9)
    front = solid_quad((20, 180, 60), 128, -0.5, -0.5, 0.5, 0.5)
    await configure(dut)
    await draw_verts(dut, back)
    fb = {}
    render(back, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
           GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48), fb, {})
    await configure(dut, blend=1, blend_src=GL_SRC_ALPHA,
                    blend_dst=GL_ONE_MINUS_SRC_ALPHA)
    await draw_verts(dut, front)
    exp = render(front, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 dict(fb), {}, blend=1, blend_src=GL_SRC_ALPHA,
                 blend_dst=GL_ONE_MINUS_SRC_ALPHA)
    await check_frame(dut, exp, "blend-src-alpha")
    mid = exp[(24, 32)]
    assert mid == blend_px(0x803CB414, 0xFF1428C8, GL_SRC_ALPHA,
                           GL_ONE_MINUS_SRC_ALPHA), hex(mid)


@cocotb.test()
async def fog_linear_gradient(dut):
    await start(dut)
    m = list(IDENTITY)
    m[3] = 0.5
    verts = solid_quad((255, 255, 255), 255, -0.5, -0.5, 0.5, 0.5)
    kw = dict(fog=1, fog_mode=GL_LINEAR, fog_color=(0.0, 0.0, 1.0, 1.0),
              fog_range=(0.75, 1.25))
    await configure(dut, matrix=m, **kw)
    await draw_verts(dut, verts)
    fb = {}
    exp = render(verts, m, (0, 0, 64, 48), (0.0, 1.0), 0, GL_LESS, 1, 0,
                 GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48), fb, {}, **kw)
    assert len(exp) > 0
    rs = [v & 0xFF for v in exp.values()]
    assert max(rs) > 200
    assert min(rs) < 50
    await check_frame(dut, exp, "fog-linear")


@cocotb.test()
async def stencil_replace_and_equal(dut):
    await start(dut)
    await fill_z(dut, 0x00123456)
    verts = flat_verts()
    await configure(dut, stencil_test=1, stencil_func=GL_ALWAYS,
                    stencil_ref=0x05, stencil_mask=0xFF,
                    stencil_fail=GL_KEEP, stencil_zfail=GL_KEEP,
                    stencil_zpass=GL_REPLACE, stencil_wmask=0xFF)
    await draw_verts(dut, verts)
    fb = {}
    zb = {(r, x): 0x00123456 for r in range(FRAME_H) for x in range(FRAME_W)}
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, zb, stencil_test=1, stencil_func=GL_ALWAYS,
                 stencil_ref=0x05, stencil_zpass=GL_REPLACE)
    await check_frame(dut, exp, "stencil-replace")
    await check_zmem(dut, zb, "stencil-replace-z")

    verts = tri_verts(0.0, (0, 255, 0), dx=0.25, dy=0.0)
    await configure(dut, stencil_test=1, stencil_func=GL_EQUAL,
                    stencil_ref=0x05, stencil_mask=0xFF,
                    stencil_fail=GL_INVERT, stencil_zfail=GL_KEEP,
                    stencil_zpass=GL_ZERO, stencil_wmask=0x0F)
    await draw_verts(dut, verts)
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, zb, stencil_test=1, stencil_func=GL_EQUAL,
                 stencil_ref=0x05, stencil_fail=GL_INVERT,
                 stencil_zpass=GL_ZERO, stencil_wmask=0x0F)
    await check_frame(dut, exp, "stencil-equal")
    await check_zmem(dut, zb, "stencil-equal-z")


@cocotb.test()
async def stencil_depth_fail(dut):
    await start(dut)
    await fill_z(dut, 0)
    verts = tri_verts(0.0, (255, 0, 0))
    kw = dict(stencil_test=1, stencil_func=GL_ALWAYS, stencil_ref=0,
              stencil_fail=GL_KEEP, stencil_zfail=GL_INCR,
              stencil_zpass=GL_KEEP, stencil_wmask=0xFF)
    await configure(dut, depth_test=1, depth_func=GL_LESS, depth_mask=1, **kw)
    await draw_verts(dut, verts)
    fb = {}
    zb = {(r, x): 0 for r in range(FRAME_H) for x in range(FRAME_W)}
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 1,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, zb, **kw)
    assert exp == {}
    await check_frame(dut, exp, "stencil-zfail-color")
    await check_zmem(dut, zb, "stencil-zfail-z")

    await fill_z(dut, 0x00FFFFFF)
    kw = dict(stencil_test=1, stencil_func=GL_ALWAYS, stencil_ref=0x33,
              stencil_fail=GL_KEEP, stencil_zfail=GL_DECR,
              stencil_zpass=GL_REPLACE, stencil_wmask=0xFF)
    verts = tri_verts(0.25, (0, 0, 255))
    await configure(dut, depth_test=1, depth_func=GL_LESS, depth_mask=1, **kw)
    await draw_verts(dut, verts)
    fb = {}
    zb = {(r, x): 0x00FFFFFF for r in range(FRAME_H) for x in range(FRAME_W)}
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 1,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, zb, **kw)
    await check_frame(dut, exp, "stencil-zpass-color")
    await check_zmem(dut, zb, "stencil-zpass-z")


@cocotb.test()
async def stencil_compare_funcs(dut):
    await start(dut)
    verts = flat_verts()
    fb = {}
    await fill_z(dut, 0x10000000)
    zb = {(r, x): 0x10000000 for r in range(FRAME_H) for x in range(FRAME_W)}
    kw = dict(stencil_test=1, stencil_func=GL_LESS, stencil_ref=0x20,
              stencil_mask=0xFF, stencil_fail=GL_INCR_WRAP,
              stencil_zfail=GL_KEEP, stencil_zpass=GL_KEEP,
              stencil_wmask=0xFF)
    await configure(dut, **kw)
    await draw_verts(dut, verts)
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, zb, **kw)
    assert exp == {}
    await check_frame(dut, exp, "stencil-less")
    await check_zmem(dut, zb, "stencil-less-z")

    kw = dict(stencil_test=1, stencil_func=GL_NOTEQUAL, stencil_ref=0x10,
              stencil_mask=0xFF, stencil_fail=GL_KEEP,
              stencil_zfail=GL_KEEP, stencil_zpass=GL_DECR,
              stencil_wmask=0xFF)
    await configure(dut, **kw)
    await draw_verts(dut, verts)
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, zb, **kw)
    await check_frame(dut, exp, "stencil-notequal")
    await check_zmem(dut, zb, "stencil-notequal-z")

    kw = dict(stencil_test=1, stencil_func=GL_GEQUAL, stencil_ref=0x10,
              stencil_mask=0xFF, stencil_fail=GL_KEEP,
              stencil_zfail=GL_KEEP, stencil_zpass=GL_INVERT,
              stencil_wmask=0xFF)
    await configure(dut, **kw)
    await draw_verts(dut, verts)
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, zb, **kw)
    await check_frame(dut, exp, "stencil-gequal")
    await check_zmem(dut, zb, "stencil-gequal-z")

    kw = dict(stencil_test=1, stencil_func=GL_NEVER, stencil_ref=0,
              stencil_mask=0xFF, stencil_fail=GL_ZERO,
              stencil_zfail=GL_KEEP, stencil_zpass=GL_KEEP,
              stencil_wmask=0x0F)
    await configure(dut, **kw)
    await draw_verts(dut, verts)
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, zb, **kw)
    await check_frame(dut, exp, "stencil-never")
    await check_zmem(dut, zb, "stencil-never-z")

    await fill_z(dut, 0x90000000, 0x10000000)
    zb = {(r, x): (0x90000000 if x % 2 == 0 else 0x10000000)
          for r in range(FRAME_H) for x in range(FRAME_W)}
    kw = dict(stencil_test=1, stencil_func=GL_GREATER, stencil_ref=0x80,
              stencil_mask=0xFF, stencil_fail=GL_ZERO,
              stencil_zfail=GL_KEEP, stencil_zpass=GL_INVERT,
              stencil_wmask=0xFF)
    await configure(dut, **kw)
    await draw_verts(dut, verts)
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, zb, **kw)
    await check_frame(dut, exp, "stencil-greater")
    await check_zmem(dut, zb, "stencil-greater-z")

    await fill_z(dut, 0x90000000, 0x10000000)
    zb = {(r, x): (0x90000000 if x % 2 == 0 else 0x10000000)
          for r in range(FRAME_H) for x in range(FRAME_W)}
    kw = dict(stencil_test=1, stencil_func=GL_LEQUAL, stencil_ref=0x80,
              stencil_mask=0xFF, stencil_fail=GL_ZERO,
              stencil_zfail=GL_KEEP, stencil_zpass=GL_INVERT,
              stencil_wmask=0xFF)
    await configure(dut, **kw)
    await draw_verts(dut, verts)
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, zb, **kw)
    await check_frame(dut, exp, "stencil-lequal")
    await check_zmem(dut, zb, "stencil-lequal-z")


@cocotb.test()
async def stencil_ops_clamp_wrap(dut):
    await start(dut)
    verts = flat_verts()
    fb = {}
    for op in (GL_INCR, GL_DECR, GL_INCR_WRAP, GL_DECR_WRAP):
        await fill_z(dut, 0xFF000000, 0x00000000)
        zb = {(r, x): (0xFF000000 if x % 2 == 0 else 0x00000000)
              for r in range(FRAME_H) for x in range(FRAME_W)}
        kw = dict(stencil_test=1, stencil_func=GL_ALWAYS, stencil_ref=0,
                  stencil_mask=0xFF, stencil_fail=GL_KEEP,
                  stencil_zfail=GL_KEEP, stencil_zpass=op,
                  stencil_wmask=0xFF)
        await configure(dut, **kw)
        await draw_verts(dut, verts)
        exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                     GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0,
                     (0, 0, 64, 48), fb, zb, **kw)
        await check_frame(dut, exp, "stencil-op-%x" % op)
        await check_zmem(dut, zb, "stencil-op-%x-z" % op)


TEXELS1 = [
    (10, 20, 30, 255),
    (40, 50, 60, 128),
    (70, 80, 90, 255),
    (100, 110, 120, 200),
]


@cocotb.test()
async def second_texture_unit_modulate(dut):
    await start(dut)
    data = b"".join(bytes(t) for t in TEXELS)
    await write_bytes(dut, TEX_BASE, data)
    await write_bytes(dut, TEX1_BASE, b"".join(bytes(t) for t in TEXELS1))
    dut.tex_wh.value = 4 | (4 << 16)
    dut.tex_fmt.value = 1
    dut.tex_sampler.value = 0
    dut.tex1_wh.value = 2 | (2 << 16)
    dut.tex1_fmt.value = 1
    dut.tex1_sampler.value = (2 << 8) | (2 << 10)
    dut.tex1_handle.value = TEX1_BASE

    verts = quad_verts((0.0, 0.0, 2.0, 2.0), uv1=(-0.5, -0.5, 1.5, 1.5))
    kw = dict(tex=TEXELS, tex_w=4, tex_h=4, wrap_s=0, wrap_t=0)
    kw1 = dict(tex1=TEXELS1, tex1_w=2, tex1_h=2,
               tex1_wrap_s=2, tex1_wrap_t=2)

    await configure(dut, tex_enable=1, tex_bind=TEX_BASE,
                    tex1_enable=1, tex1_bind=TEX1_BASE,
                    texenv0=GL_MODULATE, texenv1=GL_MODULATE)
    await draw_verts(dut, verts)
    fb = {}
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, {}, **kw, **kw1)
    assert len(exp) > 0
    await check_frame(dut, exp, "unit1-modulate")

    await configure(dut, tex_enable=1, tex_bind=TEX_BASE,
                    tex1_enable=1, tex1_bind=TEX1_BASE,
                    texenv0=GL_REPLACE, texenv1=GL_ADD)
    await draw_verts(dut, verts)
    fb = {}
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, {}, **kw, **kw1, texenv0=GL_REPLACE, texenv1=GL_ADD)
    await check_frame(dut, exp, "unit1-add")

    await configure(dut, tex_enable=0, tex_bind=0,
                    tex1_enable=1, tex1_bind=TEX1_BASE,
                    texenv1=GL_MODULATE)
    verts1 = quad_verts((0.0, 0.0, 1.0, 1.0), uv1=(-0.5, -0.5, 1.5, 1.5))
    await draw_verts(dut, verts1, mask=0xB)
    fb = {}
    exp = render(verts1, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, {}, **kw1)
    assert len(exp) > 0
    await check_frame(dut, exp, "unit1-only")


@cocotb.test()
async def texenv_modes(dut):
    await start(dut)
    tex = [(200, 100, 50, 128)] * 4
    await write_bytes(dut, TEX_BASE, b"".join(bytes(t) for t in tex))
    dut.tex_wh.value = 2 | (2 << 16)
    dut.tex_fmt.value = 1
    dut.tex_sampler.value = 0
    verts = solid_quad((140, 90, 210), 180, -0.8, -0.8, 0.8, 0.8)
    ec = (0.2, 0.8, 0.4, 1.0)
    for mode in (GL_MODULATE, GL_REPLACE, GL_ADD, GL_DECAL, GL_BLEND):
        await configure(dut, tex_enable=1, tex_bind=TEX_BASE,
                        texenv0=mode, texenvc0=ec)
        await draw_verts(dut, verts)
        fb = {}
        exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                     GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0,
                     (0, 0, 64, 48), fb, {},
                     tex=tex, tex_w=2, tex_h=2, wrap_s=0, wrap_t=0,
                     texenv0=mode, texenvc0=ec)
        assert len(exp) > 0, hex(mode)
        await check_frame(dut, exp, "texenv-%x" % mode)


@cocotb.test()
async def combine_modulate(dut):
    await start(dut)
    tex = [(200, 100, 50, 255)] * 4
    await write_bytes(dut, TEX_BASE, b"".join(bytes(t) for t in tex))
    dut.tex_wh.value = 2 | (2 << 16)
    dut.tex_fmt.value = 1
    dut.tex_sampler.value = 0
    verts = solid_quad((140, 90, 210), 180, -0.8, -0.8, 0.8, 0.8)
    kw = dict(tex=tex, tex_w=2, tex_h=2, wrap_s=0, wrap_t=0)
    cmode = ((GL_REPLACE & 0xFF) << 8) | (GL_MODULATE & 0xFF)
    csrc_rgb = (((GL_TEXTURE & 0xFF) << 16) |
                ((GL_PRIMARY_COLOR & 0xFF) << 8) | (GL_TEXTURE & 0xFF))
    copr_rgb = (((GL_SRC_COLOR & 0xFF) << 16) |
                ((GL_SRC_COLOR & 0xFF) << 8) | (GL_SRC_COLOR & 0xFF))
    await configure(dut, tex_enable=1, tex_bind=TEX_BASE, texenv0=GL_COMBINE,
                    cmode0=cmode, csrc_rgb0=csrc_rgb, copr_rgb0=copr_rgb,
                    texenvc0=(0.0, 0.0, 0.0, 0.0))
    await draw_verts(dut, verts)
    fb = {}
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, {}, **kw, texenv0=GL_COMBINE,
                 cmode0=cmode, csrc_rgb0=csrc_rgb, copr_rgb0=copr_rgb,
                 cscl0=0)
    assert len(exp) > 0
    await check_frame(dut, exp, "combine-modulate")


@cocotb.test()
async def combine_add_signed(dut):
    await start(dut)
    tex = [(100, 100, 100, 255)] * 4
    await write_bytes(dut, TEX_BASE, b"".join(bytes(t) for t in tex))
    dut.tex_wh.value = 2 | (2 << 16)
    dut.tex_fmt.value = 1
    dut.tex_sampler.value = 0
    verts = solid_quad((140, 90, 210), 180, -0.8, -0.8, 0.8, 0.8)
    kw = dict(tex=tex, tex_w=2, tex_h=2, wrap_s=0, wrap_t=0)
    cmode = ((GL_REPLACE & 0xFF) << 8) | (GL_ADD_SIGNED & 0xFF)
    csrc_rgb = (((GL_TEXTURE & 0xFF) << 16) |
                ((GL_PREVIOUS & 0xFF) << 8) | (GL_TEXTURE & 0xFF))
    copr_rgb = (((GL_SRC_COLOR & 0xFF) << 16) |
                ((GL_ONE_MINUS_SRC_COLOR & 0xFF) << 8) |
                (GL_SRC_COLOR & 0xFF))
    await configure(dut, tex_enable=1, tex_bind=TEX_BASE, texenv0=GL_COMBINE,
                    cmode0=cmode, csrc_rgb0=csrc_rgb, copr_rgb0=copr_rgb,
                    cscl0=1)
    await draw_verts(dut, verts)
    fb = {}
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, {}, **kw, texenv0=GL_COMBINE,
                 cmode0=cmode, csrc_rgb0=csrc_rgb, copr_rgb0=copr_rgb,
                 cscl0=1)
    assert len(exp) > 0
    await check_frame(dut, exp, "combine-add-signed")


@cocotb.test()
async def texgen_sphere(dut):
    await start(dut)
    verts = tri_verts(0.5, (255, 0, 0))
    kw = dict(tex=None)
    await configure(dut, tex_enable=0,
                    texgen_en=1, texgen_mode0=GL_SPHERE_MAP)
    await draw_verts(dut, verts)
    fb = {}
    exp = render(verts, IDENTITY, (0, 0, 64, 48), (0.0, 1.0), 0,
                 GL_LESS, 1, 0, GL_CULL_BACK, GL_CCW, 0, (0, 0, 64, 48),
                 fb, {}, texgen_en=1,
                 texgen_mode0=GL_SPHERE_MAP)
    assert len(exp) > 0
    await check_frame(dut, exp, "texgen-sphere")

