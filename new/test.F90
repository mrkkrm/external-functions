program test

    use iso_c_binding
    use dlfcn_api

    implicit none

        type(c_ptr) :: lib_handle
        type(c_funptr) :: sym_address
        integer :: status

        character(len=:), allocatable :: errmsg

        lib_handle = f_dlopen('../gemini_mod/valve_plugin.so', status, errmsg)
        write(*,"('Status = ',i0)") status
        if (status /= 0) write(*,*) errmsg

        sym_address = f_dlsym(lib_handle, 'plugin_init', status, errmsg)
        write(*,"('Status = ',i0)") status
        if (status /= 0) write(*,*) errmsg

        call f_dlclose(lib_handle, status, errmsg)
        write(*,"('Status = ',i0)") status
        if (status /= 0) write(*,*) errmsg


end program
