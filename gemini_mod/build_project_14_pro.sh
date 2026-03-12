#!/bin/bash

# --- 1. Create sim_api.h (Pure C Interface with String Descriptors) ---
cat << 'EOF' > sim_api.h
#ifndef SIM_API_H
#define SIM_API_H

#ifdef __cplusplus
extern "C" {
#endif

/* Interoperable String Descriptor 
 * Represents a string without relying on null-termination.
 */
typedef struct {
    char* data;    /* Pointer to the character array */
    int   length;  /* Length of the string */
} SimString;

/* Plugin Initialization 
 * Now accepts arrays of descriptors for input and output names.
 */
void* plugin_init(void* log_callback, 
                  int num_inputs, const SimString* input_names,
                  int num_outputs, const SimString* output_names);

/* Plugin Update Loop */
int plugin_update(void* handle, double time, double dt, 
                  int num_inputs, const double* inputs, 
                  int num_outputs, double* outputs);

/* Plugin Teardown */
void plugin_finalize(void* handle);

#ifdef __cplusplus
}
#endif

#endif /* SIM_API_H */
EOF

# --- 2. Create sim_api_base.f90 (Pure Fortran Contract) ---
cat << 'EOF' > sim_api_base.f90
module sim_api_base
    use iso_c_binding
    implicit none

    integer(c_int), parameter :: SIM_OK    = 0
    integer(c_int), parameter :: SIM_ERROR = 1

    ! --- String Descriptor for Interop ---
    type, bind(c) :: sim_string
        type(c_ptr)    :: data   = c_null_ptr
        integer(c_int) :: length = 0
    end type
    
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
        function init_if(this, log_cb, in_names, out_names) result(stat)
            import :: sim_component, c_funptr, c_int, sim_string
            class(sim_component), intent(inout) :: this
            type(c_funptr), intent(in) :: log_cb
            type(sim_string), intent(in) :: in_names(:), out_names(:)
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

# --- 3. Create host_engine.f90 (Robust OOP Library Wrapper) ---
cat << 'EOF' > host_engine.f90
module host_engine
    use iso_c_binding
    use sim_api_base
    implicit none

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

    abstract interface
        function c_init_if(log_cb, num_in, in_names, num_out, out_names) bind(c)
            import :: c_ptr, c_funptr, c_int, sim_string
            type(c_ptr) :: c_init_if
            type(c_funptr), value :: log_cb
            integer(c_int), value :: num_in, num_out
            type(sim_string), intent(in) :: in_names(*), out_names(*)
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

    function load(this, filename, in_labels, out_labels) result(stat)
        class(sim_library), intent(inout) :: this
        character(len=*), intent(in) :: filename
        character(len=*), intent(in), target :: in_labels(:), out_labels(:)
        integer(c_int) :: stat
        type(sim_string), allocatable :: c_in(:), c_out(:)
        integer :: i
        
        this%lib_handle = dlopen(filename // c_null_char, 1)
        if (.not. c_associated(this%lib_handle)) then
            print *, "Error: Could not dynamically load ", filename
            stat = SIM_ERROR
            return
        end if
        
        call c_f_procpointer(dlsym(this%lib_handle, "plugin_init" // c_null_char), this%p_init)
        call c_f_procpointer(dlsym(this%lib_handle, "plugin_update" // c_null_char), this%p_update)
        call c_f_procpointer(dlsym(this%lib_handle, "plugin_finalize" // c_null_char), this%p_finalize)
        
        ! Build Descriptor Arrays for Interop
        allocate(c_in(size(in_labels)))
        do i = 1, size(in_labels)
            c_in(i)%data = c_loc(in_labels(i))
            c_in(i)%length = len_trim(in_labels(i))
        end do
        
        allocate(c_out(size(out_labels)))
        do i = 1, size(out_labels)
            c_out(i)%data = c_loc(out_labels(i))
            c_out(i)%length = len_trim(out_labels(i))
        end do
        
        this%inst_handle = this%p_init(c_funloc(host_logger), &
                                       size(c_in, kind=c_int), c_in, &
                                       size(c_out, kind=c_int), c_out)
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

# --- 4. Create valve_plugin.f90 (Fortran Component) ---
cat << 'EOF' > valve_plugin.f90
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
EOF

# --- 5. Create sensor_plugin.c (C Component parsing names) ---
cat << 'EOF' > sensor_plugin.c
#include "sim_api.h"
#include <stdlib.h>
#include <string.h>

typedef struct {
    double bias;
    int    pressure_idx;
} SensorState;

/* Helper to compare a SimString to a C string */
int is_match(SimString s, const char* target) {
    if (s.length != strlen(target)) return 0;
    return strncmp(s.data, target, s.length) == 0;
}

void* plugin_init(void* log_callback, 
                  int num_inputs, const SimString* input_names, 
                  int num_outputs, const SimString* output_names) {
                      
    SensorState* state = (SensorState*)malloc(sizeof(SensorState));
    state->bias = 0.01;
    state->pressure_idx = 0; /* Fallback default */

    /* Scan provided inputs to bind behavior to a specific name */
    for (int i = 0; i < num_inputs; ++i) {
        if (is_match(input_names[i], "Pressure")) {
            state->pressure_idx = i;
            break;
        }
    }
    return state;
}

int plugin_update(void* handle, double time, double dt, 
                  int num_inputs, const double* inputs, 
                  int num_outputs, double* outputs) {
                      
    SensorState* state = (SensorState*)handle;
    
    if (num_outputs > 0 && num_inputs > state->pressure_idx) {
        outputs[0] = inputs[state->pressure_idx] + state->bias;
    }
    return 0; 
}

void plugin_finalize(void* handle) {
    if (handle) free(handle);
}
EOF

# --- 6. Create main.f90 (The Driver) ---
cat << 'EOF' > main.f90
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
EOF

# --- 7. Create Makefile ---
cat << 'EOF' > Makefile
FC = gfortran
CC = gcc
FFLAGS = -fPIC -O2 -Wall
CFLAGS = -fPIC -O2 -Wall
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

sensor_plugin.so: sensor_plugin.c sim_api.h
	$(CC) $(CFLAGS) -shared $< -o $@

clean:
	rm -f *.o *.mod *.so simulator
EOF

echo "Clean architecture restored and string descriptors integrated. Running make..."
make
