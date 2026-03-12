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
