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
