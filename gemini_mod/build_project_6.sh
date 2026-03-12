#!/bin/bash

### This is a tricky compiler error regarding **procedure pointers** and **object-oriented PASS arguments**.
### 
### ### The Issues
### 
### 1. **PASS Argument Mismatch**: The compiler thinks `p_init` (mapped to `init_interface`) should be a type-bound procedure for `sim_component` because of how the pointers are declared. However, `init_interface` is a `bind(c)` interface, not a member of `sim_component`.
### 2. **`dlclose` Signature**: The `dlclose` interface is defined as a `function` returning a `c_int`, but I used it in a `call` statement (treating it as a `subroutine`).
### 
### ### The Fix
### 
### 1. Add `nopass` to the procedure pointers in `sim_library` to tell Fortran these are raw C functions, not methods of the class.
### 2. Fix `dlclose` to be a `subroutine` in the interface block.
### 
### Here is the updated bash script.

# --- 1. Create sim_api_base.f90 ---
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

    ! --- Mandatory Plugin C Interfaces (Contract) ---
    abstract interface
        function init_interface(handle, api_ver, log_func) bind(c)
            import :: c_ptr, c_int, c_funptr
            integer(c_int) :: init_interface
            type(c_ptr), intent(out) :: handle
            integer(c_int), intent(out) :: api_ver
            type(c_funptr), value :: log_func
        end function
    end interface

    abstract interface
        function update_interface(h, time, dt, in_size, inputs, out_size, outputs) bind(c)
            import :: c_ptr, c_double, c_int
            integer(c_int) :: update_interface
            type(c_ptr), value :: h
            real(c_double), value :: time, dt
            integer(c_int), value :: in_size, out_size
            real(c_double), intent(in)  :: inputs(in_size)
            real(c_double), intent(out) :: outputs(out_size)
        end function
    end interface

    abstract interface
        subroutine finalize_interface(handle) bind(c)
            import :: c_ptr
            type(c_ptr), value :: handle
        end subroutine
    end interface

end module sim_api_base
EOF

# --- 2. Create sim_api.h ---
cat << 'EOF' > sim_api.h
#ifndef SIM_API_H
#define SIM_API_H

#ifdef __cplusplus
extern "C" {
#endif

// Constants matching Fortran
#define SIM_API_VERSION 202601
#define SIM_OK 0
#define SIM_ERROR 1

// Logger callback type
typedef void (*logger_t)(int level, const char* message);

// Mandatory API Exported Functions
int init(void** handle, int* api_version, logger_t log_func);
int update(void* handle, double time, double dt, 
           int in_size, const double* inputs, 
           int out_size, double* outputs);
void finalize(void* handle);

#ifdef __cplusplus
}
#endif

#endif
EOF

