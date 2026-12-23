from std.math import sin, cos, pi, tan
from layout import TileTensor
from layout.layout import col_major, Layout, TensorLayout, Coord
from std.math import hypot, clamp


def deg_to_rad(degrees: Float32) -> Float32:
    return Float32(degrees * (pi / 180.0))


enum VectorType(Equatable):
    case generic
    case cartesian_2d
    case cartesian_3d
    case homogeneous_2d
    case homogeneous_3d


struct Vector[dtype: DType, size: Int, vector_type: VectorType](
    Movable, Writable
):
    comptime _layout = col_major[Self.size]()
    comptime LayoutType = type_of(Self._layout)
    comptime T = Scalar[Self.dtype]

    var _storage: Array[Self.T, Self.size]

    def __init__(out self, *values: Self.T):
        self._storage = Array[Self.T, Self.size](uninitialized=True)
        for i in range(len(values)):
            self._storage[i] = values[i]

    def __init__[
        *, __literal_size__: Int
    ](
        out self: Vector[Self.dtype, __literal_size__, Self.vector_type],
        var *elems: Self.T,
        __list_literal__: NoneType = None,
    ):
        self._storage = Array[Self.T, __literal_size__](uninitialized=True)
        for i in range(__literal_size__):
            self._storage[i] = elems[i]

    def __init__(out self, *, filled: Self.T = 0, uninitialized: Bool = False):
        if uninitialized:
            self._storage = Array[Self.T, Self.size](uninitialized=True)
        else:
            self._storage = Array[Self.T, Self.size](fill=filled)

    def write_to(self, mut writer: Some[Writer]):
        writer.write("Vector(")
        for i in range(len(self._storage)):
            writer.write(String(self._storage[i]))
            if i < len(self._storage) - 1:
                writer.write(", ")
        writer.write(")")

    def __getitem__(ref self, index: Int32) -> ref[self._storage] Self.T:
        return self._storage[index]

    def x(ref self) -> ref[self._storage] Self.T:
        comptime assert (
            Self.vector_type != VectorType.generic
        ), "Cannot call x() on a generic vector"
        return self._storage[0]

    def y(ref self) -> ref[self._storage] Self.T:
        comptime assert (
            Self.vector_type != VectorType.generic
        ), "Cannot call y() on a generic vector"
        return self._storage[1]

    def z(ref self) -> ref[self._storage] Self.T:
        comptime assert (
            Self.vector_type == VectorType.cartesian_3d
            or Self.vector_type == VectorType.homogeneous_3d
        ), "Cannot call z() on a non-3d vector"
        return self._storage[2]

    def w(ref self) -> ref[self._storage] Self.T:
        comptime match Self.vector_type:
            case VectorType.homogeneous_2d:
                return self._storage[2]
            case VectorType.homogeneous_3d:
                return self._storage[3]
            case _:
                comptime assert False, "Invalid vector type"

    def unsafe_ptr(ref self) -> Pointer[Self.T, origin_of(self._storage)]:
        return self._storage.unsafe_ptr()

    def unsafe_load(ref self) -> SIMD[Self.T.dtype, Self.size]:
        return self._storage.unsafe_ptr().unsafe_load[width=Self.size]()

    def tensor(
        ref self,
    ) -> TileTensor[Self.T.dtype, Self.LayoutType, origin_of(self._storage)]:
        return TileTensor(self._storage, Self._layout)

    def __sub__(self, other: Self) -> Self:
        var result = Self(uninitialized=True)
        var c = result.tensor()
        c.copy_from(self.tensor())
        c -= other.tensor()
        return result^


comptime IndexVector3d = Vector[Int32.dtype, 3, .generic]
comptime HomogenousVector4d = Vector[Float32.dtype, 4, .homogeneous_3d]


comptime Column[dtype: DType, size: Int] = Vector[dtype, size, .generic]


