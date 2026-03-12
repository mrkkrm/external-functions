module dlfcn_api

    ! Fortran module wrapper for POSIX dlfcn.h API

    use iso_c_binding
    implicit none
    private

    ! The public API (Basic C functions)
    public :: dlopen, dlsym, dlclose

    ! The public API (Fortran wrappers)
    public :: f_dlopen, f_dlsym, f_dlclose

    integer(c_int), parameter :: RTLD_LAZY = 1
    integer(c_int), parameter :: RTLD_NOW  = 2

    enum, bind(c)
        enumerator :: DLFCN_OK = 0
        enumerator :: DLFCN_DLOPEN_ERROR = 1
        enumerator :: DLFCN_DLSYM_ERROR = 2
    end enum
    integer, parameter :: EK = KIND(DLFCN_OK) ! This should be C_INT or KIND=4

    interface

        ! Open the shared object FILE and map it in;
        ! return a handle that can be passed to `dlsym` to get symbol values from it.
        function dlopen(lib_filename, mode) bind(c, name="dlopen") result(lib_handle)
            import :: c_ptr, c_char, c_int
            character(kind=c_char), intent(in) :: lib_filename(*)
            integer(c_int), value :: mode
            type(c_ptr) :: lib_handle
        end function

        ! Find the run-time address in the shared object HANDLE refers to of the symbol called NAME.
        function dlsym(lib_handle, sym_name) bind(c, name="dlsym") result(sym_address)
            import :: c_char, c_ptr
            type(c_ptr), value :: lib_handle
            character(kind=c_char), intent(in) :: sym_name(*)
            type(c_ptr) :: sym_address
        end function

        ! Unmap and close a shared object opened by `dlopen`.
        ! The handle cannot be used again after calling `dlclose`.
        function dlclose(lib_handle) bind(c, name="dlclose") result(status)
            import :: c_ptr, c_int
            type(c_ptr), value :: lib_handle
            integer(c_int) :: status
        end function

        ! When any of the above functions fails, call this function to return a string describing the error.
        ! Each call resets the error string so that a following call returns null.
        function dlerror() bind(c, name="dlerror") result(errmsg)
            import :: c_ptr
            type(c_ptr) :: errmsg
        end function

    end interface

    contains

    function f_dlopen(lib_filename, status, errmsg) result(lib_handle)
        character(len=*), intent(in) :: lib_filename
        integer, intent(out) :: status
        character(len=:), allocatable, intent(out), optional :: errmsg
        type(c_ptr) :: lib_handle

        lib_handle = dlopen(trim(lib_filename)//c_null_char, RTLD_LAZY)

        if (.not.c_associated(lib_handle)) then
            status = DLFCN_DLOPEN_ERROR
            if (present(errmsg)) errmsg = "Error: F_DLOPEN: "//f_dlerror()
            return
        endif

        status = DLFCN_OK
        if (present(errmsg)) errmsg = ""

    end function

    function f_dlsym(lib_handle, sym_name, status, errmsg) result(sym_address)
        type(c_ptr), intent(in) :: lib_handle
        character(len=*), intent(in) :: sym_name
        integer, intent(out) :: status
        character(len=:), allocatable, intent(out), optional :: errmsg
        type(c_funptr) :: sym_address
        type(c_ptr) :: raw_address ! dlsym returns a c_ptr; transfer to c_funptr

        raw_address = dlsym(lib_handle, trim(sym_name)//c_null_char)

        if (.not.c_associated(raw_address)) then
            sym_address = c_null_funptr
            status = DLFCN_DLSYM_ERROR
            if (present(errmsg)) errmsg = "Error: F_DLSYM: "//f_dlerror()
            return
        endif

        sym_address = transfer(raw_address, sym_address)
        status = DLFCN_OK
        if (present(errmsg)) errmsg = ""

    end function

    subroutine f_dlclose(lib_handle, status, errmsg)
        type(c_ptr), intent(inout) :: lib_handle
        integer, intent(out) :: status
        character(len=:), allocatable, intent(out), optional :: errmsg

        if (c_associated(lib_handle)) then
            status = dlclose(lib_handle)
            lib_handle = c_null_ptr
        endif

        status = DLFCN_OK
        if (present(errmsg)) errmsg = ""

    end subroutine

    function f_dlerror() result(errmsg)
        character(len=:), allocatable :: errmsg
        type(c_ptr) :: c_errmsg
        c_errmsg = dlerror()
        if (.not.c_associated(c_errmsg)) then
            errmsg = ""
        else
            errmsg = f_string(c_errmsg)
        endif
    end function

    function f_string(c_string)
        type(c_ptr), intent(in) :: c_string
        character(len=:), allocatable :: f_string
        character(kind=c_char), pointer :: char_array(:)
        integer(c_size_t) :: length

        interface
            integer(c_size_t) function c_strlen(p) bind(c, name="strlen")
                import :: c_ptr, c_size_t
                type(c_ptr), value :: p
            end function
        end interface

        if (.not. c_associated(c_string)) then
            f_string = ""
            return
        end if

        length = int(c_strlen(c_string))
        call c_f_pointer(c_string, char_array, [length])
        allocate(character(len=length) :: f_string)
        f_string = transfer(char_array(1:length), f_string)

    end function

end module
