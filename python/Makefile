
# Adjust these paths if you are using a specific virtual environment or have a custom Python installation
PYTHON_INCLUDES := $(shell python3 -m pybind11 --includes)
PYTHON_LIBS := $(shell python3-config --ldflags --embed)

FC := gfortran
CXX := g++

# FC := ifx
# CXX := icpx

all: sim_app

bridge.o: bridge.cpp
	$(CXX) -g -rdynamic -O3 -Wall -fPIC $(PYTHON_INCLUDES) -c $< -o $@

python_bridge.o: python_bridge.f90
	$(FC) -g -fbacktrace -O3 -Wall -fPIC $(PYTHON_INCLUDES) -c $< -o $@

simulation.o: simulation.f90 python_bridge.o
	$(FC) -g -fbacktrace -O3 -Wall -fPIC -c $< -o $@

sim_app: bridge.o simulation.o python_bridge.o
	$(FC) $^ $(PYTHON_LIBS) -lstdc++ -o $@

clean:
	rm -f *.o *.so *.mod sim_app







bridge_multi.o: bridge_multi.cpp
	$(CXX) -g -rdynamic -O3 -Wall -fPIC $(PYTHON_INCLUDES) -c $< -o $@
