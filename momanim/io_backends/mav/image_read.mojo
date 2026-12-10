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
from std.memory.alloc import unsafe_alloc
from mav.ffmpeg.avcodec.avcodec import AVCodecContext
from mav.ffmpeg.avutil.frame import AVFrame
from mav.ffmpeg.avutil.error import AVERROR, AVERROR_EOF
from mav.ffmpeg.avutil.pixfmt import AVPixelFormat
from mav.ffmpeg.avutil.rational import AVRational
from mav.ffmpeg.avutil.pixfmt import AVColorRange
from std.logger.logger import Logger, Level, DEFAULT_LEVEL
from mav._clib import OptionalOpaquePointer

from std.testing import assert_equal

from momanim.io_backends.image import Image
from momanim.constants import ColorSpace
from momanim.io_backends.mav.utils import Ptr, ImmPtr

comptime _logger = Logger[level=DEFAULT_LEVEL]()


@fieldwise_init
struct ImageInfo(Writable):
    var width: c_int
    var height: c_int
    var format: AVPixelFormat.ENUM_DTYPE
    var ch: c_int
    "N color channels."
    var color_range: c_int
    """An enum value from AVColorRange.

    See:
       https://ffmpeg.org//doxygen/trunk/pixfmt_8h.html#a3da0bf691418bc22c4bcbe6583ad589a
    
    
    """
    var line_size: c_int

    def __init__(out self):
        self.width = 0
        self.height = 0
        self.format = AVPixelFormat.AV_PIX_FMT_NONE._value
        self.ch = 0
        self.color_range = AVColorRange.AVCOL_RANGE_UNSPECIFIED._value
        self.line_size = 0


def get_ch(pix_fmt: AVPixelFormat.ENUM_DTYPE) raises -> c_int:
    if pix_fmt == AVPixelFormat.AV_PIX_FMT_RGB24._value:
        return 3
    elif pix_fmt == AVPixelFormat.AV_PIX_FMT_RGBA._value:
        return 4
    else:
        raise Error("Unsupported pixel format: ", pix_fmt)


def decode(
    dec_ctx: Ptr[AVCodecContext],
    frame: Ptr[AVFrame],
    pkt: Ptr[AVPacket],
    mut image_info: ImageInfo,
    mut output_buffer: List[c_uchar],
) raises:
    var ret: c_int = avcodec.avcodec_send_packet(dec_ctx, pkt.as_imm())
    _logger.debug("Packet sent successfully.")

    while ret >= 0:
        ret = avcodec.avcodec_receive_frame(dec_ctx, frame)
        if ret == AVERROR(ErrNo.EAGAIN.value) or ret == Int32(AVERROR_EOF):
            break
        _logger.debug("Frame received successfully.")

        ref f = frame.value()[]
        ref ctx = dec_ctx.value()[]
        image_info.width = f.width
        image_info.height = f.height
        image_info.format = ctx.pix_fmt
        image_info.ch = get_ch(ctx.pix_fmt)
        image_info.color_range = ctx.color_range
        image_info.line_size = f.linesize[0]
        # TODO: We should instead extend via passing in a List, that way
        # we do a chunked move operation instead of a copy which is
        # what is happening here. (dont be fooled by the ptr pass)
        if not f.data[0]:
            continue
        output_buffer.extend(
            Span(
                unsafe_ptr=f.data[0].value().as_imm(),
                length=Int(f.linesize[0] * f.height),
            )
        )


def image_read[
    in_buffer_size: c_int = 4096
](path: Path) raises -> Image[c_uchar.dtype]:
    """Reads an image file.

    Parameters:
        in_buffer_size: The number of bytes to read and load into memory at one time. Default is 4096.

    """
    _logger.info("Reading image from path: ", path)

    var dict_ptr = unsafe_alloc[
        Optional[Pointer[AVDictionary, MutUntrackedOrigin]]
    ](1)
    dict_ptr[] = None

    var input_buffer = Array[
        c_uchar, Int(in_buffer_size + AV_INPUT_BUFFER_PADDING_SIZE)
    ](uninitialized=True)
    var output_buffer = List[c_uchar](capacity=Int(in_buffer_size))

    unsafe_memset(
        ptr=input_buffer.unsafe_ptr().unsafe_offset(in_buffer_size),
        value=0,
        count=Int(AV_INPUT_BUFFER_PADDING_SIZE),
    )
    var read_span = Span(
        unsafe_ptr=input_buffer.unsafe_ptr(), length=Int(in_buffer_size)
    )

    var packet: Ptr[AVPacket] = avcodec.av_packet_alloc()
    var extension = path.suffix().copy()
    var codec = avcodec.avcodec_find_decoder_by_name(extension)
    var parser = avcodec.av_parser_init(codec.value()[].id)
    var context = avcodec.avcodec_alloc_context3(codec)
    context.value()[].pix_fmt = AVPixelFormat.AV_PIX_FMT_RGB24._value
    if not packet or not parser or not context:
        raise Error("Failed to allocate decoder state")
    var ret = avcodec.avcodec_open2(context, codec, dict_ptr)
    assert_equal(ret, 0)
    var frame: Ptr[AVFrame] = avutil.av_frame_alloc()
    if not frame:
        raise Error("Failed to allocate frame")
    var image_info = ImageInfo()

    ref pkt = packet.value()[]
    with open(path, "r") as f:
        while True:
            var data: ImmPtr[c_uchar] = (
                input_buffer.unsafe_ptr()
                .as_imm()
                .unsafe_origin_cast[ImmUntrackedOrigin]()
            )
            var data_size = c_int(f.read(buffer=read_span))
            if data_size == 0:
                break

            while data_size > 0:
                _logger.debug("Data size: ", data_size)
                var size = avcodec.av_parser_parse2(
                    parser,
                    context,
                    Pointer(to=pkt.data),
                    Pointer(to=pkt.size),
                    data,
                    data_size,
                    AV_NOPTS_VALUE,
                    AV_NOPTS_VALUE,
                    0,
                )

                _logger.debug("Parsed size: ", size)
                data = data.value().unsafe_offset(Int(size))
                data_size -= size

                if pkt.size > 0:
                    _logger.debug("Packet size is: ", pkt.size)
                    decode(
                        context,
                        frame,
                        packet,
                        image_info,
                        output_buffer,
                    )

    _logger.debug("Image info: ", image_info)
    _logger.debug("Output buffer: ", len(output_buffer))

    avutil.av_frame_free(Pointer(to=frame))
    avcodec.av_packet_free(Pointer(to=packet))
    avcodec.av_parser_close(parser)
    avcodec.avcodec_free_context(Pointer(to=context))
    dict_ptr.unsafe_free()

    var image = Image[c_uchar.dtype](
        output_buffer.unsafe_ptr().unsafe_origin_cast[MutUntrackedOrigin](),
        len(output_buffer),
        UInt(image_info.line_size),
    )
    image.w = UInt(image_info.width)
    image.h = UInt(image_info.height)
    image.ch = UInt(image_info.ch)
    image.io_backend_opaque_params = {}
    image.io_backend_opaque_params["color_range"] = (
        Pointer(to=image_info.color_range)
        .unsafe_bitcast[NoneType]()
        .unsafe_origin_cast[MutUntrackedOrigin]()
    )
    if image_info.format == AVPixelFormat.AV_PIX_FMT_RGB24._value:
        image.color_space = ColorSpace.RGB_24
    elif image_info.format == AVPixelFormat.AV_PIX_FMT_RGBA._value:
        image.color_space = ColorSpace.RGBA_32
    else:
        raise Error("Unsupported pixel format: ", image_info.format)

    return image^
