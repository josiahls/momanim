from std.testing import TestSuite, assert_equal
from std.itertools import count
from std.pathlib import Path
import std.os
from std.ffi import (
    c_uchar,
    c_int,
    c_char,
    c_long_long,
    c_float,
    c_uint,
    c_double,
    c_ulong_long,
)
from std.sys._libc_errno import ErrNo

from std.memory.alloc import unsafe_alloc
from mav._clib import OptionalOpaquePointer
from mav.ffmpeg.avcodec.packet import AVPacket
from mav.ffmpeg.avutil.avutil import AV_NOPTS_VALUE
from mav.ffmpeg.avcodec.codec_id import AVCodecID
from mav.ffmpeg.avutil.rational import AVRational
from mav.ffmpeg.avutil.buffer import AVBufferRef
from mav.ffmpeg.avutil.buffer_internal import AVBuffer
from mav.ffmpeg.avutil.dict import AVDictionary
from mav.ffmpeg.avcodec.avcodec import AVCodecContext
from mav.ffmpeg.avutil.frame import AVFrame
from mav.ffmpeg.avcodec.packet import (
    AVPacketSideData,
    AVPacketSideDataType,
)
from mav.ffmpeg.avcodec.defs import AV_INPUT_BUFFER_PADDING_SIZE
from mav.ffmpeg.avcodec.codec_id import AVCodecID
from mav.ffmpeg import avcodec
from mav.ffmpeg.avutil.error import AVERROR, AVERROR_EOF
from mav.ffmpeg.avformat.avformat import AVFormatContext, AVStream
from mav.ffmpeg.avformat.avio import AVIOContext
from mav.ffmpeg.avutil.frame import AVFrame
from mav.ffmpeg.avcodec.codec import AVCodec
from mav.ffmpeg.avcodec.codec_id import AVCodecID
from mav.ffmpeg.avcodec.codec_par import AVCodecParameters
from mav.ffmpeg.avcodec.packet import AVPacket
from mav.ffmpeg.swscale.swscale import SwsContext
from mav.ffmpeg.avformat.avformat import (
    AVOutputFormat,
    AVFormatContext,
    AVFMT_GLOBALHEADER,
    AVFMT_NOFILE,
)
from mav.ffmpeg.avformat import AVIO_FLAG_WRITE
from mav.ffmpeg import avformat
from mav.ffmpeg.avutil.avutil import AVMediaType
from mav.ffmpeg.avutil.samplefmt import AVSampleFormat
from mav.ffmpeg import avutil
from mav.ffmpeg.avutil.channel_layout import (
    AVChannelLayout,
    AV_CHANNEL_LAYOUT_STEREO,
)
from mav.ffmpeg.avutil.pixfmt import AVPixelFormat
from mav.ffmpeg.swscale.swscale import SwsFlags
from mav.ffmpeg.avcodec.avcodec import AV_CODEC_FLAG_GLOBAL_HEADER
from mav.ffmpeg.avutil.error import AVERROR, AVERROR_EOF
from mav.ffmpeg.swscale import SwsFilter, SwsContext
from mav.ffmpeg import swscale
from mav.ffmpeg import swrsample
from mav.ffmpeg.swrsample import SwrContext
from std.utils import StaticTuple
from std.logger.logger import Logger, Level, DEFAULT_LEVEL
from momanim.constants import ColorSpace
from momanim.io_backends.mav.utils import convert_format, Ptr, ImmPtr


comptime STREAM_FRAME_RATE = 25
comptime STREAM_DURATION: Float32 = 10.0
comptime STREAM_PIX_FMT = AVPixelFormat.AV_PIX_FMT_YUV420P._value

comptime SCALE_FLAGS = SwsFlags.SWS_BICUBIC


from momanim.io_backends.video import Video

comptime _logger = Logger[level=Level.debug]()


