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
