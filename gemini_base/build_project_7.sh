#!/bin/bash

# --- 1. Create sim_api_base.f90 (OOP Contract) ---
cat << 'EOF' > sim_api_base.f90
module sim_api_base
    use iso_c_binding
    implicit none

    ! --- Constants ---
    integer(c_int), parameter :: SIM_API_VERSION = 202601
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

    ! --- OOP Component Base Type ---
    type, abstract :: sim_component
    contains
        procedure(update_interface), deferred :: update
    end type

    abstract interface
        subroutine update_interface(this, time, dt, inputs, outputs)
            import :: sim_component, c_double
            class(sim_component), intent(inout) :: this
            real(c_double), intent(in)          :: time, dt
            real(c_double), intent(in)          :: inputs(:)
            real(c_double), intent(out)         :: outputs(:)
        end subroutine
    end interface

end module sim_api_base
EOF

# --- 2. Create sim_api.h (C Contract for DLLs) ---
cat << 'EOF' > sim_api.h
#ifndef SIM_API_H
#define SIM_API_H

#include <iso646.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SIM_API_VERSION 202601
#define SIM_OK 0
#define SIM_ERROR 1

typedef void (*logger_t)(int level, const char* message);

// DLLs must expose this function to create the Fortran object
void* create_component(logger_t log_func);
void destroy_component(void* handle);

// DLLs must expose this to bridge to the Fortran OOP update
int update_bridge(void* handle, double time, double dt, 
                  int in_size, const double* inputs, 
                  int out_size, double* outputs);

#ifdef __cplusplus
}
#endif

#endif
EOF

# --- 3. Create host_engine.f90 (The Bridge) ---
cat << 'EOF' > host_engine.f90
module host_engine
    use iso_c_binding
    use sim_api_base
    implicit none

    ! --- Linux dlopen interfaces ---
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

    ! --- OOP Wrapper ---
    type :: sim_library
        private
        type(c_ptr) :: lib_handle  = c_null_ptr
        type(c_ptr) :: inst_handle = c_null_ptr
        procedure(update_bridge_if), pointer, nopass :: p_update => null()
        procedure(destroy_if),       pointer, nopass :: p_destroy => null()
    contains
        procedure :: load
        procedure :: update
        procedure :: finalize
    end type

    abstract interface
        function update_bridge_if(h, t, d, isz, i, osz, o) bind(c)
            import :: c_ptr, c_double, c_int
            integer(c_int) :: update_bridge_if
            type(c_ptr), value :: h
            real(c_double), value :: t, d
            integer(c_int), value :: isz, osz
            real(c_double), intent(in)  :: i(isz)
            real(c_double), intent(out) :: o(osz)
        end function
        subroutine destroy_if(h) bind(c)
            import :: c_ptr
            type(c_ptr), value :: h
        end subroutine
    end interface

