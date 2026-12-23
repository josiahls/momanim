from std.ffi import c_uchar
from momanim.constants import ColorSpace
from std.memory import OpaquePointer
from std.sys.info import size_of
from layout import TileTensor
from layout.layout import row_major, Layout, TensorLayout, Coord


enum ImageSpace(Movable, Writable):
    case RGB_u24
    """Packed RGB 8:8:8, 24bpp, RGBRGB...
    """
    case RGB_f96
    """Packed RGB 32:32:32, 96bpp, RGBRGB...
    """
    case RGBA_f128
    """Packed RGBA 32:32:32:32, 128bpp, RGBARGBA...

    Contiains an alpha channel.

    Default for `momanim`. 
    """
    case GREY_f32
    """8 bits, 1 channel, 8bpp, Y...
    """
    case GREY_u8
    """8 bits, 1 channel, 8bpp, Y...
    """
    case YUV_420P
    """Planar YUV 4:2:0, 12bpp, (1 Cr & Cb sample per 2x2 Y samples).
    
    Defualt in ffmpeg (at least their examples)
    - https://ffmpeg.org//doxygen/trunk/pixfmt_8h.html#a9a8e335cf3be472042bc9f0cf80cd4c5
    """

    @staticmethod
    def conform[image_space: ImageSpace, dtype: DType, ch: UInt]() -> Bool:
        comptime match image_space:
            case .RGB_u24:
                comptime assert (
                    dtype.uint8 == dtype and ch == 3
                ), "RGB_u24 must be a 3 channel 8 bit per channel image."
            case .RGB_f96:
                comptime assert (
                    dtype.float32 == dtype and ch == 3
                ), "RGB_f96 must be a 3 channel 32 bit per channel image."
            case .RGBA_f128:
                comptime assert (
                    dtype.float32 == dtype and ch == 4
                ), "RGBA_f128 must be a 4 channel 32 bit per channel image."
            case .GREY_f32:
                comptime assert (
                    dtype.float32 == dtype and ch == 1
                ), "GREY_f32 must be a 1 channel 32 bit per channel image."
            case .GREY_u8:
                comptime assert (
                    dtype.uint8 == dtype and ch == 1
                ), "GREY_u8 must be a 1 channel 8 bit per channel image."
            case .YUV_420P:
                comptime assert (
                    dtype.uint8 == dtype and ch == 3
                ), "YUV_420P must be a 3 channel 8 bit per channel image."

        return True


enum ImageKind(Movable, Writable):
    case pixel_bytes
    "A traditional bytes array of pixels."
    case solid
    """A solid color image. Has byte size of just the color."""

    @staticmethod
    def conform[
        image_kind: ImageKind, w: UInt, h: UInt, ch: UInt, layout: Layout
    ]() -> Bool:
        comptime match image_kind:
            case .pixel_bytes:
                comptime assert (
                    layout.flat_rank == 3
                    and UInt(layout.static_shape[0]) == h
                    and UInt(layout.static_shape[1]) == w
                    and UInt(layout.static_shape[2]) == ch
                ), (
                    "layout must be a 3D layout with shape [h, w, ch] for"
                    " pixel_bytes image kind."
                )
                comptime assert (
                    w > 0 and h > 0 and ch > 0
                ), "w, h, and ch must be non-zero for pixel_bytes image kind."
            case .solid:
                comptime assert (
                    layout.flat_rank == 1 and UInt(layout.static_shape[0]) == ch
                ), (
                    "layout must be a 1D layout with shape [ch] for solid image"
                    " kind."
                )
                comptime assert (
                    w == 0 and h == 0 and ch > 0
                ), "w, h, and ch must be non-zero for solid image kind."
        return True


