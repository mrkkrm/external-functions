module host_engine
    use iso_c_binding
    use sim_api_base
    implicit none

    ! Linux dlopen interfaces
    interface
        function dlopen(filename, flags) bind(c, name="dlopen")
            import :: c_ptr, c_char, c_int
            type(c_ptr) :: dlopen
            character(kind=c_char), intent(in) :: filename(*)
            integer(c_int), value :: flags
        end function
        function dlsym(handle, symbol) bind(c, name="dlsym")
            import :: c_ptr, c_char
            type(c_ptr) :: dlsym
            type(c_ptr), value :: handle
            character(kind=c_char), intent(in) :: symbol(*)
        end function
        function dlclose(handle) bind(c, name="dlclose")
            import :: c_ptr, c_int
            integer(c_int) :: dlclose
            type(c_ptr), value :: handle
        end function
    end interface

    type :: ComponentInstance
        character(len=32) :: name
        type(c_ptr)       :: lib_ptr = c_null_ptr
        type(c_ptr)       :: inst_ptr = c_null_ptr ! The Opaque Handle
        ! Procedure Pointers
        procedure(update_proc), pointer, nopass :: update => null()
    end type

    abstract interface
        function update_proc(h, t, d, isz, i, osz, o) bind(c)
            import :: c_ptr, c_double, c_int
            integer(c_int) :: update_proc
            type(c_ptr), value :: h
            real(c_double), value :: t, d
            integer(c_int), value :: isz, osz
            real(c_double) :: i(*), o(*)
        end function
    end interface

end module host_engine
