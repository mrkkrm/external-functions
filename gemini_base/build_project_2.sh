#!/bin/bash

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

    ! --- Abstract Base for Fortran Plugin Users ---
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
int get_state_size(void* handle, int* size);
int pack_state(void* handle, char* buffer);
int unpack_state(void* handle, const char* buffer);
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
        
        ! --- FIXED: Return c_funptr instead of c_ptr ---
        function dlsym(handle, symbol) bind(c, name="dlsym")
            import :: c_funptr, c_char, c_ptr
            type(c_funptr) :: dlsym
            type(c_ptr), value :: handle
            character(kind=c_char), intent(in) :: symbol(*)
        end function
        
        function dlclose(handle) bind(c, name="dlclose")
            import :: c_ptr, c_int
            integer(c_int) :: dlclose
            type(c_ptr), value :: handle
        end function
    end interface

    ! --- Central Logger Implementation ---
    contains
    subroutine host_logger(level, msg_ptr) bind(c)
        integer(c_int), value :: level
        type(c_ptr), value :: msg_ptr
        character(kind=c_char), pointer :: f_msg(:)
        integer :: i, length
        
        ! Determine string length (null terminated)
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
    type, extends(sim_component) :: valve_t
        real(c_double) :: open_pct = 0.5
        type(c_funptr) :: log_cb
    contains
        procedure :: update => valve_update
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

    ! --- Mandatory 'update' (The Bridge) ---
    function update_bridge(h, t, d, isz, i, osz, o) bind(c, name="update")
        integer(c_int) :: update_bridge
        type(c_ptr), value :: h
        real(c_double), value :: t, d
        integer(c_int), value :: isz, osz
        real(c_double) :: i(isz), o(osz)
        type(valve_t), pointer :: v
        
        call c_f_pointer(h, v)
        call v%update(t, d, isz, i, osz, o)
        update_bridge = SIM_OK
    end function

    subroutine valve_update(this, t, dt, isz, inputs, osz, outputs)
        class(valve_t), intent(inout) :: this
        real(c_double), value :: t, dt
        integer(c_int), value :: isz, osz
        real(c_double) :: inputs(isz), outputs(osz)

        ! Logic
        outputs(1) = inputs(1) * this%open_pct
    end subroutine

    ! --- Mandatory 'finalize' ---
    subroutine finalize(handle) bind(c, name="finalize")
        type(c_ptr), value :: handle
        type(valve_t), pointer :: v
        call c_f_pointer(handle, v)
        deallocate(v)
    end subroutine

    ! --- State Persistence Stubs ---
    function get_state_size(h, sz) bind(c, name="get_state_size")
        integer(c_int) :: get_state_size
        type(c_ptr), value :: h
        integer(c_int), intent(out) :: sz
        sz = 0
        get_state_size = SIM_OK
    end function
    
    function pack_state(h, buf) bind(c, name="pack_state")
        integer(c_int) :: pack_state
        type(c_ptr), value :: h
        character(kind=c_char), intent(out) :: buf(*)
        pack_state = SIM_OK
    end function
    
    function unpack_state(h, buf) bind(c, name="unpack_state")
        integer(c_int) :: unpack_state
        type(c_ptr), value :: h
        character(kind=c_char), intent(in) :: buf(*)
        unpack_state = SIM_OK
    end function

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

extern "C" int update(void* handle, double t, double dt, 
                      int isz, const double* i, int osz, double* o) {
    Sensor* s = static_cast<Sensor*>(handle);
    if (osz > 0) o[0] = i[0] + s->bias;
    
    // Example of logging
    if (s->log) s->log(1, "Sensor updated successfully.\0");
    
    return SIM_OK;
}

extern "C" int get_state_size(void* handle, int* size) {
    *size = 0; // No state in this mock
    return SIM_OK;
}

extern "C" int pack_state(void* handle, char* buffer) {
    return SIM_OK;
}

extern "C" int unpack_state(void* handle, const char* buffer) {
    return SIM_OK;
}

extern "C" void finalize(void* handle) {
    delete static_cast<Sensor*>(handle);
}
EOF