def alloc_frame(
    pix_fmt: AVPixelFormat.ENUM_DTYPE,
    width: c_int,
    height: c_int,
    colorspace: c_int,
) raises -> Ptr[AVFrame]:
    var frame = avutil.av_frame_alloc()
    if not frame:
        raise Error("Failed to allocate frame")
    ref f = frame.value()[]
    f.format = pix_fmt
    f.width = width
    f.height = height
    f.colorspace = colorspace

    _check(
        avutil.av_frame_get_buffer(frame, 0),
        "Failed to allocate frame buffer: {}",
    )

    return frame


def alloc_frame(codec: Ptr[AVCodecContext]) raises -> Ptr[AVFrame]:
    ref c = codec.value()[]
    return alloc_frame(c.pix_fmt, c.width, c.height, c.color_range)


@always_inline
def _check(ret: c_int, msg: StringLiteral) raises:
    if ret < 0:
        raise Error(msg.format(avutil.av_err2str(ret)))


def open_video(
    oc: Pointer[AVFormatContext, MutUntrackedOrigin],
    mut ost: OutputStream,
) raises:
    _check(
        avcodec.avcodec_open2(ost.enc, ost.codec), "Failed to open codec: {}"
    )

    ost.frame = alloc_frame(ost.enc)
    if not ost.frame:
        std.os.abort("Failed to allocate video frame")

    ost.conversion_frame = alloc_frame(ost.enc)

    _check(
        avcodec.avcodec_parameters_from_context(
            ost.st.value()[].codecpar, ost.enc
        ),
        "Failed to copy the stream parameters: {}",
    )


struct OutputStream(Copyable, Movable):
    var st: Optional[Pointer[AVStream, MutUntrackedOrigin]]
    var codec: Optional[Pointer[AVCodec, ImmUntrackedOrigin]]
    var enc: Optional[Pointer[AVCodecContext, MutUntrackedOrigin]]
    var next_pts: c_long_long
    var samples_count: c_int
    var frame: Optional[Pointer[AVFrame, MutUntrackedOrigin]]
    var conversion_frame: Optional[Pointer[AVFrame, MutUntrackedOrigin]]
    "Used for storing mid-conversion frames."
    var pkt: Optional[Pointer[AVPacket, MutUntrackedOrigin]]
    var sws_ctx: Ptr[SwsContext]
    var swr_ctx: Optional[Pointer[SwrContext, MutUntrackedOrigin]]

    def __init__(out self) raises:
        self.st = None
        self.codec = None
        self.enc = None
        self.next_pts = c_long_long(0)
        self.samples_count = c_int(0)
        self.frame = None
        self.conversion_frame = None
        self.pkt = None
        self.sws_ctx = None
        self.swr_ctx = None

    def __deinit__(deinit self):
        if self.frame:
            avutil.av_frame_free(Pointer(to=self.frame))
        if self.conversion_frame:
            avutil.av_frame_free(Pointer(to=self.conversion_frame))
        if self.pkt:
            avcodec.av_packet_free(Pointer(to=self.pkt))
        if self.enc:
            avcodec.avcodec_free_context(Pointer(to=self.enc))
        if self.sws_ctx:
            swscale.sws_freeContext(self.sws_ctx)


