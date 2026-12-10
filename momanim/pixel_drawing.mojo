from std.math import sin, cos, pi, tan


def deg_to_rad(degrees: Float32) -> Float32:
    return Float32(degrees * (pi / 180.0))


__enum VectorType:
    case generic
    case cartesian_2d
    case cartesian_3d
    case homogeneous_2d
    case homogeneous_3d


struct Vector[D: DType, N: Int, V: VectorType](Movable, Writable):
    comptime Scalar = Scalar[Self.D]
    var _data: Array[Self.Scalar, Self.N]

    def __init__(out self, *values: Self.Scalar):
        self._data = Array[Self.Scalar, Self.N]()
        for i in range(len(values)):
            self._data[i] = values[i]

    def __init__[
        *, __literal_size__: Int
    ](
        out self: Vector[Self.D, __literal_size__, Self.V],
        var *elems: Self.Scalar,
        __list_literal__: NoneType = None,
    ):
        self._data = Array[Self.Scalar, __literal_size__]()
        for i in range(__literal_size__):
            self._data[i] = elems[i]

    def __init__(
        out self, *, filled: Self.Scalar = 0, uninitialized: Bool = False
    ):
        if uninitialized:
            self._data = Array[Self.Scalar, Self.N](uninitialized=True)
        else:
            self._data = Array[Self.Scalar, Self.N](fill=filled)

    def __getitem__(
        ref self, index: Int32
    ) -> ref[origin_of(self._data)] Self.Scalar:
        return self._data[index]

    def x(
        ref self,
    ) -> ref[origin_of(self._data)] Self.Scalar where (
        Self.V != VectorType.generic
    ):
        return self._data[0]

    def y(
        ref self,
    ) -> ref[origin_of(self._data)] Self.Scalar where (
        Self.V != VectorType.generic
    ):
        return self._data[1]

    def z(
        ref self,
    ) -> ref[origin_of(self._data)] Self.Scalar where (
        Self.V != VectorType.generic
        or Self.V == VectorType.cartesian_3d
        or Self.V == VectorType.homogeneous_3d
    ):
        return self._data[2]

    def w(ref self) -> ref[origin_of(self._data)] Self.Scalar:
        comptime match Self.V:
            case VectorType.homogeneous_2d:
                return self._data[2]
            case VectorType.homogeneous_3d:
                return self._data[3]
            case _:
                comptime assert False, "Invalid vector type"

    def unsafe_ptr(ref self) -> Pointer[Self.Scalar, origin_of(self._data)]:
        return self._data.unsafe_ptr()

    def unsafe_load(ref self) -> SIMD[Self.Scalar.dtype, Self.N]:
        return self.unsafe_ptr().unsafe_load[width=Self.N]()

    def dot(self, other: SIMD[Self.Scalar.dtype, Self.N]) -> Self.Scalar:
        return (self.unsafe_load() * other).reduce_add()

    def dot(self, other: Self) -> Self.Scalar:
        return self.dot(other.unsafe_load())


comptime IndexVector3d = Vector[Int32.dtype, 3, VectorType.generic]
comptime HomogenousVector4d = Vector[
    Float32.dtype, 4, VectorType.homogeneous_3d
]


comptime Column[D: DType, N: Int] = Vector[D, N, VectorType.generic]


