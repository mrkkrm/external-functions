module flib

    use iso_c_binding

    implicit none

    integer :: counter = 0

    contains

    function compute(x, y) result(r) bind(c)
        real(c_double), value :: x, y
        real(c_double) :: r

        counter = counter + 1

        r = x + y + counter

    end function

end module
