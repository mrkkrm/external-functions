module cnv_lib_api

    use iso_c_binding

    implicit none

    enum, bind(c)
        enumerator :: SIM_OK
        enumerator :: SIM_ERROR
    end enum
    integer, parameter :: EK = KIND(SIM_OK)

    ! --- String Descriptor for Interop ---
    type, bind(c) :: sim_string
        type    (c_ptr) :: data   = c_null_ptr
        integer (c_int) :: length = 0
    end type

    ! --- Logger Callback Interface ---
    abstract interface
        subroutine logger_interface(level, message) bind(c)
            import :: c_int, c_char
            integer(c_int), value :: level
            character(kind=c_char), intent(in) :: message(*)
        end subroutine
    end interface

    type, bind(c) :: blah
        real (c_double) :: time, dt
    end type

    ! --- The Fortran/C Interoperable Procedures ---
    abstract interface
        function c_init(log_cb, num_inputs, in_names, num_outputs, out_names) bind(c) result(status)
            import :: c_ptr, c_funptr, c_int, sim_string
            type    (c_funptr),   value      :: log_cb
            integer (c_int),      value      :: num_inputs
            integer (c_int),      value      :: num_outputs
            type    (sim_string), intent(in) :: in_names(*)
            type    (sim_string), intent(in) :: out_names(*)
            type    (c_ptr)                  :: status
        end function

        function c_update(handle, time, dt, num_inputs, inputs, num_outputs, outputs) bind(c) result(status)
            import :: c_ptr, c_double, c_int
            type    (c_ptr),    value       :: handle
            real    (c_double), value       :: time, dt
            integer (c_int),    value       :: num_inputs
            integer (c_int),    value       :: num_outputs
            real    (c_double), intent(in)  :: inputs(num_inputs)
            real    (c_double), intent(out) :: outputs(num_outputs)
            integer (c_int)                 :: status
        end function

        subroutine c_final(handle) bind(c)
            import :: c_ptr
            type(c_ptr), value :: handle
        end subroutine
    end interface

    ! --- The Pure Fortran Contract ---
    type, abstract :: cnv_lib_component
    contains
        procedure(f_init),   deferred :: initialize
        procedure(f_update), deferred :: update
        procedure(f_final),  deferred :: finalize
    end type

    ! --- The Pure Fortran Procedures ---
    abstract interface
        function f_init(self, log_cb, in_names, out_names) result(status)
            import :: cnv_lib_component, c_funptr, c_int, sim_string
            class (cnv_lib_component), intent(inout) :: self
            type (c_funptr),           intent(in)    :: log_cb
            type (sim_string),         intent(in)    :: in_names(:)
            type (sim_string),         intent(in)    :: out_names(:)
            integer (c_int)                          :: status
        end function

        function f_update(self, time, dt, inputs, outputs) result(status)
            import :: cnv_lib_component, c_double, c_int
            class (cnv_lib_component), intent(inout) :: self
            real (c_double),           intent(in)  :: time, dt
            real (c_double),           intent(in)  :: inputs(:)
            real (c_double),           intent(out) :: outputs(:)
            integer (c_int)                        :: status
        end function

        subroutine f_final(self)
            import :: cnv_lib_component
            class(cnv_lib_component), intent(inout) :: self
        end subroutine
    end interface

end module cnv_lib_api
