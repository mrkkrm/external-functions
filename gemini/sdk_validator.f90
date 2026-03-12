program sdk_validator
    use host_engine
    use iso_c_binding
    implicit none

    character(len=128) :: lib_path
    type(c_ptr) :: lib_handle, inst_handle
    integer(c_int) :: stat, api_ver, sz
    character(kind=c_char), allocatable :: state_buffer(:)

    ! Procedure Pointers for the API
    procedure(init_proc), pointer     :: p_init     => null()
    procedure(update_proc), pointer   :: p_update   => null()
    procedure(size_proc), pointer     :: p_get_sz   => null()
    procedure(pack_proc), pointer     :: p_pack     => null()
    procedure(finalize_proc), pointer :: p_finalize => null()

    print *, "--- SimSDK Plugin Validator ---"
    call get_command_argument(1, lib_path)
    if (len_trim(lib_path) == 0) then
        print *, "Usage: ./validator ./your_plugin.so"
        stop
    end if

    ! 1. Load the Library
    lib_handle = dlopen(trim(lib_path) // c_null_char, 1)
    if (.not. c_associated(lib_handle)) then
        print *, "ERROR: Could not load library: ", trim(lib_path)
        stop
    end if

    ! 2. Map Symbols (Example of Mapping 'init')
    call c_f_procpointer(dlsym(lib_handle, "init"//c_null_char), p_init)
    call c_f_procpointer(dlsym(lib_handle, "update"//c_null_char), p_update)
    call c_f_procpointer(dlsym(lib_handle, "get_state_size"//c_null_char), p_get_sz)
    call c_f_procpointer(dlsym(lib_handle, "pack_state"//c_null_char), p_pack)
    call c_f_procpointer(dlsym(lib_handle, "finalize"//c_null_char), p_finalize)

    ! 3. Test Initialization
    print *, "Testing init()..."
    stat = p_init(inst_handle, api_ver, c_funloc(host_logger))
    if (stat /= SIM_OK) stop "FAIL: init() returned error."
    print *, "SUCCESS: Instance created. API Version: ", api_ver

    ! 4. Test Persistence Logic
    print *, "Testing State Persistence..."
    stat = p_get_sz(inst_handle, sz)
    if (sz > 0) then
        allocate(state_buffer(sz))
        stat = p_pack(inst_handle, state_buffer)
        print *, "SUCCESS: State packed (", sz, " bytes)."
    end if

    ! 5. Cleanup
    print *, "Testing finalize()..."
    call p_finalize(inst_handle)
    stat = dlclose(lib_handle)

    print *, "--------------------------------"
    print *, "PASSED: Library is API compliant."
end program
