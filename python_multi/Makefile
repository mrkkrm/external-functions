
# Adjust these paths if you are using a specific virtual environment or have a custom Python installation
PYTHON_INCLUDES := $(shell python3 -m pybind11 --includes)
PYTHON_LIBS := $(shell python3-config --ldflags --embed)

FC := gfortran
CXX := g++

# FC := ifx
# CXX := icpx

all: sim_app

bridge_multi.cpp.o: bridge_multi.cpp
	$(CXX) -g -rdynamic -O3 -Wall -fPIC $(PYTHON_INCLUDES) -c $< -o $@

bridge_multi.f90.o: bridge_multi.f90
	$(FC) -g -fbacktrace -O3 -Wall -fPIC $(PYTHON_INCLUDES) -c $< -o $@

simulation.f90.o: simulation.f90 bridge_multi.f90.o
	$(FC) -g -fbacktrace -O3 -Wall -fPIC -c $< -o $@

sim_app: bridge_multi.cpp.o simulation.f90.o bridge_multi.f90.o
	$(FC) $^ $(PYTHON_LIBS) -lstdc++ -o $@

clean:
	rm -f *.o *.so *.mod sim_app
	rm -rf __pycache__
