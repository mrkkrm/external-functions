program main

    use python_bridge
    use iso_c_binding
    implicit none

    integer(c_int), parameter :: ni = 3
    integer(c_int), parameter :: no = 4

    real(c_double), parameter :: dt = 0.1  !! time step size
    real(c_double)            :: t         !! time

    real(c_double) :: inputs (ni) = 0.0
    real(c_double) :: outputs(no) = 0.0

    character(len=*), parameter :: py_module_name     = 'userfun'//c_null_char
    character(len=*), parameter :: py_func_initialize = 'initialize'//c_null_char
    character(len=*), parameter :: py_func_update     = 'update'//c_null_char
    character(len=*), parameter :: py_func_finalize   = 'null'//c_null_char

    character(len=:), allocatable :: py_data_init

    integer :: ii

    py_data_init = get_py_data_init('{"fart":"smell","matlab":"done"}')


    call py_init(py_module_name, py_func_initialize, py_func_update, py_func_finalize, py_data_init)

    do ii=0, 25
        t = dt*ii
        inputs = t*[1, 1, 1]
        call py_update(inputs, outputs, ni, no)
        write(*,*) ii, ": ", real(outputs,4)
    end do

    call py_finalize()

    contains

    function get_py_data_init(default) result(arg)
        character(len=*), intent(in) :: default
        character(len=:), allocatable :: arg
        integer, parameter :: argn = 1
        integer :: arg_len
        call get_command_argument(argn,length=arg_len)
        if (arg_len>0) then
            allocate(character(len=arg_len) :: arg)
            call get_command_argument(1,value=arg)
            arg = arg//c_null_char
        else
            arg = default//c_null_char
        endif
    end function

end program
