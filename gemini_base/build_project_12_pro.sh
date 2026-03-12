#!/bin/bash

# --- 1. Create sim_api.h (The Master C/C++ Interface) ---
cat << 'EOF' > sim_api.h
#ifndef SIM_API_H
#define SIM_API_H

// --- C++ Object-Oriented Interface ---
class ISimComponent {
public:
    virtual ~ISimComponent() = default;
    
    // Lifecycle and computational contract
    virtual int initialize(void* log_callback) = 0;
    virtual int update(double time, double dt, int num_inputs, const double* inputs, int num_outputs, double* outputs) = 0;
    virtual void finalize() = 0;
};

// --- Standardized C-Bridge for the Host Engine ---
extern "C" {
    void* plugin_init(void* log_callback);
    int   plugin_update(void* handle, double time, double dt, int num_inputs, const double* inputs, int num_outputs, double* outputs);
    void  plugin_finalize(void* handle);
}

#endif // SIM_API_H
EOF

# --- 2. Create sim_api_base.f90 (The Master Fortran Interface) ---
cat << 'EOF' > sim_api_base.f90
module sim_api_base
    use iso_c_binding
    implicit none

    integer(c_int), parameter :: SIM_OK    = 0
    integer(c_int), parameter :: SIM_ERROR = 1
    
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
        function init_if(this, log_cb) result(stat)
            import :: sim_component, c_funptr, c_int
            class(sim_component), intent(inout) :: this
            type(c_funptr), intent(in) :: log_cb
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
EOF

