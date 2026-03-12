# 1. Compile the Core API (The "Contract")
gfortran -fPIC -c sim_api_base.f90 -o sim_api_base.o

# 2. Build the Fortran Valve Plugin
# We compile the user code and link it into a shared object (.so)
gfortran -fPIC -shared valve_plugin.f90 sim_api_base.o -o valve_plugin.so

# 3. Build the C++ Sensor Plugin
# We use g++ and ensure we include the header directory
g++ -fPIC -shared sensor_plugin.cpp -o sensor_plugin.so

# 4. Build the Main Simulator
# We link the host engine and the main program, adding -ldl for dynamic loading
gfortran -fPIC host_engine.f90 main.f90 sim_api_base.o -o simulator -ldl




# Build Validator
gfortran -fPIC sim_api_base.f90 host_engine.f90 sdk_validator.f90 -o validator -ldl

# Test a plugin
./validator ./valve_plugin.so
