#include "sim_api.h"
#include <iostream>

class Sensor {
public:
    double bias = 0.01;
};

extern "C" int init(void** handle, int* api_ver) {
    *handle = new Sensor();
    *api_ver = SIM_API_VERSION;
    return SIM_OK;
}

extern "C" int update(void* handle, double t, double dt,
                      int isz, const double* i, int osz, double* o) {
    Sensor* s = static_cast<Sensor*>(handle);
    if (osz > 0) o[0] = i[0] + s->bias;
    return SIM_OK;
}

extern "C" void finalize(void* handle) {
    delete static_cast<Sensor*>(handle);
}
