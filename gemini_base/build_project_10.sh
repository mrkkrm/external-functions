#!/bin/bash

# --- 1. Create sim_api_base.f90 (Unchanged) ---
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

    ! --- 1. The Pure Contract ---
    type, abstract :: sim_component
    contains
        procedure(update_if), deferred :: update
        procedure(close_if),  deferred :: close
    end type

    abstract interface
        subroutine update_if(this, time, dt, inputs, outputs)
            import :: sim_component, c_double
            class(sim_component), intent(inout) :: this
            real(c_double), intent(in) :: time, dt
            real(c_double), intent(in)  :: inputs(:)
            real(c_double), intent(out) :: outputs(:)
        end subroutine
        subroutine close_if(this)
            import :: sim_component
            class(sim_component), intent(inout) :: this
        end subroutine
    end interface

    ! --- 2. The Bridge Mixin (Hides the Magic) ---
    type, abstract, extends(sim_component) :: sim_component_bridge
        type(c_funptr) :: log_cb
    contains
        procedure :: close => default_close
    end type

contains
    subroutine default_close(this)
        class(sim_component_bridge), intent(inout) :: this
    end subroutine
end module sim_api_base
EOF

# --- 2. Create sim_bridge.f90 (Unchanged) ---
cat << 'EOF' > sim_bridge.f90
module sim_bridge
    use iso_c_binding
    use sim_api_base
    implicit none
    
    interface
        function create_instance() bind(c)
            import :: c_ptr
            type(c_ptr) :: create_instance
        end function
    end interface
    
    ! A non-polymorphic container to bridge the c_ptr
    type :: bridge_container
        class(sim_component_bridge), pointer :: ptr => null()
    end type
    
    ! Concrete type for mapping
    type, extends(sim_component_bridge) :: concrete_bridge_type
    contains
        procedure :: update => concrete_update
    end type

contains
    subroutine concrete_update(this, time, dt, inputs, outputs)
        class(concrete_bridge_type), intent(inout) :: this
        real(c_double), intent(in) :: time, dt
        real(c_double), intent(in)  :: inputs(:)
        real(c_double), intent(out) :: outputs(:)
        ! This should never be called, as user implements update
    end subroutine

    ! The actual functions called by host_engine
    function plugin_init(log_cb) bind(c) result(ptr)
        type(c_ptr) :: ptr
        type(c_funptr), value :: log_cb
        type(bridge_container), pointer :: container
        type(c_ptr) :: c_raw_ptr
        type(concrete_bridge_type), pointer :: concrete_ptr
        
        c_raw_ptr = create_instance()
        
        ! Allocate the container
        allocate(container)
        
        ! Map c_ptr to concrete type
        call c_f_pointer(c_raw_ptr, concrete_ptr)
        
        ! Assign to polymorphic pointer in container
        container%ptr => concrete_ptr
        container%ptr%log_cb = log_cb
        
        ! Return the container's address to C
        ptr = c_loc(container)
    end function
    
    function plugin_update(h, t, d, isz, i, osz, o) bind(c)
        integer(c_int) :: plugin_update
        type(c_ptr), value :: h
        real(c_double), value :: t, d
        integer(c_int), value :: isz, osz
        real(c_double), intent(in)  :: i(isz)
        real(c_double), intent(out) :: o(osz)
        type(bridge_container), pointer :: container
        
        ! Map raw c_ptr back to container
        call c_f_pointer(h, container)
        call container%ptr%update(t, d, i, o)
        plugin_update = SIM_OK
    end function

    subroutine plugin_close(h) bind(c)
        type(c_ptr), value :: h
        type(bridge_container), pointer :: container
        
        call c_f_pointer(h, container)
        call container%ptr%close()
        ! Deallocate container
        deallocate(container)
    end subroutine
end module sim_bridge
EOF

# --- 3. Create host_engine.f90 (Unchanged) ---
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

    ! --- OOP Library Wrapper ---
    type :: sim_library
        private
        type(c_ptr) :: lib_handle  = c_null_ptr
        type(c_ptr) :: inst_handle = c_null_ptr
        
        procedure(c_init_if),   pointer, nopass :: p_init   => null()
        procedure(c_update_if), pointer, nopass :: p_update => null()
        procedure(c_close_if),  pointer, nopass :: p_close  => null()
    contains
        procedure :: load
        procedure :: update
        procedure :: finalize
    end type

    ! --- Interfaces matching the C-bridge ---
    abstract interface
        function c_init_if(log_cb) bind(c)
            import :: c_ptr, c_funptr
            type(c_ptr) :: c_init_if
            type(c_funptr), value :: log_cb
        end function
        function c_update_if(h, t, d, isz, i, osz, o) bind(c)
            import :: c_ptr, c_double, c_int
            integer(c_int) :: c_update_if
            type(c_ptr), value :: h
            real(c_double), value :: t, d
            integer(c_int), value :: isz, osz
            real(c_double), intent(in)  :: i(isz)
            real(c_double), intent(out) :: o(osz)
        end function
        subroutine c_close_if(h) bind(c)
            import :: c_ptr
            type(c_ptr), value :: h
        end subroutine
    end interface

