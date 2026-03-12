program sim_main
    use host_engine
    use iso_c_binding
    implicit none

    type(sim_library) :: valve_lib, sensor_lib
    
    ! Labels for interoperability
    character(len=32), target :: inputs(2) = ["Temperature", "Pressure   "]
    character(len=32), target :: outputs(1) = ["Flow_Rate  "]
    
    real(c_double) :: in_vals(2) = [25.0, 100.0]
    real(c_double) :: out_vals(1) = [0.0]
    integer(c_int) :: stat

    print *, "--- Starting Integrated Simulation ---"

    if (valve_lib%load("./valve_plugin.so", inputs, outputs) /= 0) stop "Valve load failed"
    if (sensor_lib%load("./sensor_plugin.so", inputs, outputs) /= 0) stop "Sensor load failed"

    stat = valve_lib%update(0.0_c_double, 0.1_c_double, in_vals, out_vals)
    
    ! Use valve output as sensor pressure input
    in_vals(2) = out_vals(1) 
    stat = sensor_lib%update(0.0_c_double, 0.1_c_double, in_vals, out_vals) 
    
    print *, "Final Processed Result: ", out_vals(1)
    
    call valve_lib%finalize()
    call sensor_lib%finalize()
    
    print *, "Simulation finished."

end program
