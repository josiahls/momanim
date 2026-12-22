from std.testing.suite import TestSuite
from momanim.pixel_drawing import Cube, Matrix, HomogenousVector4d, Vector, VectorType, Matrix4x4, Circle, Position, Renderer
from std.testing import assert_almost_equal
from momanim.io_backends.image import Image, ImageSpace
from momanim.io_backends.mav.image_write import image_write
from layout import TileTensor
from std.math import isclose

from layout.layout import row_major, Layout, TensorLayout, Coord



def test_matrix() raises:
    var eye = Matrix4x4.eye()
    var t = eye.tensor()
    assert t[0, 0] == 1
    assert t[1, 1] == 1
    assert t[2, 2] == 1
    assert t[3, 3] == 1

    var translation = Matrix4x4.translation(1, 2, 3)
    var t2 = translation.tensor()
    assert t2[3, 0] == 1
    assert t2[3, 1] == 2
    assert t2[3, 2] == 3
    assert t2[3, 3] == 1

    var scale = Matrix4x4.scale(2, 3, 4)
    var t3 = scale.tensor()
    assert t3[0, 0] == 2
    assert t3[1, 1] == 3
    assert t3[2, 2] == 4
    assert t3[3, 3] == 1

    var rot_x_0 = Matrix4x4.rotation_x(degrees=0)
    var t4 = rot_x_0.tensor()
    assert t4[0, 1] == 1
    assert t4[0, 2] == 0
    assert t4[1, 1] == 0
    assert t4[1, 2] == 1

    var rot_x_90 = Matrix4x4.rotation_x(degrees=90)
    var t5 = rot_x_90.tensor()
    assert_almost_equal(t5[0, 1], 0, atol=1e-6)
    assert_almost_equal(t5[0, 2], 1, atol=1e-6)
    assert_almost_equal(t5[1, 1], -1, atol=1e-6)
    assert_almost_equal(t5[1, 2], 0, atol=1e-6)

    var rot_y_0 = Matrix4x4.rotation_y(degrees=0)
    var t6 = rot_y_0.tensor()
    assert_almost_equal(t6[0, 0], 1, atol=1e-6)
    assert_almost_equal(t6[0, 2], 0, atol=1e-6)
    assert_almost_equal(t6[2, 0], 0, atol=1e-6)
    assert_almost_equal(t6[2, 2], 1, atol=1e-6)

    var rot_y_90 = Matrix4x4.rotation_y(degrees=90)
    var t7 = rot_y_90.tensor()
    assert_almost_equal(t7[0, 0], 0, atol=1e-6)
    assert_almost_equal(t7[0, 2], -1, atol=1e-6)
    assert_almost_equal(t7[2, 0], 1, atol=1e-6)
    assert_almost_equal(t7[2, 2], 0, atol=1e-6)

    var rot_z_0 = Matrix4x4.rotation_z(degrees=0)
    var t8 = rot_z_0.tensor()
    assert_almost_equal(t8[0, 0], 1, atol=1e-6)
    assert_almost_equal(t8[0, 1], 0, atol=1e-6)
    assert_almost_equal(t8[1, 0], 0, atol=1e-6)
    assert_almost_equal(t8[1, 1], 1, atol=1e-6)

    var rot_z_90 = Matrix4x4.rotation_z(degrees=90)
    var t9 = rot_z_90.tensor()
    assert_almost_equal(t9[0, 0], 0, atol=1e-6)
    assert_almost_equal(t9[0, 1], 1, atol=1e-6)
    assert_almost_equal(t9[1, 0], -1, atol=1e-6)
    assert_almost_equal(t9[1, 1], 0, atol=1e-6)


def test_matrix_matrix_mul() raises:
    var a = Matrix4x4(filled=2)
    var b = Matrix4x4(filled=3)
    var c = a * b
    print(c)
    assert c[0][0] == 6
    assert c[1][1] == 6
    assert c[2][2] == 6
    assert c[3][3] == 6


def test_matrix_homogenous_vector_4d_mul() raises:
    var a = Matrix4x4(filled=2)
    var b: HomogenousVector4d = [2, 3, 4, 5]
    var c = a * b
    print(c)
    print('w: ', c.w())
    # 2 * 2 + 3 * 2 + 4 * 2 + 5 * 2 = 4 + 6 + 8 + 10 = 28
    assert c[0] == 28
    assert c[1] == 28
    assert c[2] == 28
    assert c[3] == 28



def test_pixel_drawing() raises:
    
    var cube = Cube(
        [
            {1, 1, 1}, {-1, 1, 1}, {-1, -1, 1}, {1, -1, 1},
            {1, -1, -1}, {1, 1, -1}, {-1, 1, -1}, {-1, -1, -1}
        ]
    )


    # print(cube)



def test_rendering() raises:
    var src = Image[512, 512, 3, image_space=.RGB_f96](uninitialized=False)

    var renderer = Renderer(src^)


    var circle = Circle(position=[0, 0, 0], radius=0.5)

    renderer.render(circle)

    renderer.write("test_data/test_rendering.png")
    # var tensor = src.tensor()
    # for x in range(src.w):
    #     for y in range(src.h):
    #         render_circle[src.h, src.w, src.ch](tensor, circle, Int(x), Int(y))
    # # tensor[0, 0, 0] = 1.0
    # # tensor[0, 9, 0] = 1.0
    # # tensor[9, 0, 0] = 1.0
    # # tensor[9, 9, 0] = 1.0


    # image_write(src, "test_data/test_rendering.png")



def main() raises:
    test_rendering()
    # TestSuite.discover_tests[__functions_in_module()]().run()