contains

    function load(this, filename) result(stat)
        class(sim_library), intent(inout) :: this
        character(len=*), intent(in) :: filename
        integer(c_int) :: stat
        
        this%lib_handle = dlopen(filename // c_null_char, 1)
        if (.not. c_associated(this%lib_handle)) then
            print *, "Error: Could not open ", filename
            stat = SIM_ERROR
            return
        end if
        
        call c_f_procpointer(dlsym(this%lib_handle, "plugin_init"//c_null_char), this%p_init)
        call c_f_procpointer(dlsym(this%lib_handle, "plugin_update"//c_null_char), this%p_update)
        call c_f_procpointer(dlsym(this%lib_handle, "plugin_close"//c_null_char), this%p_close)
        
        this%inst_handle = this%p_init(c_funloc(host_logger))
        stat = SIM_OK
    end function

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

    subroutine finalize(this)
        class(sim_library), intent(inout) :: this
        if (c_associated(this%lib_handle)) then
            call this%p_close(this%inst_handle)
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
        print '(A,I0,A,A)', "LOG [LVL ", level, "]: ", f_msg(1:length)
    end subroutine

end module host_engine
EOF

# --- 4. Create valve_plugin.f90 (Unchanged) ---
cat << 'EOF' > valve_plugin.f90
module valve_plugin
    use sim_api_base
    use iso_c_binding
    implicit none

    ! 1. Extend the mixin
    type, extends(sim_component_bridge) :: valve_t
        real(c_double) :: open_pct = 0.5
    contains
        procedure :: update => valve_update
    end type

contains

    ! 2. Implement physics only
    subroutine valve_update(this, time, dt, inputs, outputs)
        class(valve_t), intent(inout) :: this
        real(c_double), intent(in) :: time, dt
        real(c_double), intent(in)  :: inputs(:)
        real(c_double), intent(out) :: outputs(:)
        
        outputs(1) = inputs(1) * this%open_pct
    end subroutine

    ! 3. Factory function required by the bridge
    function create_instance() bind(c) result(ptr)
        type(c_ptr) :: ptr
        type(valve_t), pointer :: v
        allocate(v)
        ptr = c_loc(v)
    end function

end module valve_plugin
EOF

# --- 5. Create sim_api.h (NEW - C++ Interface) ---
cat << 'EOF' > sim_api.h
#ifndef SIM_API_H
#define SIM_API_H

class ISimComponent {
public:
    virtual ~ISimComponent() {}
    virtual void update(double t, double dt, int isz, const double* i, int osz, double* o) = 0;
};

#endif
EOF

# --- 6. Create sensor_plugin.cpp (FIXED - Uses C++ Header) ---
cat << 'EOF' > sensor_plugin.cpp
#include "sim_api.h"
#include <iostream>
#include <iso646.h>

class Sensor : public ISimComponent {
public:
    double bias = 0.01;
    void update(double t, double dt, int isz, const double* i, int osz, double* o) override {
        if (osz > 0) o[0] = i[0] + bias;
    }
};

// Container to match Fortran side
struct BridgeContainer {
    void* ptr; // Actually polymorphic in Fortran, but pointer size here
};

extern "C" {
    void* plugin_init(void* log_cb) {
        BridgeContainer* container = new BridgeContainer();
        container->ptr = new Sensor();
        return (void*)container;
    }
    
    int plugin_update(void* h, double t, double dt, int isz, const double* i, int osz, double* o) {
        BridgeContainer* container = (BridgeContainer*)h;
        ((ISimComponent*)container->ptr)->update(t, dt, isz, i, osz, o);
        return 0;
    }
    
    void plugin_close(void* h) {
        BridgeContainer* container = (BridgeContainer*)h;
        delete (ISimComponent*)container->ptr;
        delete container;
    }
}
EOF

# --- 7. Create main.f90 (Unchanged) ---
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

    if (valve_lib%load("./valve_plugin.so") /= 0) stop "Valve fail"
    if (sensor_lib%load("./sensor_plugin.so") /= 0) stop "Sensor fail"

    stat = valve_lib%update(time, dt, inputs, outputs)
    stat = sensor_lib%update(time, dt, outputs, outputs) 
    
    print *, "Final Result: ", outputs(1)
    
    call valve_lib%finalize()
    call sensor_lib%finalize()
    print *, "Simulation finished."

end program
EOF

# --- 8. Create Makefile (Unchanged) ---
cat << 'EOF' > Makefile
FC = gfortran
CXX = g++
FFLAGS = -fPIC -O2 -Wall
LDFLAGS = -ldl

all: simulator valve_plugin.so sensor_plugin.so

sim_api_base.o: sim_api_base.f90
	$(FC) $(FFLAGS) -c $< -o $@

sim_bridge.o: sim_bridge.f90 sim_api_base.o
	$(FC) $(FFLAGS) -c $< -o $@

host_engine.o: host_engine.f90 sim_api_base.o
	$(FC) $(FFLAGS) -c $< -o $@

simulator: main.f90 host_engine.o sim_api_base.o
	$(FC) $(FFLAGS) $^ -o $@ $(LDFLAGS)

valve_plugin.so: valve_plugin.f90 sim_bridge.o sim_api_base.o
	$(FC) $(FFLAGS) -shared $^ -o $@

sensor_plugin.so: sensor_plugin.cpp
	$(CXX) $(FFLAGS) -shared $< -o $@

clean:
	rm -f *.o *.mod *.so simulator
EOF

echo "Files updated successfully. Running make..."
make
