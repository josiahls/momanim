from std.ffi import c_uchar, c_char, c_int, c_long_long
from std.sys._libc_errno import ErrNo
from std.pathlib import Path
from mav.ffmpeg.avcodec.packet import AVPacket
from mav.ffmpeg import avformat
from mav.ffmpeg import avcodec
from mav.ffmpeg import avutil
from mav.ffmpeg import swscale
from mav.ffmpeg import swrsample
from mav.ffmpeg.avformat import AVFormatContext
from mav.ffmpeg.avutil.dict import AVDictionary
from mav.ffmpeg.avcodec.defs import AV_INPUT_BUFFER_PADDING_SIZE
from mav.ffmpeg.avutil.avutil import AV_NOPTS_VALUE
from std.memory import unsafe_memset
from mav.ffmpeg.avcodec.avcodec import AVCodecContext
from mav.ffmpeg.avutil.frame import AVFrame
from mav.ffmpeg.avutil.error import AVERROR, AVERROR_EOF
from mav.ffmpeg.avutil.pixfmt import AVPixelFormat
from mav.ffmpeg.avutil.rational import AVRational
from std.logger.logger import Logger, Level, default_level
from mav.ffmpeg.avutil.pixfmt import AVColorRange, AVColorSpace
from mav.ffmpeg.swscale.swscale import SwsContext
from std.memory.alloc import unsafe_alloc
from std.math import align_up
from std.sys.info import size_of
from mav._clib import OptionalOpaquePointer

from momanim.io_backends.mav.utils import convert_format, Ptr, ImmPtr

from momanim.io_backends.image import Image

from momanim.constants import ColorSpace

comptime _logger = Logger[level=default_level]()


@always_inline
def _check(ret: c_int, msg: StringLiteral) raises:
    if ret < 0:
        raise Error(msg.format(avutil.av_err2str(ret)))


def alloc_frame(
    pix_fmt: AVPixelFormat.ENUM_DTYPE,
    width: c_int,
    height: c_int,
    colorspace: c_int,
) raises -> Ptr[AVFrame]:
    var frame = avutil.av_frame_alloc()
    if not frame:
        raise Error("Failed to allocate frame")
    frame.value()[].format = pix_fmt
    frame.value()[].width = width
    frame.value()[].height = height
    frame.value()[].colorspace = colorspace

    _check(
        avutil.av_frame_get_buffer(frame, 0),
        "Failed to allocate frame buffer: {}",
    )

    return frame


def alloc_frame(codec_ctx: Ptr[AVCodecContext]) raises -> Ptr[AVFrame]:
    ref c = codec_ctx.value()[]
    return alloc_frame(c.pix_fmt, c.width, c.height, c.color_space)


def encode(
    enc_ctx: Ptr[AVCodecContext],
    frame: ImmPtr[AVFrame],
    pkt: Ptr[AVPacket],
    mut outfile: FileHandle,
) raises:
    var ret = avcodec.avcodec_send_frame(enc_ctx, frame)
    if ret < 0:
        raise Error("Failed to send frame for encoding: ", ret)

    while ret >= 0:
        ret = avcodec.avcodec_receive_packet(enc_ctx, pkt)
        if ret == AVERROR(ErrNo.EAGAIN.value) or ret == Int32(AVERROR_EOF):
            break

        ref p = pkt.value()[]
        outfile.write_bytes(
            Span(
                unsafe_ptr=p.data.value().as_imm(),
                length=Int(p.size),
            )
        )
        avcodec.av_packet_unref(pkt)


def get_pix_fmt_from_extension(
    extension: String,
) raises -> AVPixelFormat.ENUM_DTYPE:
    if extension == ".png":
        return AVPixelFormat.AV_PIX_FMT_RGB24._value
    elif extension == ".jpg" or extension == ".jpeg":
        return AVPixelFormat.AV_PIX_FMT_YUV420P._value
    else:
        raise Error("Unsupported extension: ", extension)


