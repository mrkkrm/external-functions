module dynamic_loader
    use iso_c_binding
    implicit none

    integer(c_int), parameter :: RTLD_LAZY = 1

    interface
        function dlopen(filename, flag) bind(c, name='dlopen')
            use iso_c_binding
            type(c_ptr) :: dlopen
            character(kind=c_char), intent(in) :: filename(*)
            integer(c_int), value :: flag
        end function dlopen

        function dlsym(handle, symbol) bind(c, name='dlsym')
            use iso_c_binding
            type(c_funptr) :: dlsym  !! Actually, this is not quite right. This should be a c_ptr, and you need to transfer to a c_funptr
            type(c_ptr), value :: handle
            character(kind=c_char), intent(in) :: symbol(*)
        end function dlsym

        function dlclose(handle) bind(c, name='dlclose')
            use iso_c_binding
            integer(c_int) :: dlclose
            type(c_ptr), value :: handle
        end function dlclose
    end interface

    abstract interface
        function compute_func(x, y) bind(c)
            use iso_c_binding
            real(c_double) :: compute_func
            real(c_double), value :: x, y
        end function compute_func
    end interface

    type(c_ptr   ) :: h
    type(c_funptr) :: func_ptr
    procedure(compute_func), pointer :: compute

contains

    subroutine libopen(lib_name, status)
        character(len=*), intent(in) :: lib_name
        integer, intent(out) :: status

        ! Load library
        h = dlopen(trim(lib_name)//c_null_char, RTLD_LAZY)
        if (.not. c_associated(h)) then
            status = -1
            return
        end if

        ! Get function pointer
        func_ptr = dlsym(h, 'compute'//c_null_char)
        if (.not. c_associated(func_ptr)) then
            status = -2
            return
        end if

        ! Convert to Fortran procedure pointer
        call c_f_procpointer(func_ptr, compute)

        status = 0

    end subroutine libopen

    subroutine libclose(status)
        integer, intent(out) :: status
        status = dlclose(h)
    end subroutine libclose


end module dynamic_loader


program dynamic_library_test

    use dynamic_loader

    implicit none

    ! Variables
    real(8) :: x, y, result
    integer :: status

    ! Test the function
    x = 5.0d0
    y = 3.0d0

    call libopen("./libmath1.so", status)
    write(*,*) "result1   = ", compute(x,y)
    call libclose(status)

    call libopen("./libmath2.so", status)
    write(*,*) "result2   = ", compute(x,y)
    call libclose(status)

    call libopen("./flib.so", status)
    write(*,*) "result3-1 = ", compute(x,y)
    write(*,*) "result3-2 = ", compute(x,y)
    write(*,*) "result3-3 = ", compute(x,y)
    write(*,*) "result3-4 = ", compute(x,y)
    write(*,*) "result3-5 = ", compute(x,y)
    call libclose(status)

end program dynamic_library_test