# --- 3. Create host_engine.f90 (FIXED) ---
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
        
        ! --- FIXED: Defined as a subroutine ---
        subroutine dlclose(handle) bind(c, name="dlclose")
            import :: c_ptr
            type(c_ptr), value :: handle
        end subroutine
    end interface

    ! --- OO Component Wrapper ---
    type :: sim_component
        private
        type(c_ptr) :: lib_handle  = c_null_ptr
        type(c_ptr) :: inst_handle = c_null_ptr
        
        ! --- FIXED: Added nopass to indicate these are raw C functions ---
        procedure(init_interface),     pointer, nopass :: p_init     => null()
        procedure(update_interface),   pointer, nopass :: p_update   => null()
        procedure(finalize_interface), pointer, nopass :: p_finalize => null()
    contains
        procedure :: load     => component_load
        procedure :: update   => component_update
        procedure :: finalize => component_finalize
    end type

    contains

    ! --- OO Load Method ---
    function component_load(this, filename) result(stat)
        class(sim_component), intent(inout) :: this
        character(len=*), intent(in) :: filename
        integer(c_int) :: stat, ver
        type(c_funptr) :: fptr

        ! 1. Open library
        this%lib_handle = dlopen(filename // c_null_char, 1)
        if (.not. c_associated(this%lib_handle)) then
            print *, "Error: Could not open library ", filename
            stat = SIM_ERROR
            return
        end if

        ! 2. Map symbols
        call c_f_procpointer(dlsym(this%lib_handle, "init"//c_null_char), this%p_init)
        call c_f_procpointer(dlsym(this%lib_handle, "update"//c_null_char), this%p_update)
        call c_f_procpointer(dlsym(this%lib_handle, "finalize"//c_null_char), this%p_finalize)

        ! 3. Initialize instance
        stat = this%p_init(this%inst_handle, ver, c_funloc(host_logger))
        if (stat /= SIM_OK .or. ver /= SIM_API_VERSION) then
            print *, "Library initialization failed or version mismatch."
            stat = SIM_ERROR
        end if
    end function

    ! --- OO Update Method ---
    function component_update(this, time, dt, inputs, outputs) result(stat)
        class(sim_component), intent(inout) :: this
        real(c_double), intent(in) :: time, dt
        real(c_double), intent(in)  :: inputs(:)
        real(c_double), intent(out) :: outputs(:)
        integer(c_int) :: stat
        
        stat = this%p_update(this%inst_handle, time, dt, &
                             size(inputs, kind=c_int), inputs, &
                             size(outputs, kind=c_int), outputs)
    end function

    ! --- OO Finalize Method ---
    subroutine component_finalize(this)
        class(sim_component), intent(inout) :: this
        if (c_associated(this%inst_handle)) then
            call this%p_finalize(this%inst_handle)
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

# --- 4. Create valve_plugin.f90 ---
cat << 'EOF' > valve_plugin.f90
module valve_plugin
    use iso_c_binding
    use sim_api_base
    implicit none

    ! --- User's internal data ---
    type :: valve_t
        real(c_double) :: open_pct = 0.5
        type(c_funptr) :: log_cb
    end type

contains

    ! --- Mandatory 'init' ---
    function init(handle, api_ver, log_func) bind(c, name="init")
        integer(c_int) :: init
        type(c_ptr), intent(out) :: handle
        integer(c_int), intent(out) :: api_ver
        type(c_funptr), value :: log_func
        type(valve_t), pointer :: v
        
        allocate(v)
        v%log_cb = log_func
        handle = c_loc(v)
        api_ver = SIM_API_VERSION
        init = SIM_OK
    end function

    ! --- Mandatory 'update' ---
    function update(h, time, dt, in_size, inputs, out_size, outputs) bind(c, name="update")
        integer(c_int) :: update
        type(c_ptr), value :: h
        real(c_double), value :: time, dt
        integer(c_int), value :: in_size, out_size
        real(c_double), intent(in)  :: inputs(in_size)
        real(c_double), intent(out) :: outputs(out_size)
        
        type(valve_t), pointer :: v
        
        call c_f_pointer(h, v)
        
        ! Physics Logic
        outputs(1) = inputs(1) * v%open_pct
        
        update = SIM_OK
    end function

    ! --- Mandatory 'finalize' ---
    subroutine finalize(handle) bind(c, name="finalize")
        type(c_ptr), value :: handle
        type(valve_t), pointer :: v
        call c_f_pointer(handle, v)
        deallocate(v)
    end subroutine

end module valve_plugin
EOF

# --- 5. Create sensor_plugin.cpp ---
cat << 'EOF' > sensor_plugin.cpp
#include "sim_api.h"
#include <iostream>
#include <cstring>

// --- User's internal data ---
class Sensor {
public:
    double bias = 0.01;
    logger_t log = nullptr;
};

// --- Mandatory Functions ---
extern "C" int init(void** handle, int* api_ver, logger_t log_func) {
    Sensor* s = new Sensor();
    s->log = log_func;
    *handle = static_cast<void*>(s);
    *api_ver = SIM_API_VERSION;
    return SIM_OK;
}

extern "C" int update(void* handle, double time, double dt, 
                      int in_size, const double* inputs, int out_size, double* outputs) {
    Sensor* s = static_cast<Sensor*>(handle);
    if (out_size > 0) outputs[0] = inputs[0] + s->bias;
    
    // Example of logging
    if (s->log) s->log(1, "Sensor updated successfully.\0");
    
    return SIM_OK;
}

extern "C" void finalize(void* handle) {
    delete static_cast<Sensor*>(handle);
}
EOF

# --- 6. Create sdk_validator.f90 ---
cat << 'EOF' > sdk_validator.f90
program sdk_validator
    use host_engine
    use iso_c_binding
    implicit none

    character(len=128) :: lib_path
    type(sim_component) :: test_comp
    integer(c_int) :: stat
    real(8) :: time = 0.0, dt = 0.1
    real(8) :: ins(1) = [100.0], outs(1) = [0.0]

    print *, "--- SimSDK Plugin Validator (OO) ---"
    call get_command_argument(1, lib_path)
    if (len_trim(lib_path) == 0) then
        print *, "Usage: ./validator ./your_plugin.so"
        stop
    end if

    ! 1. Load the Library
    print *, "Testing load()..."
    stat = test_comp%load(lib_path)
    if (stat /= 0) stop "FAIL: load() failed."
    print *, "SUCCESS: Instance created."

    ! 2. Test Update
    print *, "Testing update()..."
    stat = test_comp%update(time, dt, ins, outs)
    if (stat /= 0) stop "FAIL: update() failed."
    print *, "SUCCESS: Update ran. Output: ", outs(1)

    ! 3. Cleanup
    print *, "Testing finalize()..."
    call test_comp%finalize()
    
    print *, "--------------------------------"
    print *, "PASSED: Library is API compliant."
end program
EOF

# --- 7. Create main.f90 ---
cat << 'EOF' > main.f90
program sim_main
    use host_engine
    use iso_c_binding
    implicit none

    type(sim_component) :: my_valve
    real(8) :: time = 0.0, dt = 0.1
    real(8) :: inputs(1) = [100.0], outputs(1) = [0.0]
    integer(c_int) :: stat

    ! 1. Load library
    stat = my_valve%load("./valve_plugin.so")
    if (stat /= 0) stop "Failed to load valve plugin."
    print *, "Valve loaded."

    ! 2. Run simulation step
    stat = my_valve%update(time, dt, inputs, outputs)
    print *, "Result: ", outputs(1)
    
    ! 3. Cleanup
    call my_valve%finalize()
    print *, "Simulation finished."

end program
EOF

# --- 8. Create Makefile ---
cat << 'EOF' > Makefile
# --- Compiler Settings ---
FC = gfortran
CXX = g++
FFLAGS = -fPIC -O2 -Wall
LDFLAGS = -ldl

# --- Target Names ---
API_OBJ = sim_api_base.o
HOST_MOD = host_engine.o
VALIDATOR = validator
MAIN_SIM = simulator
FORTRAN_PLUGIN = valve_plugin.so
CPP_PLUGIN = sensor_plugin.so

# --- Build Rules ---

all: $(MAIN_SIM) $(VALIDATOR) $(FORTRAN_PLUGIN) $(CPP_PLUGIN)
	@echo "------------------------------------------------"
	@echo "Build Complete."
	@echo "To Test API: ./validator ./valve_plugin.so"
	@echo "To Run Sim:  ./simulator"
	@echo "------------------------------------------------"

# 1. The Core API (The Contract)
$(API_OBJ): sim_api_base.f90
	$(FC) $(FFLAGS) -c $< -o $@

# 2. The Host Engine (The Library Loader)
$(HOST_MOD): host_engine.f90 $(API_OBJ)
	$(FC) $(FFLAGS) -c $< -o $@

# 3. The Main Simulator (The Production Engine)
$(MAIN_SIM): main.f90 $(HOST_MOD) $(API_OBJ)
	$(FC) $(FFLAGS) $^ -o $@ $(LDFLAGS)

# 4. The SDK Validator (The Support Tool)
$(VALIDATOR): sdk_validator.f90 $(HOST_MOD) $(API_OBJ)
	$(FC) $(FFLAGS) $^ -o $@ $(LDFLAGS)

# 5. The Plugins (The Physics)
$(FORTRAN_PLUGIN): valve_plugin.f90 $(API_OBJ)
	$(FC) $(FFLAGS) -shared $^ -o $@

$(CPP_PLUGIN): sensor_plugin.cpp
	$(CXX) -fPIC -O2 -shared $< -o $@

clean:
	rm -f *.o *.mod *.so $(VALIDATOR) $(MAIN_SIM)

.PHONY: all clean
EOF

echo "Files updated successfully. Running make..."
make