struct Matrix[width: Int, height: Int, depth: Int = 0](Movable, Writable):
    comptime T = Float32
    comptime _layout = col_major[Self.width, Self.height]()
    comptime LayoutType = type_of(Self._layout)
    comptime ColumnType = Column[Self.T.dtype, Self.height]
    comptime is_4x4 = Self.width == 4 and Self.height == 4
    var _storage: Array[Self.T, Self.width * Self.height]

    def __init__(
        out self,
        var *v: Self.ColumnType,
    ):
        self._storage = Array[Self.T, Self.width * Self.height](
            uninitialized=True
        )

        def init_elt(idx: Int, var elt: Self.ColumnType) {ref}:
            self._storage.unsafe_ptr().unsafe_store[width=Self.height](
                offset=idx * Self.height,
                val=elt.unsafe_ptr().unsafe_load[width=Self.height](),
            )

        v^.consume_elements(init_elt)

    def __init__(
        out self,
        var *elems: Self.T,
        diagonal: Bool = False,
        __list_literal__: NoneType = None,
    ):
        self._storage = Array[Self.T, Self.width * Self.height](
            uninitialized=True
        )
        var tensor = self.tensor()
        if diagonal:
            var min_dim = min(Self.width, Self.height, len(elems))
            assert len(elems) == min_dim
            for i in range(min_dim):
                tensor[i, i] = elems[i]
        else:
            for i in range(len(elems)):
                tensor[i, i] = elems[i]

    def __init__(out self, *, eye: Bool = True):
        assert eye, "Only eye initialization is supported for matrices"
        self._storage = Array[Self.T, Self.width * Self.height](fill=0)
        var min_dim = min(Self.width, Self.height)
        for i in range(min_dim):
            self._storage[i * Self.width + i] = 1

    def __init__(out self, *, filled: Self.T = 0):
        self._storage = Array[Self.T, Self.width * Self.height](fill=filled)

    def __init__(out self, *, uninitialized: Bool = False):
        self._storage = Array[Self.T, Self.width * Self.height](
            uninitialized=uninitialized
        )

    def tensor(
        ref self,
    ) -> TileTensor[Self.T.dtype, Self.LayoutType, origin_of(self._storage)]:
        return TileTensor(self._storage, Self._layout)

    @staticmethod
    def eye() -> Self:
        return Self(eye=True)

    @staticmethod
    def zero() -> Self:
        return Self(filled=0)

    @staticmethod
    def translation(
        tx: Float32, ty: Float32, tz: Float32
    ) -> Self where Self.is_4x4:
        var mat = Self.eye()
        var t = mat.tensor()
        t[3, 0] = tx
        t[3, 1] = ty
        t[3, 2] = tz
        return mat^

    @staticmethod
    def scale(sx: Float32, sy: Float32, sz: Float32) -> Self where Self.is_4x4:
        var mat = Self(sx, sy, sz, 1, diagonal=True)
        return mat^

    @staticmethod
    def rotation_x(radians: Float32) -> Self where Self.is_4x4:
        var mat = Self(0, -sin(radians), 0, 1, diagonal=True)
        var t = mat.tensor()
        t[0, 1] = cos(radians)
        t[0, 2] = sin(radians)
        t[1, 2] = cos(radians)
        return mat^

    @staticmethod
    def rotation_x(*, degrees: Float32) -> Self where Self.is_4x4:
        return Self.rotation_x(deg_to_rad(degrees))

    @staticmethod
    def rotation_y(radians: Float32) -> Self where Self.is_4x4:
        var mat = Self(cos(radians), 0, cos(radians), 1, diagonal=True)
        var t = mat.tensor()
        t[2, 0] = sin(radians)
        t[0, 2] = -sin(radians)
        return mat^

    @staticmethod
    def rotation_y(*, degrees: Float32) -> Self where Self.is_4x4:
        return Self.rotation_y(deg_to_rad(degrees))

    @staticmethod
    def rotation_z(radians: Float32) -> Self where Self.is_4x4:
        var mat = Self(cos(radians), cos(radians), 0, 1, diagonal=True)
        var t = mat.tensor()
        t[1, 0] = -sin(radians)
        t[0, 1] = sin(radians)
        return mat^

    @staticmethod
    def rotation_z(*, degrees: Float32) -> Self where Self.is_4x4:
        return Self.rotation_z(deg_to_rad(degrees))

    @staticmethod
    def orthographic_projection(
        *,
        near: Float32,
        far: Float32,
        top: Float32,
        bottom: Float32,
        left: Float32,
        right: Float32,
    ) -> Self where Self.is_4x4:
        var mat = Self.eye()
        var t = mat.tensor()
        t[0][0] = 2 / (right - left)
        t[1][1] = 2 / (top - bottom)
        t[2][2] = -2 / (far - near)
        t[2][3] = -1
        t[3][0] = -((right + left) / (right - left))
        t[3][1] = -((top + bottom) / (top - bottom))
        t[3][2] = -((far + near) / (far - near))
        return mat^

    @staticmethod
    def perspective_projection(
        *,
        near: Float32,
        far: Float32,
        top: Float32,
        bottom: Float32,
        left: Float32,
        right: Float32,
    ) -> Self where Self.is_4x4:
        assert right != left
        assert top != bottom
        var mat = Self.eye()
        var t = mat.tensor()
        t[0][0] = 2 * near / (right - left)
        t[1][1] = 2 * near / (top - bottom)
        t[2][0] = (right + left) / (right - left)
        t[2][1] = (top + bottom) / (top - bottom)
        t[2][2] = -(far + near) / (far - near)
        t[2][3] = -1
        t[3][2] = -(2 * far * near) / (far - near)
        t[3][3] = 0
        return mat^

    @staticmethod
    def perspective_projection(
        *,
        near: Float32,
        far: Float32,
        fov_radians: Float32,
        aspect_ratio: Float32,
    ) -> Self where Self.is_4x4:
        assert aspect_ratio != 0
        var mat = Self.eye()
        var t = mat.tensor()
        var c = 1 / tan(fov_radians)

        t[0][0] = c / aspect_ratio
        t[1][1] = c
        t[2][2] = (far + near) / (far - near)
        t[2][3] = -1
        t[3][2] = (2 * far * near) / (far - near)
        t[3][3] = 0
        return mat^

    @staticmethod
    def perspective_projection(
        *,
        near: Float32,
        far: Float32,
        fov_degrees: Float32,
        aspect_ratio: Float32,
    ) -> Self where Self.is_4x4:
        return Self.perspective_projection(
            near=near,
            far=far,
            fov_radians=deg_to_rad(fov_degrees),
            aspect_ratio=aspect_ratio,
        )

    def __getitem__(
        ref self, index: Int32
    ) -> ref[origin_of(self._storage)] Self.T:
        return self._storage[index]

    def __mul__(self, other: Self) -> Self:
        var a = self.tensor()
        var b = other.tensor()
        var result = Self(uninitialized=True)
        var c = result.tensor()
        c.copy_from(a)
        c *= b
        return result^

    def __mul__[
        vector_type: VectorType
    ](self, other: Vector[.float32, Self.height, vector_type]) -> Vector[
        .float32, Self.height, vector_type
    ]:
        comptime ColumnSlice = SIMD[.float32, self.height]
        var a = self.tensor()
        var b = other.tensor()
        var result = Vector[.float32, Self.height, vector_type](
            uninitialized=True
        )
        var c = result.tensor()
        var acc = ColumnSlice(0)
        # TODO: I think we actually should use vectorize for this.
        for i in range(self.width):
            acc += a[i] * b[i]
        c.store(Coord(0), acc)
        return result^


