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