# --- 3. Create host_engine.f90 (Cleaned up Dynamic Loading) ---
cat << 'EOF' > host_engine.f90
module host_engine
    use iso_c_binding
    use sim_api_base
    implicit none

    ! --- Linux dlopen definitions ---
    interface
        function dlopen(filename, flags) bind(c, name="dlopen")
            import :: c_ptr, c_char, c_int
            type(c_ptr) :: dlopen
            character(kind=c_char), intent(in) :: filename(*)
            integer(c_int), value :: flags
        end function
        function dlsym(handle, symbol) bind(c, name="dlsym")
            import :: c_funptr, c_char, c_ptr
            type(c_funptr) :: dlsym
            type(c_ptr), value :: handle
            character(kind=c_char), intent(in) :: symbol(*)
        end function
        subroutine dlclose(handle) bind(c, name="dlclose")
            import :: c_ptr
            type(c_ptr), value :: handle
        end subroutine
    end interface

    ! --- Library Management Class ---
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

    ! --- Bridge Interfaces ---
    abstract interface
        function c_init_if(log_cb) bind(c)
            import :: c_ptr, c_funptr
            type(c_ptr) :: c_init_if
            type(c_funptr), value :: log_cb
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

    function load(this, filename) result(stat)
        class(sim_library), intent(inout) :: this
        character(len=*), intent(in) :: filename
        integer(c_int) :: stat
        
        this%lib_handle = dlopen(filename // c_null_char, 1)
        if (.not. c_associated(this%lib_handle)) then
            print *, "Error: Could not dynamically load ", filename
            stat = SIM_ERROR
            return
        end if
        
        ! Map the C-bridge functions
        call c_f_procpointer(dlsym(this%lib_handle, "plugin_init" // c_null_char), this%p_init)
        call c_f_procpointer(dlsym(this%lib_handle, "plugin_update" // c_null_char), this%p_update)
        call c_f_procpointer(dlsym(this%lib_handle, "plugin_finalize" // c_null_char), this%p_finalize)
        
        ! Initialize the plugin instance
        this%inst_handle = this%p_init(c_funloc(host_logger))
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
EOF

# --- 4. Create valve_plugin.f90 (Refactored Fortran Plugin) ---
cat << 'EOF' > valve_plugin.f90
module valve_plugin
    use sim_api_base
    use iso_c_binding
    implicit none

    ! 1. Concrete component extending the pure contract
    type, extends(sim_component) :: valve_t
        real(c_double) :: open_pct
        type(c_funptr) :: log_cb
    contains
        procedure :: initialize => valve_init
        procedure :: update     => valve_update
        procedure :: finalize   => valve_finalize
    end type

contains

    ! --- Contract Implementations ---
    function valve_init(this, log_cb) result(stat)
        class(valve_t), intent(inout) :: this
        type(c_funptr), intent(in)    :: log_cb
        integer(c_int) :: stat
        
        this%log_cb = log_cb
        this%open_pct = 0.5 ! Default state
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
        ! Clean up internal state if necessary
    end subroutine

    ! --- Bridge Export Functions (Called by Host) ---
    function plugin_init(log_callback) bind(c) result(handle)
        type(c_ptr) :: handle
        type(c_funptr), value :: log_callback
        type(valve_t), pointer :: v
        integer(c_int) :: stat
        
        allocate(v)
        stat = v%initialize(log_callback)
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
EOF

# --- 5. Create sensor_plugin.cpp (Refactored C++ Plugin) ---
cat << 'EOF' > sensor_plugin.cpp
#include "sim_api.h"
#include <iostream>

class Sensor : public ISimComponent {
private:
    double bias;
    void* logger;

public:
    int initialize(void* log_callback) override {
        this->logger = log_callback;
        this->bias = 0.01; // Internal setup
        return 0; // SIM_OK
    }

    int update(double time, double dt, int num_inputs, const double* inputs, int num_outputs, double* outputs) override {
        if (num_outputs > 0 && num_inputs > 0) {
            outputs[0] = inputs[0] + bias;
        }
        return 0; // SIM_OK
    }

    void finalize() override {
        // Teardown internal memory/state here
    }
};

// --- Bridge Export Functions (Called by Host) ---
extern "C" {
    void* plugin_init(void* log_callback) {
        Sensor* instance = new Sensor();
        instance->initialize(log_callback);
        return instance;
    }
    
    int plugin_update(void* handle, double time, double dt, int num_inputs, const double* inputs, int num_outputs, double* outputs) {
        ISimComponent* comp = static_cast<ISimComponent*>(handle);
        return comp->update(time, dt, num_inputs, inputs, num_outputs, outputs);
    }
    
    void plugin_finalize(void* handle) {
        ISimComponent* comp = static_cast<ISimComponent*>(handle);
        comp->finalize();
        delete comp;
    }
}
EOF

# --- 6. Create main.f90 (Refactored Execution Sequence) ---
cat << 'EOF' > main.f90
program sim_main
    use host_engine
    use iso_c_binding
    implicit none

    type(sim_library) :: valve_lib, sensor_lib
    real(c_double) :: time = 0.0, dt = 0.1
    real(c_double) :: inputs(1) = [100.0]
    real(c_double) :: outputs(1) = [0.0]
    integer(c_int) :: stat

    print *, "--- Starting Refactored Integrated Simulation ---"

    if (valve_lib%load("./valve_plugin.so") /= 0) stop "Failed to load Valve plugin"
    if (sensor_lib%load("./sensor_plugin.so") /= 0) stop "Failed to load Sensor plugin"

    ! Step 1: Compute Valve Output
    stat = valve_lib%update(time, dt, inputs, outputs)
    
    ! Step 2: Feed Valve Output into Sensor Input
    stat = sensor_lib%update(time, dt, outputs, outputs) 
    
    print *, "Final Processed Result: ", outputs(1)
    
    ! Teardown
    call valve_lib%finalize()
    call sensor_lib%finalize()
    
    print *, "Simulation completed cleanly."

end program
EOF

# --- 7. Create Makefile (Cleaned Up) ---
cat << 'EOF' > Makefile
FC = gfortran
CXX = g++
FFLAGS = -fPIC -O2 -Wall
LDFLAGS = -ldl

all: simulator valve_plugin.so sensor_plugin.so

sim_api_base.o: sim_api_base.f90
	$(FC) $(FFLAGS) -c $< -o $@

host_engine.o: host_engine.f90 sim_api_base.o
	$(FC) $(FFLAGS) -c $< -o $@

simulator: main.f90 host_engine.o sim_api_base.o
	$(FC) $(FFLAGS) $^ -o $@ $(LDFLAGS)

valve_plugin.so: valve_plugin.f90 sim_api_base.o
	$(FC) $(FFLAGS) -shared $^ -o $@

sensor_plugin.so: sensor_plugin.cpp sim_api.h
	$(CXX) $(FFLAGS) -shared $< -o $@

clean:
	rm -f *.o *.mod *.so simulator
EOF

echo "Files heavily refactored and updated successfully. Running make..."
make