comptime Matrix4x4 = Matrix[4, 4]
comptime Position = Vector[Float32.dtype, 3, .homogeneous_2d]


@fieldwise_init
struct Cube(Movable, Writable):
    var position: Array[Position, 8]
    var indices: Array[IndexVector3d, 12]

    def __init__(out self, var position: Array[Position, 8]):
        self.position = position^
        self.indices = [
            {0, 1, 2},
            {0, 2, 3},
            {0, 3, 4},
            {0, 4, 5},
            {0, 5, 6},
            {0, 6, 1},
            {1, 6, 7},
            {1, 7, 2},
            {7, 4, 3},
            {7, 3, 2},
            {4, 7, 6},
            {4, 6, 5},
        ]


@fieldwise_init
struct Circle(Movable, Writable):
    var position: Position
    var radius: Float32

    def sdf(self, point: Position) -> Float32:
        var magnitude = point - self.position
        return (
            hypot(
                # TOOD: tried this since it kind of made since but no dice.
                # abs(magnitude.x()), abs(magnitude.y())
                magnitude.x(),
                magnitude.y(),
            )
            - self.radius
        )


def render_circle[
    image_origin: MutOrigin,
    coverage_origin: MutOrigin,
    //,
    w: UInt,
    h: UInt,
    ch: UInt,
    layout: Layout,
    coverage_layout: Layout,
](
    mut tensor: TileTensor[
        dtype=.float32, LayoutType=type_of(layout), origin=image_origin
    ],
    circle: Circle,
    x: Int,
    y: Int,
    ref point: Position,
    coverage_x: Float32,
    coverage_y: Float32,
    ref coverage_buffer: TileTensor[
        .float32, type_of(coverage_layout), origin_of(coverage_origin)
    ],
) raises:
    comptime eps = 5e-3
    var sdf = circle.sdf(point)
    # Rougier's `1.0 - abs(d)` assumes NDC (radius ~0.5, |d| <= ~0.5). In pixels
    # |sdf| can be O(radius); scale like the shader's implicit coordinate system.
    var shade = 1.0 - abs(sdf) / circle.radius
    if shade < 0:
        shade = 0
    if sdf > eps:
        tensor[x, y, 0] = 0
        tensor[x, y, 1] = 0
        tensor[x, y, 2] = shade
    elif sdf < -eps:
        tensor[x, y, 0] = shade
        tensor[x, y, 1] = 0
        tensor[x, y, 2] = 0
    else:
        if coverage_buffer[x, y, 0] > 0:
            coverage_buffer[x, y, 0] += coverage_x + coverage_y
            coverage_buffer[x, y, 0] = clamp(coverage_buffer[x, y, 0], 0, 1)
        else:
            coverage_buffer[x, y, 0] = coverage_x + coverage_y

        var coverage = coverage_buffer[x, y, 0]
        tensor[x, y, 0] = 1 * coverage + (tensor[x, y, 0] * (1 - coverage))
        tensor[x, y, 1] = 1 * coverage + (tensor[x, y, 1] * (1 - coverage))
        tensor[x, y, 2] = 1 * coverage + (tensor[x, y, 2] * (1 - coverage))