def add_stream(
    oc: Pointer[AVFormatContext, MutUntrackedOrigin],
    video: Video,
    fps: UInt,
) raises -> OutputStream:
    var ost = OutputStream()

    ost.codec = avcodec.avcodec_find_encoder(
        oc[].oformat[][].video_codec
    ).value()
    if not ost.codec:
        raise Error("Failed to find encoder")

    ost.pkt = avcodec.av_packet_alloc().value()
    if not ost.pkt:
        raise Error("Failed to allocate AVPacket")

    ost.st = avformat.avformat_new_stream(
        oc,
        # Add a null pointer.
        Optional[Pointer[AVCodec, ImmUntrackedOrigin]](),
    ).value()
    if not ost.st:
        raise Error("Failed to allocate stream")

    ost.st[][].id = c_int(oc[].nb_streams - 1)

    ost.enc = avcodec.avcodec_alloc_context3(ost.codec).value()
    if not ost.enc:
        raise Error("Failed to allocate encoding context")

    ref codec_type = ost.codec[][].type
    if codec_type == AVMediaType.AVMEDIA_TYPE_AUDIO._value:
        if not ost.codec[][].sample_fmts:
            ost.enc[][].sample_fmt = AVSampleFormat.AV_SAMPLE_FMT_FLTP._value
        else:
            # FIXME: Note that sample_fmts is deprecated and we should be using
            # avcodec_get_supported_config
            ost.enc[][].sample_fmt = ost.codec[][].sample_fmts.value()[]
        ost.enc[][].bit_rate = 64000
        ost.enc[][].sample_rate = 44100
        if ost.codec[][].supported_samplerates:
            ost.enc[][].sample_rate = (
                ost.codec[][].supported_samplerates.value()[]
            )
            for i in count():
                if (
                    not ost.codec[][]
                    .supported_samplerates.value()
                    .unsafe_offset(i)[]
                ):
                    break
                if (
                    ost.codec[][]
                    .supported_samplerates.value()
                    .unsafe_offset(i)[]
                    == 44100
                ):
                    ost.enc[][].sample_rate = 44100

        var layout = unsafe_alloc[AVChannelLayout](1)
        layout[] = AV_CHANNEL_LAYOUT_STEREO()
        var dst = Pointer(to=ost.enc[][].ch_layout)
        _check(
            avutil.av_channel_layout_copy(dst, layout.as_imm()),
            "Failed to copy channel layout: {}",
        )
        avutil.av_channel_layout_uninit(layout)
        layout.unsafe_free()
        ost.st[][].time_base = AVRational(num=1, den=ost.enc[][].sample_rate)

    elif codec_type == AVMediaType.AVMEDIA_TYPE_VIDEO._value:
        ost.enc[][].codec_id = oc[].oformat[][].video_codec
        ost.enc[][].bit_rate = 400000
        # Resolution must be multople of two
        ost.enc[][].width = c_int(video.w)
        ost.enc[][].height = c_int(video.h)
        # Timebase: This is the fundamental unit of time (in seconds) in terms
        # of which frame timestamps are represented. For fixed-gps content
        # timebase should be 1/framerate and timestamp increments should be identical
        # to 1.
        ost.st[][].time_base = AVRational(num=1, den=c_int(fps))
        ost.enc[][].time_base = ost.st[][].time_base

        ost.enc[][].gop_size = (
            12  # Emit one intra frame every twelve frames at most
        )
        # if video.color_space == ColorSpace.RGBA_32:
        #     c[].pix_fmt = AVPixelFormat.AV_PIX_FMT_RGB24._value
        # elif video.color_space == ColorSpace.YUV_420P:
        # TODO: Need to detect and dispatch to the correct pix_fmt for a given format.
        ost.enc[][].pix_fmt = AVPixelFormat.AV_PIX_FMT_YUV420P._value
        # GIF muxer: encoder accepts rgb8/bgr8/pal8/gray/… — not rgb24.
        # AV_PIX_FMT_RGB8 (libavutil) is packed 3:3:2 — one byte per pixel total, not 8 bits per channel.
        # Our frames are RGBA (4 bytes/pixel); swscale fills a separate dst AVFrame with its own
        # linesize[0] (bytes per row for that format). Smaller bpp ⇒ smaller row stride in bytes,
        # not a shifted grid — unless code wrongly treats dst memory as RGBA layout.
        # 8-bit indexed / palette concepts: https://en.wikipedia.org/wiki/Indexed_color
        if ost.enc[][].codec_id == AVCodecID.AV_CODEC_ID_GIF._value:
            ost.enc[][].pix_fmt = AVPixelFormat.AV_PIX_FMT_RGB8._value
        # else:
        #     raise Error("Unsupported color space: {}".format(video.color_space))
        if ost.enc[][].codec_id == AVCodecID.AV_CODEC_ID_MPEG2VIDEO._value:
            # Just for testing, we also add B-frames
            ost.enc[][].max_b_frames = 2

        if ost.enc[][].codec_id == AVCodecID.AV_CODEC_ID_MPEG1VIDEO._value:
            # Needed to avoid using macroblocks in which some coeffs overflow.
            # This does not happen with normal video, it just happens here as
            # the motion of the chroma plane does not match the luma plane.
            ost.enc[][].mb_decision = 2

    if oc[].oformat[][].flags & AVFMT_GLOBALHEADER:
        ost.enc[][].flags |= AV_CODEC_FLAG_GLOBAL_HEADER

    return ost^


