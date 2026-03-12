program main

    use bridge_multi
    use iso_c_binding
    implicit none

    integer(c_int)                :: status
    type(c_ptr)                   :: h1, h2
    character(len=*), parameter   :: py_module_name     = 'userfun'//c_null_char
    character(len=*), parameter   :: py_func_initialize = 'initialize'//c_null_char
    character(len=*), parameter   :: py_func_update     = 'update'//c_null_char
    character(len=*), parameter   :: py_func_finalize   = 'finalize'//c_null_char
    character(len=:), allocatable :: state1, state2
    integer(c_int),   parameter   :: ni = 1
    integer(c_int),   parameter   :: no = 4
    real(c_double)                :: inputs (ni) = 0.0
    real(c_double)                :: outputs(no) = 0.0

    real(c_double), parameter     :: dt = 0.1  !! time step size
    real(c_double)                :: t         !! time

    integer :: ii

    state1 = get_py_state_data('{}')
    state2 = get_py_state_data('{"mult":20.0,"count":99,"fart":"poop"}')

    h1 = cpp_initialize_python( py_module_name, &
                                py_func_initialize, &
                                py_func_update, &
                                py_func_finalize, &
                                state1, &
                                ni, &
                                no, &
                                inputs, &
                                outputs )

    h2 = cpp_initialize_python( py_module_name, &
                                py_func_initialize, &
                                py_func_update, &
                                py_func_finalize, &
                                state2, &
                                ni, &
                                no, &
                                inputs, &
                                outputs )

    do ii=0, 25
        t = dt*ii
        inputs = t
        status = cpp_update_python(h1); !! write(*,*) ii, ": ", real(outputs,4)
        status = cpp_update_python(h2); write(*,*) ii, ": ", real(outputs,4)
    end do

    status = cpp_finalize_python(h1)
    status = cpp_finalize_python(h2)
    status = cpp_shutdown_interpreter()

    contains

    function get_py_state_data(default) result(arg)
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