from momanim.io_backends.image import Image, ImageSpace, ImageKind
from momanim.io_backends.mav.image_write import image_write
from layout import row_major


enum LocationOriginKind(Equatable):
    case center
    "Origin is the center of the image."


enum SubSamplingKind(Equatable):
    case center
    "Subsampling is done only on the center pixel."
    case quad
    "Subsampling is done by 2x2 blocks per pixel."


@fieldwise_init
struct SamplerItem(Movable, Writable):
    var x: UInt
    var y: UInt
    var coverage_x: Float32
    var coverage_y: Float32
    var current_subsample: Position


struct QuadSampleIterator[
    location_origin_origin: ImmOrigin,
    //,
    h: UInt,
    w: UInt,
](IterableOwned, Iterator, Movable):
    comptime subsample_step: Float32 = 0.33
    comptime Element = SamplerItem
    comptime IteratorOwnedType = Self
    var location_origin_ptr: Pointer[Position, Self.location_origin_origin]
    var _current_x: UInt
    var _current_y: UInt
    var _current_x_subsample: Float32
    var _current_y_subsample: Float32

    def __init__(
        out self,
        ref[Self.location_origin_origin] location_origin: Position,
    ):
        self.location_origin_ptr = Pointer(to=location_origin)
        self._current_x = 0
        self._current_y = 0
        self._current_x_subsample = 0
        self._current_y_subsample = Self.subsample_step

    def __iter__(var self) -> Self.IteratorOwnedType:
        return self^

    def __next__(mut self) raises StopIteration -> Self.Element:
        if self._current_y >= Self.h:
            raise StopIteration()

        # TODO: I think this is still wrong. It goes: 0.0 -> 0.33 -> 0.66 -> 0.99

        if self._current_y_subsample >= 1 - Self.subsample_step:
            self._current_y += 1
            self._current_y_subsample = Self.subsample_step

        if self._current_y >= Self.h:
            raise StopIteration()

        self._current_x_subsample += Self.subsample_step

        # TODO: This logic isn't super stable. There is probably a logic bug here.
        if self._current_x_subsample >= 1 - Self.subsample_step:
            self._current_x += 1
            self._current_x_subsample = Self.subsample_step

        if self._current_x >= Self.w:
            self._current_x = 0
            self._current_x_subsample = Self.subsample_step
            self._current_y_subsample += Self.subsample_step

        if self._current_y_subsample >= 1 - Self.subsample_step:
            self._current_y += 1
            self._current_y_subsample = Self.subsample_step

        if self._current_y >= Self.h:
            raise StopIteration()

        # TODO: do we need to do signed offsets?
        var x = (
            Float32(self._current_x)
            - self.location_origin_ptr[].x()
            + self._current_x_subsample
        )
        var y = (
            Float32(self._current_y)
            - self.location_origin_ptr[].y()
            + self._current_y_subsample
        )

        return SamplerItem(
            self._current_x,
            self._current_y,
            # Devide by 4 so accumulation sums to 1.
            self._current_x_subsample / 4,
            self._current_y_subsample / 4,
            Position(
                # TODO: This feel clunky, but maybe this is fine. This really expects that the
                # range is -1 to 1, and that there are no values greater than +- 1.
                # We multiply by 2 since the world is -1 +1 in both axis.
                # So half way point
                2 * x / Float32(Self.w),
                2 * y / Float32(Self.h),
                0,
            ),
        )