# --- 6. Create sdk_validator.f90 ---
cat << 'EOF' > sdk_validator.f90
program sdk_validator
    use iso_c_binding
    use host_engine
    implicit none

    character(len=128) :: lib_path
    type(c_ptr) :: lib_handle, inst_handle
    integer(c_int) :: stat, api_ver, sz
    
    ! --- Procedure Pointers ---
    type(c_funptr) :: fptr
    procedure(init_proc), pointer     :: p_init     => null()
    procedure(update_proc), pointer   :: p_update   => null()
    procedure(finalize_proc), pointer :: p_finalize => null()

    ! --- Interfaces for Dynamic Mapping ---
    abstract interface
        function init_proc(h, ver, log) bind(c)
            import :: c_ptr, c_int, c_funptr
            integer(c_int) :: init_proc
            type(c_ptr), intent(out) :: h
            integer(c_int), intent(out) :: ver
            type(c_funptr), value :: log
        end function
        function update_proc(h, t, d, isz, i, osz, o) bind(c)
            import :: c_ptr, c_double, c_int
            integer(c_int) :: update_proc
            type(c_ptr), value :: h
            real(c_double), value :: t, d
            integer(c_int), value :: isz, osz
            real(c_double) :: i(*), o(*)
        end function
        subroutine finalize_proc(h) bind(c)
            import :: c_ptr
            type(c_ptr), value :: h
        end subroutine
    end interface

    print *, "--- SimSDK Plugin Validator ---"
    call get_command_argument(1, lib_path)
    if (len_trim(lib_path) == 0) then
        print *, "Usage: ./validator ./your_plugin.so"
        stop
    end if

    ! 1. Load the Library
    lib_handle = dlopen(trim(lib_path) // c_null_char, 1)
    if (.not. c_associated(lib_handle)) then
        print *, "ERROR: Could not load library: ", trim(lib_path)
        stop
    end if

    ! 2. Map Symbols
    fptr = dlsym(lib_handle, "init"//c_null_char)
    call c_f_procpointer(fptr, p_init)
    
    fptr = dlsym(lib_handle, "update"//c_null_char)
    call c_f_procpointer(fptr, p_update)
    
    fptr = dlsym(lib_handle, "finalize"//c_null_char)
    call c_f_procpointer(fptr, p_finalize)

    ! 3. Test Initialization
    print *, "Testing init()..."
    stat = p_init(inst_handle, api_ver, c_funloc(host_logger))
    if (stat /= SIM_OK) stop "FAIL: init() returned error."
    print *, "SUCCESS: Instance created."

    ! 4. Test Update
    print *, "Testing update()..."
    block
        real(c_double) :: ins(1) = [100.0], outs(1) = [0.0]
        stat = p_update(inst_handle, 0.0_8, 0.1_8, 1, ins, 1, outs)
        if (stat /= SIM_OK) stop "FAIL: update() returned error."
        print *, "SUCCESS: Update ran. Output: ", outs(1)
    end block

    ! 5. Cleanup
    print *, "Testing finalize()..."
    call p_finalize(inst_handle)
    stat = dlclose(lib_handle)
    
    print *, "--------------------------------"
    print *, "PASSED: Library is API compliant."
end program
EOF

# --- 7. Create main.f90 (FIXED) ---
cat << 'EOF' > main.f90
program sim_main
    use iso_c_binding
    use host_engine
    implicit none

    type(c_ptr) :: lib_h, inst_h
    integer(c_int) :: stat, ver
    real(c_double) :: inputs(1) = [100.0], outputs(1) = [0.0]
    
    ! --- Procedure Pointers ---
    type(c_funptr) :: fptr
    procedure(init_proc), pointer     :: p_init     => null()
    procedure(update_proc), pointer   :: p_update   => null()
    procedure(finalize_proc), pointer :: p_finalize => null()

    abstract interface
        function init_proc(h, ver, log) bind(c)
            import :: c_ptr, c_int, c_funptr
            integer(c_int) :: init_proc
            type(c_ptr), intent(out) :: h
            integer(c_int), intent(out) :: ver
            type(c_funptr), value :: log
        end function
        function update_proc(h, t, d, isz, i, osz, o) bind(c)
            import :: c_ptr, c_double, c_int
            integer(c_int) :: update_proc
            type(c_ptr), value :: h
            real(c_double), value :: t, d
            integer(c_int), value :: isz, osz
            real(c_double) :: i(*), o(*)
        end function
        subroutine finalize_proc(h) bind(c)
            import :: c_ptr
            type(c_ptr), value :: h
        end subroutine
    end interface

    ! --- 1. Load Library ---
    lib_h = dlopen("./valve_plugin.so" // c_null_char, 1)
    if (.not. c_associated(lib_h)) stop "Error loading plugin"
    
    ! --- 2. Map Symbols ---
    ! dlsym now returns c_funptr, which matches c_f_procpointer expectations
    call c_f_procpointer(dlsym(lib_h, "init"//c_null_char), p_init)
    call c_f_procpointer(dlsym(lib_h, "update"//c_null_char), p_update)
    call c_f_procpointer(dlsym(lib_h, "finalize"//c_null_char), p_finalize)

    ! --- 3. Initialize ---
    stat = p_init(inst_h, ver, c_funloc(host_logger))
    print *, "Simulator initialized plugin v", ver

    ! --- 4. Run Loop ---
    stat = p_update(inst_h, 1.0_8, 0.1_8, 1, inputs, 1, outputs)
    print *, "Result: ", outputs(1)
    
    ! --- 5. Cleanup ---
    call p_finalize(inst_h)
    stat = dlclose(lib_h)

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

echo "Files created successfully. Running make..."
make
