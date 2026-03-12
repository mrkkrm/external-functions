module sim_api_base
    use iso_c_binding
    implicit none

    enum, bind(c)
        enumerator :: SIM_OK
        enumerator :: SIM_ERROR
    end enum

    integer, parameter :: EK = KIND(SIM_OK)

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
        procedure(f_init),   deferred :: initialize
        procedure(f_update), deferred :: update
        procedure(f_final),  deferred :: finalize
    end type

    abstract interface
        function f_init(this, log_cb, in_names, out_names) result(stat)
            import :: sim_component, c_funptr, c_int, sim_string
            class(sim_component), intent(inout) :: this
            type(c_funptr), intent(in) :: log_cb
            type(sim_string), intent(in) :: in_names(:), out_names(:)
            integer(c_int) :: stat
        end function

        function f_update(this, time, dt, inputs, outputs) result(stat)
            import :: sim_component, c_double, c_int
            class(sim_component), intent(inout) :: this
            real(c_double), intent(in)  :: time, dt
            real(c_double), intent(in)  :: inputs(:)
            real(c_double), intent(out) :: outputs(:)
            integer(c_int) :: stat
        end function

        subroutine f_final(this)
            import :: sim_component
            class(sim_component), intent(inout) :: this
        end subroutine
    end interface

end module sim_api_base