# TODO: Not the biggest fan of the ammount of params we have to map out of the
# source instance. This is basically tightly coupling to a very specific image type.
struct Renderer[
    h: UInt,
    w: UInt,
    ch: UInt = 3,
    image_space: ImageSpace = .RGB_f96,
    layout: Layout = row_major[Int(h), Int(w), Int(ch)](),
    image_kind: ImageKind = .pixel_bytes,
    location_origin_kind: LocationOriginKind = .center,
    sub_sampling_kind: SubSamplingKind = .quad,
](Movable, Writable):
    var source: Image[
        Self.h,
        Self.w,
        Self.ch,
        .float32,
        Self.image_space,
        Self.layout,
        Self.image_kind,
    ]
    comptime CoverageLayout = row_major[Int(Self.h), Int(Self.w), Int(1)]()
    var coverage_buffer: Image[
        Self.h, Self.w, 1, .float32, .GREY_f32, Self.CoverageLayout
    ]
    # TODO: This probably can be comptime.
    var location_origin: Position

    def __init__(
        out self,
        var source: Image[
            Self.h,
            Self.w,
            Self.ch,
            .float32,
            Self.image_space,
            Self.layout,
            Self.image_kind,
        ],
    ):
        self.source = source^
        self.coverage_buffer = Image[
            h=Self.h,
            w=Self.w,
            ch=1,
            dtype=.float32,
            image_space=.GREY_f32,
            layout=Self.CoverageLayout,
        ](fill=0.0)
        match Self.location_origin_kind:
            case .center:
                self.location_origin = Position(
                    Float32(self.w) / 2 + 0.5, Float32(self.h) / 2 + 0.5, 0
                )

    def render(mut self, mut circle: Circle) raises:
        var tensor = self.source.tensor()
        var sampler = QuadSampleIterator[self.h, self.w](self.location_origin)
        var coverage_buffer = self.coverage_buffer.tensor()
        for item in sampler^:
            # print(item)
            render_circle[
                self.h, self.w, self.ch, self.layout, self.CoverageLayout
            ](
                tensor,
                circle,
                Int(item.x),
                Int(item.y),
                item.current_subsample,
                item.coverage_x,
                item.coverage_y,
                coverage_buffer,
            )

    def write(self, path: String) raises:
        comptime assert (
            Self.image_kind == .pixel_bytes
        ), "Image kind must be pixel_bytes to write to a file"
        image_write(
            rebind[
                Image[
                    Self.h,
                    Self.w,
                    Self.ch,
                    .float32,
                    Self.image_space,
                    Self.layout,
                    .pixel_bytes,
                ]
            ](self.source),
            path,
        )
