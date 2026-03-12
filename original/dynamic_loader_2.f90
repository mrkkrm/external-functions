module dynamic_loader
    use iso_c_binding
    implicit none
    private

    ! Public API
    public :: libopen, libclose, compute, compute_func

    integer(c_int), parameter :: RTLD_LAZY = 1

    interface
        function dlopen(filename, flag) bind(c, name='dlopen')
            import
            type(c_ptr) :: dlopen
            character(kind=c_char), intent(in) :: filename(*)
            integer(c_int), value :: flag
        end function dlopen

        function dlsym(handle, symbol) bind(c, name='dlsym')
            import
            type(c_ptr) :: dlsym  !! Changed to c_ptr for C compliance
            type(c_ptr), value :: handle
            character(kind=c_char), intent(in) :: symbol(*)
        end function dlsym

        function dlclose(handle) bind(c, name='dlclose')
            import
            integer(c_int) :: dlclose
            type(c_ptr), value :: handle
        end function dlclose
    end interface

    abstract interface
        function compute_func(x, y) bind(c)
            import
            real(c_double) :: compute_func
            real(c_double), value :: x, y
        end function compute_func
    end interface

    ! Internal state
    type(c_ptr), save :: h = c_null_ptr
    procedure(compute_func), pointer :: compute => null()

contains

    subroutine libopen(lib_name, status)
        character(len=*), intent(in) :: lib_name
        integer, intent(out) :: status
        type(c_ptr) :: raw_ptr
        type(c_funptr) :: proc_ptr

        ! 1. Load library
        h = dlopen(trim(lib_name) // c_null_char, RTLD_LAZY)
        if (.not. c_associated(h)) then
            status = -1
            return
        end if

        ! 2. Get the symbol as a generic data pointer
        raw_ptr = dlsym(h, 'compute' // c_null_char)
        if (.not. c_associated(raw_ptr)) then
            status = -2
            return
        end if

        ! 3. Standard-compliant bitwise transfer to function pointer
        proc_ptr = transfer(raw_ptr, proc_ptr)

        ! 4. Convert to Fortran procedure pointer
        call c_f_procpointer(proc_ptr, compute)

        status = 0
    end subroutine libopen

    subroutine libclose(status)
        integer, intent(out) :: status
        if (c_associated(h)) then
            status = dlclose(h)
            h = c_null_ptr
            compute => null()
        else
            status = 0
        end if
    end subroutine libclose

end module dynamic_loader
