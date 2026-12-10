from mav._clib import OptionalOpaquePointer
from mav.ffmpeg.swscale.swscale import SwsContext, SwsDither
from mav.ffmpeg.avutil.pixfmt import AVPixelFormat
from mav.ffmpeg import avutil
from mav.ffmpeg import swscale
from mav.ffmpeg.avutil.frame import AVFrame
from mav.ffmpeg.swscale.swscale import SwsFlags

# Nullable C handles (`T*`), as returned by / passed to FFmpeg.
comptime Ptr[T: AnyType] = Optional[Pointer[T, MutUntrackedOrigin]]
comptime ImmPtr[T: AnyType] = Optional[Pointer[T, ImmUntrackedOrigin]]

# BITEXACT + ACCURATE_RND: YUV→RGB rounding can otherwise differ by ±1 between
# SIMD implementations (e.g. AArch64 NEON vs x86), breaking pixel-exact tests.
comptime SCALE_FLAGS = SwsFlags(
    SwsFlags.SWS_BICUBIC.value
    | SwsFlags.SWS_ACCURATE_RND.value
    | SwsFlags.SWS_BITEXACT.value
)


def convert_format(
    src_frame: Ptr[AVFrame],
    dst_frame: Ptr[AVFrame],
    mut sws_ctx: Ptr[SwsContext],
    src_format: AVPixelFormat.ENUM_DTYPE,
    dst_format: AVPixelFormat.ENUM_DTYPE,
) raises:
    ref src = src_frame.value()[]
    ref dst = dst_frame.value()[]
    var src_w = src.width
    var src_h = src.height
    var dst_w = dst.width
    var dst_h = dst.height

    if not sws_ctx:
        sws_ctx = swscale.sws_getContext(
            src_w,
            src_h,
            src_format,
            dst_w,
            dst_h,
            dst_format,
            SCALE_FLAGS.value,
            None,
            None,
            None,
        )
        if not sws_ctx:
            raise Error("Failed to initialize conversion context")
        # RGB8 (e.g. GIF): libswscale may dither when packing to 3:3:2; match CLI `-sws_dither none`.
        if dst_format == AVPixelFormat.AV_PIX_FMT_RGB8._value:
            sws_ctx.value()[].dither = SwsDither.SWS_DITHER_NONE.value

    var res = swscale.sws_scale_frame(sws_ctx, dst_frame, src_frame.as_imm())
    if res < 0:
        raise Error("Failed to scale image: {}".format(avutil.av_err2str(res)))
