program sim_main
    use host_engine
    implicit none

    type(ComponentInstance) :: valve_inst
    integer(c_int) :: stat, ver
    real(c_double) :: inputs(1) = [100.0], outputs(1) = [0.0]

    ! 1. Load Library (Simplified for mock)
    valve_inst%lib_ptr = dlopen("./valve_plugin.so" // c_null_char, 1)

    ! 2. Bind Procedures
    call c_f_procpointer(dlsym(valve_inst%lib_ptr, "update"//c_null_char), valve_inst%update)

    ! 3. Initialize Instance
    ! (Normally you'd look up the 'init' pointer too)
    ! For mock purposes, assume we call the init we found
    ! stat = valve_init(valve_inst%inst_ptr, ver)

    ! 4. Run Step
    stat = valve_inst%update(valve_inst%inst_ptr, 1.0_8, 0.1_8, 1, inputs, 1, outputs)

    print *, "Valve Result: ", outputs(1)

end program
