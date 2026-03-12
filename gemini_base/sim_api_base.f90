module sim_api_base
    use iso_c_binding
    implicit none

    integer(c_int), parameter :: SIM_OK    = 0
    integer(c_int), parameter :: SIM_ERROR = 1

    ! --- String Descriptor for Interop ---
    type, bind(c) :: sim_string
        type(c_ptr)    :: data   = c_null_ptr
        integer(c_int) :: length = 0
    end type
    
    ! --- Logger Callback Interface ---
    abstract interface
        subroutine logger_interface(level, message) bind(c)
            import :: c_int, c_char
            integer(c_int), value :: level
            character(kind=c_char), intent(in) :: message(*)
        end subroutine
    end interface

    ! --- The Pure Fortran Contract ---
    type, abstract :: sim_component
    contains
        procedure(init_if),   deferred :: initialize
        procedure(update_if), deferred :: update
        procedure(final_if),  deferred :: finalize
    end type

    abstract interface
        function init_if(this, log_cb, in_names, out_names) result(stat)
            import :: sim_component, c_funptr, c_int, sim_string
            class(sim_component), intent(inout) :: this
            type(c_funptr), intent(in) :: log_cb
            type(sim_string), intent(in) :: in_names(:), out_names(:)
            integer(c_int) :: stat
        end function

        function update_if(this, time, dt, inputs, outputs) result(stat)
            import :: sim_component, c_double, c_int
            class(sim_component), intent(inout) :: this
            real(c_double), intent(in)  :: time, dt
            real(c_double), intent(in)  :: inputs(:)
            real(c_double), intent(out) :: outputs(:)
            integer(c_int) :: stat
        end function

        subroutine final_if(this)
            import :: sim_component
            class(sim_component), intent(inout) :: this
        end subroutine
    end interface

end module sim_api_base
