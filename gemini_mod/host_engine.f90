module host_engine
    use iso_c_binding
    use sim_api_base
    implicit none

    integer(c_int), parameter :: RTLD_LAZY = 1

    interface
        function dlopen(filename, flags) bind(c, name="dlopen")
            import :: c_ptr, c_char, c_int
            type(c_ptr) :: dlopen
            character(kind=c_char), intent(in) :: filename(*)
            integer(c_int), value :: flags
        end function
        function dlsym(handle, symbol) bind(c, name="dlsym")  !! dlsym returns a c_ptr; should be transferred to c_funptr
            import :: c_funptr, c_char, c_ptr
            type(c_funptr) :: dlsym
            type(c_ptr), value :: handle
            character(kind=c_char), intent(in) :: symbol(*)
        end function
        function dlerror() bind(c, name="dlerror")
            import :: c_ptr
            type(c_ptr) :: dlerror
        end function
        subroutine dlclose(handle) bind(c, name="dlclose")
            import :: c_ptr
            type(c_ptr), value :: handle
        end subroutine
    end interface

    type :: sim_library
        private
        type(c_ptr) :: lib_handle  = c_null_ptr
        type(c_ptr) :: inst_handle = c_null_ptr

        procedure(c_init_if),   pointer, nopass :: p_init   => null()
        procedure(c_update_if), pointer, nopass :: p_update => null()
        procedure(c_final_if),  pointer, nopass :: p_finalize  => null()
    contains
        procedure :: load
        procedure :: update
        procedure :: finalize
    end type

    abstract interface
        function c_init_if(log_cb, num_in, in_names, num_out, out_names) bind(c)
            import :: c_ptr, c_funptr, c_int, sim_string
            type(c_ptr) :: c_init_if
            type(c_funptr), value :: log_cb
            integer(c_int), value :: num_in, num_out
            type(sim_string), intent(in) :: in_names(*), out_names(*)
        end function

        function c_update_if(handle, time, dt, num_inputs, inputs, num_outputs, outputs) bind(c)
            import :: c_ptr, c_double, c_int
            integer(c_int) :: c_update_if
            type(c_ptr), value :: handle
            real(c_double), value :: time, dt
            integer(c_int), value :: num_inputs, num_outputs
            real(c_double), intent(in)  :: inputs(num_inputs)
            real(c_double), intent(out) :: outputs(num_outputs)
        end function

        subroutine c_final_if(handle) bind(c)
            import :: c_ptr
            type(c_ptr), value :: handle
        end subroutine
    end interface


    contains

    function load(this, filename, in_labels, out_labels) result(stat)
        class(sim_library), intent(inout) :: this
        character(len=*), intent(in) :: filename
        character(len=*), intent(in), target :: in_labels(:), out_labels(:)
        integer(c_int) :: stat
        type(sim_string), allocatable :: c_in(:), c_out(:)
        integer :: i

        this%lib_handle = dlopen(filename // c_null_char, RTLD_LAZY)
        if (.not. c_associated(this%lib_handle)) then
            print *, "Error: Could not dynamically load ", filename
            stat = SIM_ERROR
            return
        end if

        call c_f_procpointer(dlsym(this%lib_handle, "plugin_init" // c_null_char), this%p_init)
        call c_f_procpointer(dlsym(this%lib_handle, "plugin_update" // c_null_char), this%p_update)
        call c_f_procpointer(dlsym(this%lib_handle, "plugin_finalize" // c_null_char), this%p_finalize)

        ! Build Descriptor Arrays for Interop
        allocate(c_in(size(in_labels)))
        do i = 1, size(in_labels)
            c_in(i)%data = c_loc(in_labels(i))
            c_in(i)%length = len_trim(in_labels(i))
        end do

        allocate(c_out(size(out_labels)))
        do i = 1, size(out_labels)
            c_out(i)%data = c_loc(out_labels(i))
            c_out(i)%length = len_trim(out_labels(i))
        end do

        this%inst_handle = this%p_init(c_funloc(host_logger), &
                                       size(c_in, kind=c_int), c_in, &
                                       size(c_out, kind=c_int), c_out)
        stat = SIM_OK
    end function

    function update(this, time, dt, inputs, outputs) result(stat)
        class(sim_library), intent(inout) :: this
        real(c_double), intent(in)  :: time, dt
        real(c_double), intent(in)  :: inputs(:)
        real(c_double), intent(out) :: outputs(:)
        integer(c_int) :: stat

        stat = this%p_update(this%inst_handle, time, dt, &
                             size(inputs, kind=c_int), inputs, &
                             size(outputs, kind=c_int), outputs)
    end function

    subroutine finalize(this)
        class(sim_library), intent(inout) :: this
        if (c_associated(this%lib_handle)) then
            call this%p_finalize(this%inst_handle)
            call dlclose(this%lib_handle)
        end if
    end subroutine

    subroutine host_logger(level, msg_ptr) bind(c)
        integer(c_int), value :: level
        type(c_ptr), value :: msg_ptr
        character(kind=c_char), pointer :: f_msg(:)
        integer :: i, length
        length = 0
        call c_f_pointer(msg_ptr, f_msg, [1024])
        do i = 1, 1024
            if (f_msg(i) == c_null_char) then
                length = i - 1
                exit
            end if
        end do
        print '(A,I0,A,A)', "HOST LOG [LVL ", level, "]: ", f_msg(1:length)
    end subroutine

end module host_engine
