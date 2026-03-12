module valve_plugin
    use sim_api_base
    implicit none

    type, extends(sim_component) :: valve_t
        real(c_double) :: open_pct = 0.5
    contains
        procedure :: update => valve_update
    end type

contains

    ! Required Binary Export for 'init'
    function init(handle, api_ver) bind(c, name="init")
        integer(c_int) :: init
        type(c_ptr), intent(out) :: handle
        integer(c_int), intent(out) :: api_ver
        type(valve_t), pointer :: v

        allocate(v)
        handle = c_loc(v)
        api_ver = SIM_API_VERSION
        init = SIM_OK
    end function

    subroutine valve_update(this, t, dt, isz, inputs, osz, outputs)
        class(valve_t), intent(inout) :: this
        real(c_double), value :: t, dt
        integer(c_int), value :: isz, osz
        real(c_double) :: inputs(isz), outputs(osz)

        outputs(1) = inputs(1) * this%open_pct
    end subroutine

    ! Bridge for the host (The "Magic")
    function update_bridge(h, t, d, isz, i, osz, o) bind(c, name="update")
        integer(c_int) :: update_bridge
        type(c_ptr), value :: h
        real(c_double), value :: t, d
        integer(c_int), value :: isz, osz
        real(c_double) :: i(isz), o(osz)
        class(valve_t), pointer :: v

        call c_f_pointer(h, v)
        call v%update(t, d, isz, i, osz, o)
        update_bridge = SIM_OK
    end function
end module