struct Image[
    h: UInt,
    w: UInt,
    ch: UInt = 4,
    dtype: DType = .float32,
    image_space: ImageSpace = .RGBA_f128,
    layout: Layout = row_major[Int(h), Int(w), Int(ch)](),
    image_kind: ImageKind = .pixel_bytes,
](Movable, Writable):
    comptime size = (
        Self.h * Self.w * Self.ch
    ) if Self.image_kind == ImageKind.pixel_bytes else Self.ch

    comptime LayoutType = type_of(Self.layout)
    var _storage: Array[Scalar[Self.dtype], Int(Self.size)]
    var io_backend_opaque_params: Dict[
        String, OpaquePointer[MutUntrackedOrigin]
    ]

    def __init__(out self, *, uninitialized: Bool = True):
        self._storage = Array[Scalar[Self.dtype], Int(Self.size)](
            uninitialized=uninitialized
        )
        self.io_backend_opaque_params = {}

    def __init__(out self, *, fill: Scalar[Self.dtype] = 0):
        comptime assert ImageSpace.conform[
            Self.image_space, Self.dtype, Self.ch
        ]()
        comptime assert ImageKind.conform[
            Self.image_kind, Self.w, Self.h, Self.ch, Self.layout
        ]()
        self._storage = Array[Scalar[Self.dtype], Int(Self.size)](fill=fill)
        self.io_backend_opaque_params = {}

    def tensor(
        ref self,
    ) -> TileTensor[Self.dtype, Self.LayoutType, origin_of(self._storage)]:
        return TileTensor(self._storage, Self.layout)


# struct Image[dtype: DType = DType.uint8](Movable, Writable):
#     var _data: Pointer[Scalar[Self.dtype], MutUntrackedOrigin]
#     var w: UInt
#     var h: UInt
#     var ch: UInt
#     "Number of channels (or planes in ffmpeg parlance)."
#     var color_space: ColorSpace
#     "Defines how the underlying pointer data is to be interpreted."
#     var io_backend_opaque_params: Dict[
#         String, OpaquePointer[MutUntrackedOrigin]
#     ]
#     """Private params used by the io backend to read or write this Image."""
#     var line_size: UInt
#     """Bytes per row (row stride). Must match the underlying buffer layout."""

#     def __init__(out self, var elems: List[Scalar[Self.dtype]]) raises:
#         self.w = UInt(len(elems))
#         if len(elems) % 3 != 0:
#             raise Error(
#                 """Default init of `Image` from a list of elements
#                 must be a multiple of 3 since the default color space is
#                 RGB_24 e.g. [R,G,B,R,G,B,...]"""
#             )
#         self.h = 1
#         self.ch = 1
#         self.line_size = self.w
#         self._data = elems.unsafe_ptr().unsafe_origin_cast[MutUntrackedOrigin]()
#         self.color_space = ColorSpace.RGB_24
#         self.io_backend_opaque_params = {}

#     def __init__(
#         out self,
#         w: UInt,
#         h: UInt,
#         ch: UInt,
#         line_size: UInt,
#         color_space: ColorSpace,
#         ptr: Pointer[Scalar[Self.dtype], MutUntrackedOrigin],
#     ) raises:
#         self.w = w
#         self.h = h
#         self.ch = ch
#         self.line_size = line_size
#         self.color_space = color_space
#         self.io_backend_opaque_params = {}
#         self._data = ptr.unsafe_origin_cast[MutUntrackedOrigin]()

#     def __init__(
#         out self,
#         var ptr: Pointer[Scalar[Self.dtype], MutUntrackedOrigin],
#         size: Int,
#         line_size: UInt,
#     ) raises:
#         self.w = UInt(size)
#         if size % 3 != 0:
#             raise Error(
#                 """Default init of `Image` from a list of elements
#                 must be a multiple of 3 since the default color space is
#                 RGB_24 e.g. [R,G,B,R,G,B,...]"""
#             )
#         self.h = 1
#         self.ch = 1
#         self.line_size = line_size
#         self._data = ptr.unsafe_origin_cast[MutUntrackedOrigin]()
#         self.color_space = ColorSpace.RGB_24
#         self.io_backend_opaque_params = {}

#     def __init__(
#         out self,
#         w: UInt,
#         h: UInt,
#         ch: UInt,
#         var ptr: Pointer[Scalar[Self.dtype], MutUntrackedOrigin],
#         size: Int,
#         color_space: ColorSpace,
#         line_size: UInt,
#     ) raises:
#         self.w = w
#         self.h = h
#         self.ch = ch
#         self.line_size = line_size
#         self._data = ptr.unsafe_origin_cast[MutUntrackedOrigin]()
#         self.color_space = color_space
#         self.io_backend_opaque_params = {}