struct Matrix4x4(Movable, Writable):
    comptime Column4d = Column[Float32.dtype, 4]
    var matrix: Array[Self.Column4d, 4]

    def __init__(
        out self,
        var v1: Self.Column4d,
        var v2: Self.Column4d,
        var v3: Self.Column4d,
        var v4: Self.Column4d,
    ):
        self.matrix = [v1^, v2^, v3^, v4^]

    def __init__(
        out self,
        var *elems: Float32,
        __list_literal__: NoneType = None,
    ):
        self.matrix = Array[Self.Column4d, 4](uninitialized=True)
        # column major order
        comptime for j in range(4):
            comptime for i in range(4):
                self.matrix[Int32(i)][Int32(j)] = elems[Int(i * 4 + j)]

    @staticmethod
    def eye(
        d0: Float32 = 1, d1: Float32 = 1, d2: Float32 = 1, d3: Float32 = 1
    ) -> Self:
        return Self([d0, 0, 0, 0, 0, d1, 0, 0, 0, 0, d2, 0, 0, 0, 0, d3])

    @staticmethod
    def zero() -> Self:
        return Self.filled(0)

    @staticmethod
    def filled(value: Float32) -> Self:
        return Self(
            v1=Self.Column4d(filled=value),
            v2=Self.Column4d(filled=value),
            v3=Self.Column4d(filled=value),
            v4=Self.Column4d(filled=value),
        )

    @staticmethod
    def unsafe_init() -> Self:
        return Self(
            v1=Self.Column4d(uninitialized=True),
            v2=Self.Column4d(uninitialized=True),
            v3=Self.Column4d(uninitialized=True),
            v4=Self.Column4d(uninitialized=True),
        )

    @staticmethod
    def translation(tx: Float32, ty: Float32, tz: Float32) -> Self:
        var mat = Self.eye()
        mat[0][3] = tx
        mat[1][3] = ty
        mat[2][3] = tz
        return mat^

    @staticmethod
    def scale(sx: Float32, sy: Float32, sz: Float32) -> Self:
        var mat = Self.eye(sx, sy, sz)
        return mat^

    @staticmethod
    def rotation_x(radians: Float32) -> Self:
        var mat = Self.eye(d1=-sin(radians), d2=0)
        mat[0][1] = cos(radians)
        mat[0][2] = sin(radians)
        mat[1][2] = cos(radians)
        return mat^

    @staticmethod
    def rotation_x(*, degrees: Float32) -> Self:
        return Self.rotation_x(deg_to_rad(degrees))

    @staticmethod
    def rotation_y(radians: Float32) -> Self:
        var mat = Self.eye(d0=cos(radians), d2=cos(radians))
        mat[2][0] = sin(radians)
        mat[0][2] = -sin(radians)
        return mat^

    @staticmethod
    def rotation_y(*, degrees: Float32) -> Self:
        return Self.rotation_y(deg_to_rad(degrees))

    @staticmethod
    def rotation_z(radians: Float32) -> Self:
        var mat = Self.eye(d0=cos(radians), d1=cos(radians))
        mat[0][1] = -sin(radians)
        mat[1][0] = sin(radians)
        return mat^

    @staticmethod
    def rotation_z(*, degrees: Float32) -> Self:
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
    ) -> Self:
        var mat = Self.eye()
        mat[0][0] = 2 / (right - left)
        mat[3][0] = -((right + left) / (right - left))
        mat[0][1] = 2 / (top - bottom)
        mat[2][1] = -((top + bottom) / (top - bottom))
        mat[10] = -2 / (far - near)
        mat[11] = -((far + near) / (far - near))
        mat[14] = -1
        mat[15] = 0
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
    ) -> Self:
        assert right != left
        assert top != bottom
        var mat = Self.eye()
        mat[0][0] = 2 * near / (right - left)
        mat[2] = (right + left) / (right - left)
        mat[5] = 2 * near / (top - bottom)
        mat[6] = (top + bottom) / (top - bottom)
        mat[10] = -(far + near) / (far - near)
        mat[11] = -(2 * far * near) / (far - near)
        mat[14] = -1
        mat[15] = 0
        return mat^

    @staticmethod
    def perspective_projection(
        *,
        near: Float32,
        far: Float32,
        fov_radians: Float32,
        aspect_ratio: Float32,
    ) -> Self:
        assert aspect_ratio != 0
        var mat = Self.eye()
        var c = 1 / tan(fov_radians)
        mat[0] = c / aspect_ratio
        mat[5] = c
        mat[10] = (far + near) / (far - near)
        mat[11] = (2 * far * near) / (far - near)
        mat[14] = -1
        mat[15] = 0
        return mat^

    @staticmethod
    def perspective_projection(
        *,
        near: Float32,
        far: Float32,
        fov_degrees: Float32,
        aspect_ratio: Float32,
    ) -> Self:
        return Self.perspective_projection(
            near=near,
            far=far,
            fov_radians=deg_to_rad(fov_degrees),
            aspect_ratio=aspect_ratio,
        )

    def __getitem__(
        ref self, index: Int32
    ) -> ref[origin_of(self.matrix)] Self.Column4d:
        return self.matrix[index]

    def __mul__(self, other: Self) -> Self:
        var a = self.matrix.unsafe_ptr().unsafe_load[width=4]()
        var b = other.matrix.unsafe_ptr().unsafe_load[width=4]()
        var c = a * b

        var result = Self.unsafe_init()
        result.matrix.unsafe_ptr().unsafe_store(c)
        return result^

    def __mul__(self, other: HomogenousVector4d) -> HomogenousVector4d:
        var a = self.matrix.unsafe_ptr()
        var b = other.unsafe_load()

        var result = HomogenousVector4d(uninitialized=True)
        var c = result.unsafe_ptr()
        comptime for offset in range(0, b.length):
            var col = a.unsafe_load[width=4](offset=offset * 4) * b
            c.unsafe_store(offset=offset, val=col.reduce_add())

        return result^


comptime Matrix = Matrix4x4
comptime Position = HomogenousVector4d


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
