module bridge_multi

    use iso_c_binding
    implicit none

    interface
        !---------------------------------------------------------------------
        function cpp_initialize_python( py_module_name, &
                                        py_func_initialize, &
                                        py_func_update, &
                                        py_func_finalize, &
                                        py_state_data, &
                                        num_inputs, &
                                        num_outputs, &
                                        inputs, &
                                        outputs) &
                                        result(handle) &
                                        bind(c, name="cpp_initialize_python")
            import :: c_ptr, c_char, c_double, c_int
            type(c_ptr)              :: handle
            character(kind=c_char)   :: py_module_name(*)
            character(kind=c_char)   :: py_func_initialize(*)
            character(kind=c_char)   :: py_func_update(*)
            character(kind=c_char)   :: py_func_finalize(*)
            character(kind=c_char)   :: py_state_data(*)
            integer  (c_int), value  :: num_inputs
            integer  (c_int), value  :: num_outputs
            real     (c_double)      :: inputs(*)
            real     (c_double)      :: outputs(*)
        end function
        !---------------------------------------------------------------------
        function cpp_update_python(handle) result(status) bind(c, name="cpp_update_python")
            import :: c_int, c_ptr
            integer(c_int) :: status
            type(c_ptr), value :: handle
        end function
        !---------------------------------------------------------------------
        function cpp_finalize_python(handle) result(status) bind(c, name="cpp_finalize_python")
            import :: c_int, c_ptr
            integer(c_int) :: status
            type(c_ptr), value :: handle
        end function
        !---------------------------------------------------------------------
        function cpp_shutdown_interpreter() result(status) bind(c, name="cpp_shutdown_interpreter")
            import :: c_int
            integer(c_int) :: status
        end function
        !---------------------------------------------------------------------
    end interface

end module


!! The follow is yet untested. It is to be used for saving and loading checkpoints.

module bridge_interop
    use iso_c_binding
    implicit none

    ! --- Interfaces to your C++ bridge functions ---
    interface
        function get_state_size() bind(c, name="get_state_size")
            import :: c_int
            integer(c_int) :: get_state_size
        end function

        subroutine pack_state(buffer, buffer_size) bind(c, name="pack_state")
            import :: c_char, c_int
            character(kind=c_char), intent(out) :: buffer(*)
            integer(c_int), value :: buffer_size
        end subroutine

        subroutine unpack_state(buffer, buffer_size) bind(c, name="unpack_state")
            import :: c_char, c_int
            character(kind=c_char), intent(in) :: buffer(*)
            integer(c_int), value :: buffer_size
        end subroutine
    end interface

contains

    subroutine save_checkpoint(filename)
        character(len=*), intent(in) :: filename
        integer(c_int) :: sz
        ! We use a character array of kind=c_char to represent raw bytes
        character(kind=c_char), allocatable :: byte_buffer(:)
        integer :: unit_num

        ! 1. Ask C++/Python how much space we need
        sz = get_state_size()

        if (sz <= 0) then
            print *, "Error: Python state is empty or invalid."
            return
        end if

        ! 2. Allocate the exact number of bytes in Fortran
        allocate(byte_buffer(sz))

        ! 3. Tell C++ to fill our Fortran memory with the pickled dictionary
        call pack_state(byte_buffer, sz)

        ! 4. Stream the raw bytes to a binary file
        open(newunit=unit_num, file=filename, access='stream', status='replace')
        write(unit_num) byte_buffer
        close(unit_num)

        print *, "Successfully checkpointed ", sz, " bytes to ", filename
        deallocate(byte_buffer)
    end subroutine

    subroutine load_checkpoint(filename)
        character(len=*), intent(in) :: filename
        integer :: unit_num, sz
        character(kind=c_char), allocatable :: byte_buffer(:)

        ! 1. Open file and determine size from the filesystem
        open(newunit=unit_num, file=filename, access='stream', status='old')
        inquire(unit=unit_num, size=sz)

        allocate(byte_buffer(sz))

        ! 2. Read raw bytes into Fortran memory
        read(unit_num) byte_buffer
        close(unit_num)

        ! 3. Pass the buffer back to C++/Python to rebuild the dictionary
        call unpack_state(byte_buffer, int(sz, c_int))

        print *, "Successfully restored state from ", filename
        deallocate(byte_buffer)
    end subroutine

end module
