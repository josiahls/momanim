from layout import TileTensor
from layout.layout import col_major, TensorLayout


struct BasicVector[
    D: DType,
    L: TensorLayout,
    layout: L,
](Movable):
    var storage: Array[Scalar[Self.D], Self.L.static_cosize]

    def __init__(out self, fill: Scalar[Self.D]):
        self.storage = Array[Scalar[Self.D], Self.L.static_cosize](fill=fill)

    def tensor(
        ref self,
    ) -> TileTensor[Self.D, Self.L, origin_of(self.storage)]:
        return TileTensor(self.storage, Self.layout)


comptime Vector3f = BasicVector[Float32.dtype, type_of(col_major[3]()), col_major[3]()]


struct StaticVector[D: DType, size: Int](Movable):
    comptime layout = col_major[Self.size]()
    comptime LayoutType = type_of(Self.layout)

    var storage: Array[Scalar[Self.D], Self.size]

    def __init__(out self, fill: Scalar[Self.D]):
        self.storage = Array[Scalar[Self.D], Self.size](fill=fill)

    def tensor(
        ref self,
    ) -> TileTensor[Self.D, Self.LayoutType, origin_of(self.storage)]:
        return TileTensor(self.storage, Self.layout)


comptime SimplerVector3f = StaticVector[Float32.dtype, 3]


def main():
    var arbitrary_layout_vector = Vector3f(2.0)
    var arbitrary_layout_tensor = arbitrary_layout_vector.tensor()
    print(
        arbitrary_layout_tensor[0],
        arbitrary_layout_tensor[1],
        arbitrary_layout_tensor[2],
    )

    var static_vector = SimplerVector3f(3.0)
    var static_tensor = static_vector.tensor()
    print(static_tensor[0], static_tensor[1], static_tensor[2])