def image_write(image: Image, path: Path) raises:
    """Saves an image to a file.

    Args:
        image: The image to save.
        path: The path to save the image to.
    """
    _logger.info("Saving image to path: ", path)

    var dict: Optional[Pointer[AVDictionary, MutUntrackedOrigin]] = None
    var dict_ptr = unsafe_alloc[
        Optional[Pointer[AVDictionary, MutUntrackedOrigin]]
    ](1)
    dict_ptr[] = dict
    var suffix = path.suffix()
    var codec_name = suffix
    if suffix == ".jpeg" or suffix == ".jpg":
        codec_name = "mjpeg"

    var sws_ctx: Ptr[SwsContext] = None
    var codec = avcodec.avcodec_find_encoder_by_name(codec_name)
    var context = avcodec.avcodec_alloc_context3(codec)
    if not context:
        raise Error("Failed to allocate codec context")
    ref ctx = context.value()[]
    ctx.time_base = AVRational(num=1, den=25)
    var from_fmt: AVPixelFormat.ENUM_DTYPE
    match image.image_space:
        case .RGB_u24:
            from_fmt = AVPixelFormat.AV_PIX_FMT_RGB24._value
        case .RGBA_f128:
            from_fmt = AVPixelFormat.AV_PIX_FMT_RGBA._value
        case .YUV_420P:
            from_fmt = AVPixelFormat.AV_PIX_FMT_YUV420P._value
        case .GREY_u8:
            from_fmt = AVPixelFormat.AV_PIX_FMT_GRAY8._value
        case .GREY_f32:
            from_fmt = AVPixelFormat.AV_PIX_FMT_GRAYF32BE._value
        case _:
            raise Error("Unsupported color space: ", image.image_space)
    # if image.color_space == ColorSpace.RGB_24:
    #     from_fmt = AVPixelFormat.AV_PIX_FMT_RGB24._value
    # elif image.color_space == ColorSpace.RGBA_32:
    #     from_fmt = AVPixelFormat.AV_PIX_FMT_RGBA._value
    # elif image.color_space == ColorSpace.YUV_420P:
    #     from_fmt = AVPixelFormat.AV_PIX_FMT_YUV420P._value
    # elif image.color_space == ColorSpace.GREY_8:
    #     from_fmt = AVPixelFormat.AV_PIX_FMT_GRAY8._value
    # else:
    #     raise Error("Unsupported color space: ", image.color_space)
    ctx.width = c_int(image.w)
    ctx.height = c_int(image.h)
    if "color_range" in image.io_backend_opaque_params:
        ctx.color_range = image.io_backend_opaque_params[
            "color_range"
        ].unsafe_bitcast[c_int]()[]
    else:
        print("No color range found, using default")
        ctx.color_range = AVColorRange.AVCOL_RANGE_JPEG._value
    var packet = avcodec.av_packet_alloc()
    if not packet:
        raise Error("Failed to allocate packet")

    ctx.pix_fmt = get_pix_fmt_from_extension(suffix)

    print("Opening codec")
    _check(
        avcodec.avcodec_open2(context, codec, dict_ptr),
        "Failed to open codec: {}",
    )

    # Source: packed pixels from `image` (e.g. RGBA). Do not call av_frame_get_buffer;
    # FFmpeg must not own this memory — it lives on `Image`.
    var src_frame = avutil.av_frame_alloc()
    if not src_frame:
        raise Error("Failed to allocate source frame")
    ref src = src_frame.value()[]
    src.format = from_fmt
    src.width = c_int(image.w)
    src.height = c_int(image.h)
    src.colorspace = AVColorSpace.AVCOL_SPC_RGB._value
    src.color_range = AVColorRange.AVCOL_RANGE_JPEG._value
    src.data[0] = (
        image._storage.unsafe_ptr()
        .unsafe_bitcast[UInt8]()
        .copy()
        .unsafe_mut_cast[True]()
        .unsafe_origin_cast[MutUntrackedOrigin]()
    )
    if "line_size" in image.io_backend_opaque_params:
        src.linesize[0] = c_int(
            image.io_backend_opaque_params["line_size"].unsafe_bitcast[
                c_int
            ]()[]
        )
    else:
        src.linesize[0] = c_int(
            align_up(image.w * image.ch * UInt(size_of[image.dtype]()), 16)
        )
    print("linesize: ", src.linesize[0])
    src.pts = 0

    # Destination: codec-native layout (RGB24 for PNG, YUV420P for MJPEG).
    var dst_frame = alloc_frame(context)
    _check(
        avutil.av_frame_make_writable(dst_frame),
        "Failed to make frame writable: {}",
    )
    convert_format(
        src_frame=src_frame,
        dst_frame=dst_frame,
        sws_ctx=sws_ctx,
        src_format=from_fmt,
        dst_format=ctx.pix_fmt,
    )

    with open(path, "w") as f:
        encode(
            context,
            dst_frame.as_imm(),
            packet,
            f,
        )

        encode(
            context,
            None,
            packet,
            f,
        )

        if sws_ctx:
            swscale.sws_freeContext(sws_ctx)

        avutil.av_frame_free(Pointer(to=src_frame))
        avutil.av_frame_free(Pointer(to=dst_frame))
        avcodec.av_packet_free(Pointer(to=packet))
        avcodec.avcodec_free_context(Pointer(to=context))
