module valve_plugin
    use sim_api_base
    use iso_c_binding
    implicit none

    type, extends(sim_component) :: valve_t
        real(c_double) :: open_pct
        type(c_funptr) :: log_cb
    contains
        procedure :: initialize => valve_init
        procedure :: update     => valve_update
        procedure :: finalize   => valve_finalize
    end type

contains

    function valve_init(this, log_cb, in_names, out_names) result(stat)
        class(valve_t), intent(inout) :: this
        type(c_funptr), intent(in)    :: log_cb
        type(sim_string), intent(in)  :: in_names(:), out_names(:)
        integer(c_int) :: stat
        
        this%log_cb = log_cb
        this%open_pct = 0.5 
        stat = SIM_OK
    end function

    function valve_update(this, time, dt, inputs, outputs) result(stat)
        class(valve_t), intent(inout) :: this
        real(c_double), intent(in)  :: time, dt
        real(c_double), intent(in)  :: inputs(:)
        real(c_double), intent(out) :: outputs(:)
        integer(c_int) :: stat
        
        outputs(1) = inputs(1) * this%open_pct
        stat = SIM_OK
    end function

    subroutine valve_finalize(this)
        class(valve_t), intent(inout) :: this
    end subroutine

    function plugin_init(log_cb, num_in, in_names, num_out, out_names) bind(c) result(handle)
        type(c_ptr) :: handle
        type(c_funptr), value :: log_cb
        integer(c_int), value :: num_in, num_out
        type(sim_string), intent(in) :: in_names(num_in), out_names(num_out)
        type(valve_t), pointer :: v
        integer(c_int) :: stat
        
        allocate(v)
        stat = v%initialize(log_cb, in_names, out_names)
        handle = c_loc(v)
    end function
    
    function plugin_update(handle, time, dt, num_inputs, inputs, num_outputs, outputs) bind(c) result(stat)
        integer(c_int) :: stat
        type(c_ptr), value :: handle
        real(c_double), value :: time, dt
        integer(c_int), value :: num_inputs, num_outputs
        real(c_double), intent(in)  :: inputs(num_inputs)
        real(c_double), intent(out) :: outputs(num_outputs)
        type(valve_t), pointer :: v
        
        call c_f_pointer(handle, v)
        stat = v%update(time, dt, inputs, outputs)
    end function

    subroutine plugin_finalize(handle) bind(c)
        type(c_ptr), value :: handle
        type(valve_t), pointer :: v
        
        call c_f_pointer(handle, v)
        call v%finalize()
        deallocate(v)
    end subroutine

end module valve_plugin
