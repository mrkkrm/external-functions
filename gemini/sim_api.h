#ifndef SIM_API_H
#define SIM_API_H

#ifdef __cplusplus
extern "C" {
#endif

// Matches sim_api_base.f90 constants
#define SIM_API_VERSION 202601
#define SIM_OK 0
#define SIM_ERROR 1

// The Binary Interface
int init(void** handle, int* api_version);
int update(void* handle, double time, double dt,
           int in_size, const double* inputs,
           int out_size, double* outputs);
int get_state_size(void* handle, int* size);
int pack_state(void* handle, char* buffer);
int unpack_state(void* handle, const char* buffer);
void finalize(void* handle);

#ifdef __cplusplus
}
#endif

#endif