contains

    ! --- OO Load Method ---
    function load(this, filename) result(stat)
        class(sim_library), intent(inout) :: this
        character(len=*), intent(in) :: filename
        integer(c_int) :: stat
        type(c_funptr) :: fptr
        
        ! 1. Load Lib
        this%lib_handle = dlopen(filename // c_null_char, 1)
        if (.not. c_associated(this%lib_handle)) then
            print *, "Error: Could not open ", filename
            stat = SIM_ERROR
            return
        end if
        
        ! 2. Link Functions
        call c_f_procpointer(dlsym(this%lib_handle, "update_bridge"//c_null_char), this%p_update)
        call c_f_procpointer(dlsym(this%lib_handle, "destroy_component"//c_null_char), this%p_destroy)
        
        ! 3. Create Instance
        fptr = dlsym(this%lib_handle, "create_component"//c_null_char)
        block
            interface
                function create_c(log) bind(c)
                    import :: c_ptr, c_funptr
                    type(c_ptr) :: create_c
                    type(c_funptr), value :: log
                end function
            end interface
            procedure(create_c), pointer :: p_create
            call c_f_procpointer(fptr, p_create)
            this%inst_handle = p_create(c_funloc(host_logger))
        end block
        
        stat = SIM_OK
    end function

    ! --- OO Update Method ---
    function update(this, time, dt, inputs, outputs) result(stat)
        class(sim_library), intent(inout) :: this
        real(c_double), intent(in) :: time, dt
        real(c_double), intent(in)  :: inputs(:)
        real(c_double), intent(out) :: outputs(:)
        integer(c_int) :: stat
        
        stat = this%p_update(this%inst_handle, time, dt, &
                             size(inputs, kind=c_int), inputs, &
                             size(outputs, kind=c_int), outputs)
    end function

    ! --- OO Finalize ---
    subroutine finalize(this)
        class(sim_library), intent(inout) :: this
        if (c_associated(this%inst_handle)) then
            call this%p_destroy(this%inst_handle)
        end if
        if (c_associated(this%lib_handle)) then
            call dlclose(this%lib_handle)
        end if
    end subroutine

    ! --- Central Logger Implementation ---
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
        print '(A,I0,A,A)', "LOG [LVL ", level, "]: ", f_msg(1:length)
    end subroutine

end module host_engine
EOF

# --- 4. Create valve_plugin.f90 (Novice Friendly) ---
cat << 'EOF' > valve_plugin.f90
module valve_plugin
    use sim_api_base
    use iso_c_binding
    implicit none

    ! User extends the class
    type, extends(sim_component) :: valve_t
        real(c_double) :: open_pct = 0.5
        type(c_funptr) :: log_cb
    contains
        procedure :: update => valve_update
    end type

contains

    subroutine valve_update(this, time, dt, inputs, outputs)
        class(valve_t), intent(inout) :: this
        real(c_double), intent(in) :: time, dt
        real(c_double), intent(in)  :: inputs(:)
        real(c_double), intent(out) :: outputs(:)
        
        ! Easy physics logic
        outputs(1) = inputs(1) * this%open_pct
    end subroutine

    ! --- C Wrapper Logic (Hidden from novice) ---
    function create_component(log) bind(c) result(ptr)
        type(c_ptr) :: ptr
        type(c_funptr), value :: log
        type(valve_t), pointer :: v
        allocate(v)
        v%log_cb = log
        ptr = c_loc(v)
    end function

    subroutine destroy_component(ptr) bind(c)
        type(c_ptr), value :: ptr
        type(valve_t), pointer :: v
        call c_f_pointer(ptr, v)
        deallocate(v)
    end subroutine

    function update_bridge(h, t, d, isz, i, osz, o) bind(c)
        integer(c_int) :: update_bridge
        type(c_ptr), value :: h
        real(c_double), value :: t, d
        integer(c_int), value :: isz, osz
        real(c_double), intent(in)  :: i(isz)
        real(c_double), intent(out) :: o(osz)
        type(valve_t), pointer :: v
        call c_f_pointer(h, v)
        call v%update(t, d, i, o)
        update_bridge = SIM_OK
    end function

end module valve_plugin
EOF

# --- 5. Create sensor_plugin.cpp (C++ Wrapper) ---
cat << 'EOF' > sensor_plugin.cpp
#include "sim_api.h"
#include <iostream>

// User's internal data
class Sensor {
public:
    double bias = 0.01;
    logger_t log = nullptr;
    void update(double t, double dt, int isz, const double* i, int osz, double* o) {
        if (osz > 0) o[0] = i[0] + bias;
        if (log) log(1, "Sensor updated.\0");
    }
};

extern "C" {
    void* create_component(logger_t log) {
        Sensor* s = new Sensor();
        s->log = log;
        return (void*)s;
    }

    void destroy_component(void* handle) {
        delete (Sensor*)handle;
    }

    int update_bridge(void* handle, double t, double dt, int isz, const double* i, int osz, double* o) {
        ((Sensor*)handle)->update(t, dt, isz, i, osz, o);
        return SIM_OK;
    }
}
EOF

# --- 6. Create main.f90 (Now loads Valve and Sensor) ---
cat << 'EOF' > main.f90
program sim_main
    use host_engine
    use iso_c_binding
    implicit none

    type(sim_library) :: valve_lib, sensor_lib
    real(c_double) :: time = 0.0, dt = 0.1
    real(c_double) :: inputs(1) = [100.0], outputs(1) = [0.0]
    integer(c_int) :: stat

    print *, "--- Starting Integrated Simulation ---"

    ! 1. Load Plugins
    if (valve_lib%load("./valve_plugin.so") /= 0) stop "Valve load fail"
    if (sensor_lib%load("./sensor_plugin.so") /= 0) stop "Sensor load fail"

    ! 2. Run simulation step: Inputs -> Valve -> Sensor
    print *, "Running step 1..."
    stat = valve_lib%update(time, dt, inputs, outputs)
    
    print *, "Running step 2..."
    ! Sensor uses output of valve as input
    stat = sensor_lib%update(time, dt, outputs, outputs) 
    
    print *, "Final Result: ", outputs(1)
    
    ! 3. Cleanup
    call valve_lib%finalize()
    call sensor_lib%finalize()
    print *, "Simulation finished."

end program
EOF

# --- 7. Create Makefile ---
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

echo "Files updated successfully. Running make..."
make