def get_video_frame(
    mut ost: OutputStream,
    mut video: Video[DType.uint8],
    max_duration_seconds: Float32,
) raises -> ImmPtr[AVFrame]:
    var comparison = avutil.av_compare_ts(
        ost.next_pts,
        ost.enc[][].time_base,
        c_long_long(Int(max_duration_seconds)),
        AVRational(num=1, den=1),
    )

    if comparison > 0:
        _logger.info("No more frames to encode")
        return None

    if avutil.av_frame_make_writable(ost.frame) < 0:
        raise Error("Failed to make frame writable")

    var frame_idx = c_int(ost.next_pts)
    print("len video data frames: ", len(video))

    var frame_ptr = video.unsafe_ptr(Int(frame_idx))

    if video.color_space == ColorSpace.RGBA_32:
        ost.conversion_frame.value()[].format = (
            AVPixelFormat.AV_PIX_FMT_RGBA._value
        )
    elif video.color_space == ColorSpace.RGB_8:
        ost.conversion_frame.value()[].format = (
            AVPixelFormat.AV_PIX_FMT_RGB8._value
        )
    else:
        raise Error("Unsupported color space: {}".format(video.color_space))

    if ost.conversion_frame.value()[].format != ost.enc.value()[].pix_fmt:
        var ret = avutil.av_frame_make_writable(ost.conversion_frame)
        _check(ret, "Failed to make tmp frame writable: {}")
        ost.conversion_frame.value()[].data[0] = frame_ptr.copy()
        ost.conversion_frame.value()[].linesize[0] = c_int(video.linesize)
        print("Converting frame to alternate format.")

        convert_format(
            src_frame=ost.conversion_frame,  # TOD: should be from the video instead
            dst_frame=ost.frame,
            sws_ctx=ost.sws_ctx,
            src_format=ost.conversion_frame.value()[].format,
            dst_format=ost.enc.value()[].pix_fmt,
        )
    else:
        ost.frame.value()[].data[0] = frame_ptr.copy()

    # NOTE They use ++ which I think increments the next ptr itself actually, but
    # assignes the previous value to pts.
    ost.frame.value()[].pts = ost.next_pts
    ost.next_pts += 1
    print("Next PTS: ", ost.next_pts)

    return ost.frame.as_imm()


def write_frame(
    mut fmt_ctx: Pointer[AVFormatContext, MutUntrackedOrigin],
    mut ost: OutputStream,
    mut video: Video[DType.uint8],
    max_duration_seconds: Float32,
) raises -> c_int:
    var frame: ImmPtr[AVFrame]
    if Int(ost.next_pts) >= len(video):
        # No more input frames: send NULL to flush encoder (drains buffered frames).
        frame = None
    else:
        frame = get_video_frame(ost, video, max_duration_seconds)

    var ret = c_int(0)

    _check(
        avcodec.avcodec_send_frame(ost.enc, frame), "Failed to send frame: {}"
    )

    while ret >= 0:
        ret = avcodec.avcodec_receive_packet(ost.enc, ost.pkt)
        if ret == AVERROR(ErrNo.EAGAIN.value) or ret == Int32(AVERROR_EOF):
            break
        _check(ret, "Failed to receive packet: {}")

        avcodec.av_packet_rescale_ts(
            ost.pkt[], ost.enc[][].time_base, ost.st[][].time_base
        )
        ost.pkt[][].stream_index = ost.st[][].index
        _check(
            avformat.av_interleaved_write_frame(fmt_ctx, ost.pkt),
            "Failed to write packet: {}",
        )

        avcodec.av_packet_unref(ost.pkt)
        if ret < 0:
            break

    return c_int(ret == Int32(AVERROR_EOF))


