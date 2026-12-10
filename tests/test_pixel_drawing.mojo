from std.testing.suite import TestSuite
from momanim.pixel_drawing import Cube, Matrix, HomogenousVector4d, Vector, VectorType
from std.testing import assert_almost_equal




def test_matrix() raises:
    var eye = Matrix.eye()
    assert eye[0] == 1
    assert eye[5] == 1
    assert eye[10] == 1
    assert eye[15] == 1

    var translation = Matrix.translation(1, 2, 3)
    assert translation[3] == 1
    assert translation[7] == 2
    assert translation[11] == 3
    assert translation[15] == 1

    var scale = Matrix.scale(2, 3, 4)
    assert scale[0] == 2
    assert scale[5] == 3
    assert scale[10] == 4
    assert scale[15] == 1

    var rot_x_0 = Matrix.rotation_x(degrees=0)
    assert rot_x_0[0] == 1
    assert rot_x_0[5] == 0
    assert rot_x_0[6] == 0
    assert rot_x_0[9] == 1

    var rot_x_90 = Matrix.rotation_x(degrees=90)
    assert rot_x_90[0] == 1
    assert_almost_equal(rot_x_90[4], 0, atol=1e-6)
    assert_almost_equal(rot_x_90[5], -1, atol=1e-6)
    assert_almost_equal(rot_x_90[9], 0, atol=1e-6)
    assert_almost_equal(rot_x_90[10], 0, atol=1e-6)

    var rot_y_0 = Matrix.rotation_y(degrees=0)
    assert_almost_equal(rot_y_0[0], 1, atol=1e-6)
    assert_almost_equal(rot_y_0[2], 0, atol=1e-6)
    assert_almost_equal(rot_y_0[8], 0, atol=1e-6)
    assert_almost_equal(rot_y_0[10], 1, atol=1e-6)

    var rot_y_90 = Matrix.rotation_y(degrees=90)
    print(rot_y_90)
    assert_almost_equal(rot_y_90[0], 0, atol=1e-6)
    assert_almost_equal(rot_y_90[2], 1, atol=1e-6)
    assert_almost_equal(rot_y_90[8], -1, atol=1e-6)
    assert_almost_equal(rot_y_90[10], 0, atol=1e-6)

    var rot_z_0 = Matrix.rotation_z(degrees=0)
    assert_almost_equal(rot_z_0[0], 1, atol=1e-6)
    assert_almost_equal(rot_z_0[1], 0, atol=1e-6)
    assert_almost_equal(rot_z_0[4], 0, atol=1e-6)
    assert_almost_equal(rot_z_0[5], 1, atol=1e-6)

    var rot_z_90 = Matrix.rotation_z(degrees=90)
    assert_almost_equal(rot_z_90[0], 0, atol=1e-6)
    assert_almost_equal(rot_z_90[1], -1, atol=1e-6)
    assert_almost_equal(rot_z_90[4], 1, atol=1e-6)
    assert_almost_equal(rot_z_90[5], 0, atol=1e-6)


def test_matrix_matrix_mul() raises:
    var a = Matrix.filled(2)
    var b = Matrix.filled(2)
    var c = a * b
    print(c)
    assert c[0] == 4
    assert c[5] == 4
    assert c[10] == 4
    assert c[15] == 4


def test_matrix_homogenous_vector_4d_mul() raises:
    var a = Matrix.filled(2)
    var b = HomogenousVector4d(filled=2)
    var c = a * b
    print(c)
    print('w: ', c.w())
    assert c[0] == 16
    assert c[1] == 16
    assert c[2] == 16
    assert c[3] == 16



def test_pixel_drawing() raises:
    
    var cube = Cube(
        [
            {1, 1, 1}, {-1, 1, 1}, {-1, -1, 1}, {1, -1, 1},
            {1, -1, -1}, {1, 1, -1}, {-1, 1, -1}, {-1, -1, -1}
        ]
    )


    # print(cube)



def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()