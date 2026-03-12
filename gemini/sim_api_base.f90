module sim_api_base
    use iso_c_binding
    implicit none

    ! API Versioning
    integer(c_int), parameter :: SIM_API_VERSION = 202601

    ! Status Codes
    integer(c_int), parameter :: SIM_OK    = 0
    integer(c_int), parameter :: SIM_ERROR = 1

    ! Abstract Base for Fortran "Object-Oriented" Users
    type, abstract :: sim_component
    contains
        procedure(update_interface), deferred :: update
    end type

    abstract interface
        subroutine update_interface(this, time, dt, in_size, inputs, out_size, outputs)
            import :: sim_component, c_double, c_int
            class(sim_component), intent(inout) :: this
            real(c_double), value               :: time, dt
            integer(c_int), value               :: in_size, out_size
            real(c_double), intent(in)          :: inputs(in_size)
            real(c_double), intent(out)         :: outputs(out_size)
        end subroutine
    end interface

end module sim_api_base