def video_write(
    mut videos: List[Video[DType.uint8]],
    path: Path,
    fps: UInt = STREAM_FRAME_RATE,
    max_duration_seconds: Float32 = STREAM_DURATION,
) raises:
    """Write N video streams to `path`.

    Args:
        videos: The list of videos to write.
        path: The path to save the video to.
        fps: The frames per second of the video.
        max_duration_seconds: The maximum duration of the video in seconds.
    """
    _logger.info("Saving video to path: ", path)
    # alloc_output_context expects pointer-to-pointer: it allocates a new context
    # and stores it in *ctx. Passing a raw pointer causes use-after-free.
    # var packet = avcodec.av_packet_alloc()
    # var frame = avutil.av_frame_alloc()
    # alloc_output_context expects pointer-to-pointer: it allocates a new context
    # and stores it in *ctx. Passing a raw pointer causes use-after-free.
    var optional_oc = unsafe_alloc[
        Optional[Pointer[AVFormatContext, MutUntrackedOrigin]]
    ](1)
    var path_s = String(path)
    var ret = avformat.avformat_alloc_output_context(
        ctx=optional_oc,
        filename=path_s,
    )
    if ret < 0:
        raise Error("Failed to allocate output context: {}".format(ret))
    if not optional_oc[]:
        raise Error("Failed to allocate output context")

    var oc = optional_oc[].value()
    var opt = unsafe_alloc[Optional[Pointer[AVDictionary, MutUntrackedOrigin]]](
        1
    )
    opt[] = None
    if not oc[].oformat:
        raise Error("Failed to find output format")

    var fmt = Pointer(to=oc[].oformat)
    if fmt[][][].video_codec == AVCodecID.AV_CODEC_ID_NONE._value:
        raise Error("Failed to find video codec")
    # var video_codec = UnsafePointer(to=oc[][].video_codec)

    if oc[].oformat[][].video_codec == AVCodecID.AV_CODEC_ID_NONE._value:
        raise Error("Failed to find video codec")

    var output_streams = List[OutputStream](capacity=Int(len(videos)))
    for ref video in videos:
        output_streams.append(add_stream(oc, video, fps))
        open_video(oc, output_streams[-1])

    avformat.av_dump_format(oc, 0, path_s, 1)
    if not (oc[].oformat[][].flags & AVFMT_NOFILE):
        _check(
            avformat.avio_open(
                Pointer(to=oc[].pb),
                path_s,
                AVIO_FLAG_WRITE,
            ),
            "Failed to open output file: {}",
        )

    _check(
        avformat.avformat_write_header(oc, opt), "Failed to write header: {}"
    )

    var i = 0
    for ref stream in output_streams:
        ref video = videos[i]
        var do_encode_video = True
        while do_encode_video:
            do_encode_video = (
                write_frame(oc, stream, video, max_duration_seconds) == 0
            )
        i += 1

    _check(avformat.av_write_trailer(oc), "Failed to write trailer: {}")

    if not (oc[].oformat[][].flags & AVFMT_NOFILE) and oc[].pb:
        var pb_ptr = unsafe_alloc[
            Optional[Pointer[AVIOContext, MutUntrackedOrigin]]
        ](1)
        pb_ptr[] = oc[].pb[]
        _ = avformat.avio_closep(pb_ptr)
        oc[].pb = pb_ptr[]
        pb_ptr.unsafe_free()

    avformat.avformat_free_context(oc)
    # oc.free()
    opt.unsafe_free()
