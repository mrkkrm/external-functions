#include <pybind11/embed.h>
#include <pybind11/numpy.h>
#include <iostream>
#include <optional>
#include <algorithm>
#include <vector>

namespace py = pybind11;

// The interpreter must remain global and static
static std::optional<py::scoped_interpreter> py_interpreter{};

// This structure holds the unique data for a single Python component instance
namespace {
struct PythonComponent {
    py::module_          py_module;           // user python module
    py::object           py_func_initialize;  // python initialization function
    py::object           py_func_update;      // python update function
    py::object           py_func_finalize;    // python finalization function
    py::object           py_state_data;       // python state data object
    double*              f_inputs;            // pointer to fortran input data
    double*              f_outputs;           // pointer to fortran output data
    int                  num_inputs;          // number of inputs
    int                  num_outputs;         // number of outputs
    py::array_t<double>  np_inputs;           // numpy array wrapper for inputs
    py::array_t<double>  np_outputs;          // numpy array wrapper for outputs
};
}

extern "C" {

    // Print Python interpreter version information
    void cpp_print_interpreter_info() {
        py::module_ sys = py::module_::import("sys");
        py::module_ np  = py::module_::import("numpy");

        std::string py_executable = sys.attr("executable").cast<std::string>();
        std::string py_version    = sys.attr("version").cast<std::string>();
        std::string np_version    = np.attr("__version__").cast<std::string>();
        py::list    py_path       = sys.attr("path").cast<py::list>();

        std::cout << " " << std::endl;
        std::cout << "-------------------------------------------------------------------------" << std::endl;
        std::cout << "---                  Python Interpreter Introspection                 ---" << std::endl;
        std::cout << "-------------------------------------------------------------------------" << std::endl;
        std::cout << "  Python Executable: " << py_executable << std::endl;
        std::cout << "  Python Version:    " << py_version << std::endl;
        std::cout << "  Numpy Version:     " << np_version << std::endl;
        std::cout << "  Search Paths (sys.path): " << std::endl;
        for (auto item : py_path) {
            std::cout << "     " << item.cast<std::string>() << std::endl;
        }
        std::cout << "-------------------------------------------------------------------------" << std::endl;
        std::cout << " " << std::endl;
    }

    // Initialize the Python interpreter
    int cpp_initialize_interpreter() {
        try {
            if (!py_interpreter) {
                py_interpreter.emplace();
                cpp_print_interpreter_info();
            }
            return 0;
        } catch (py::error_already_set &e) {
            std::cerr << "[PY-BRIDGE-CPP] Python Intepreter Initialization Error: " << e.what() << std::endl;
            return 1;
        }
    }

    // Shutdown the Python interpreter
    int cpp_shutdown_interpreter() {
        try {
            if (py_interpreter) py_interpreter.reset();
            return 0;
        } catch (py::error_already_set &e) {
            std::cerr << "[PY-BRIDGE-CPP] Python Intepreter Shutdown Error: " << e.what() << std::endl;
            return 1;
        }
    }

    // Initialize PythonComponent instance and return the instance handle
    void* cpp_initialize_python( const char*  py_module_name,      // python module name
                                 const char*  py_func_initialize,  // python initialization function name
                                 const char*  py_func_update,      // python transient update function name
                                 const char*  py_func_finalize,    // python finalization function name
                                 const char*  py_state_data,       // json initialization data
                                 const int    num_inputs,          // number of inputs
                                 const int    num_outputs,         // number of outputs
                                 double*      inputs,              // input data (pointer to fortran array)
                                 double*      outputs              // output data (pointer to fortran array)
                               ) {

        try {

            if (cpp_initialize_interpreter() != 0) return nullptr;

            PythonComponent* instance = new PythonComponent();

            instance->py_module = py::module_::import(py_module_name);

            std::cerr << "[PY-BRIDGE-CPP] PythonComponent Python Module Loaded: " << std::endl;
            std::cerr << "[PY-BRIDGE-CPP]   __name__ :: " << instance->py_module.attr("__name__").cast<std::string>() << std::endl;
            std::cerr << "[PY-BRIDGE-CPP]   __file__ :: " << instance->py_module.attr("__file__").cast<std::string>() << std::endl;
            {
                py::object docobj = instance->py_module.attr("__doc__");
                if (!docobj.is_none()) {
                    std::string docstr = docobj.cast<std::string>();
                    if (!docstr.empty()) {
                        std::cerr << "[PY-BRIDGE-CPP]   __doc__  :: " << docstr << std::endl;
                    }
                }
            }
            std::cout << " " << std::endl;

            // Check for optional initialize function, set to py::none() if not found
            if (py::hasattr(instance->py_module, py_func_initialize)) {
                instance->py_func_initialize = instance->py_module.attr(py_func_initialize);
            } else {
                instance->py_func_initialize = py::none();
            }

            // Check for optional finalize function, set to py::none() if not found
            if (py::hasattr(instance->py_module, py_func_finalize)) {
                instance->py_func_finalize = instance->py_module.attr(py_func_finalize);
            } else {
                instance->py_func_finalize = py::none();
            }

            instance->py_func_update = instance->py_module.attr(py_func_update);
            instance->f_inputs       = inputs;
            instance->f_outputs      = outputs;
            instance->num_inputs     = num_inputs;
            instance->num_outputs    = num_outputs;
            instance->py_state_data  = instance->py_func_initialize.is_none() ? py::none() : instance->py_func_initialize(py_state_data);

            // Create numpy array wrappers around the Fortran data pointers with py::none() as base to prevent copying
            instance->np_inputs  = py::array_t<double>({num_inputs }, {sizeof(double)}, inputs,  py::none());
            instance->np_outputs = py::array_t<double>({num_outputs}, {sizeof(double)}, outputs, py::none());

            // Ensure correct mutability for inputs and outputs
            instance->np_inputs.attr("flags").attr("writeable") = false;
            instance->np_outputs.mutable_unchecked<1>();

            // TODO: Consider if CCP should do this or if user does this explicitly in Python init function.
            // TODO: We should probably add np_inputs and np_outputs as arguments to the initialize function.
            // Call the update function once during initialization to allow user to modify state based on initial inputs
            // if (!instance->py_func_update.is_none()) instance->py_func_update(instance->py_state_data, instance->np_inputs, instance->np_outputs);

            // Return the instance pointer as a void* handle to Fortran
            return static_cast<void*>(instance);

        } catch (py::error_already_set &e) {
            std::cerr << "[PY-BRIDGE-CPP] PythonComponent Initialization Error: " << e.what() << std::endl;
            return nullptr;
        }
    }

    // Update PythonComponent instance
    // Note: With this implementation, you can modify but cannot reassign the state data object within the python update function.
    //       If you need to reassign the state data object, return the new state data object from the python update function and
    //       assign it to instance->py_state_data here in cpp_update_python.
    int cpp_update_python(void* handle) {
        try {
            PythonComponent* instance = static_cast<PythonComponent*>(handle);
            if (!instance->py_func_update.is_none()) instance->py_func_update(instance->py_state_data, instance->np_inputs, instance->np_outputs);
            return 0;
        } catch (py::error_already_set &e) {
            std::cerr << "[PY-BRIDGE-CPP] PythonComponent Update Error: " << e.what() << std::endl;
            return 1;
        }
    }

    // Finalize and delete PythonComponent instance
    int cpp_finalize_python(void* handle) {
        try {
            PythonComponent* instance = static_cast<PythonComponent*>(handle);
            if (!instance->py_func_finalize.is_none()) instance->py_func_finalize(instance->py_state_data);
            delete instance;
            std::cout << "[PY-BRIDGE-CPP] Python finalized successfully." << std::endl;
            return 0;
        } catch (py::error_already_set &e) {
            std::cerr << "[PY-BRIDGE-CPP] PythonComponent Finalization Error: " << e.what() << std::endl;
            return 1;
        }
    }


    //******************************************************************************
    //******************************************************************************
    //******************************************************************************
    // WORK IN PROGRESS
    //******************************************************************************
    //******************************************************************************
    //******************************************************************************

    int get_state_size(void* handle) {
        if (!handle) return -1;

        PythonComponent* instance = static_cast<PythonComponent*>(handle);

        try {
            py::module_ pickle = py::module_::import("pickle");
            py::bytes serialized = pickle.attr("dumps")(instance->py_state_data);
            return static_cast<int>(py::len(serialized));
        } catch (py::error_already_set &e) {
            std::cerr << "[PY-BRIDGE-CPP] Get State Size Error: " << e.what() << std::endl;
            return -1;
        }
    }

    void pack_state(void* handle, char* buffer, int buffer_size) {
        if (!handle) return;
        PythonComponent* instance = static_cast<PythonComponent*>(handle);

        try {
            py::module_ pickle = py::module_::import("pickle");
            py::bytes serialized = pickle.attr("dumps")(instance->py_state_data);

            std::string temp = serialized;
            size_t copy_size = std::min((size_t)buffer_size, temp.size());
            std::memcpy(buffer, temp.data(), copy_size);
        } catch (py::error_already_set &e) {
            std::cerr << "[PY-BRIDGE-CPP] Pack State Error: " << e.what() << std::endl;
        }
    }

    void unpack_state(void* handle, const char* buffer, int buffer_size) {
        if (!handle) return;
        PythonComponent* instance = static_cast<PythonComponent*>(handle);

        try {
            py::module_ pickle = py::module_::import("pickle");
            py::bytes data(buffer, (size_t)buffer_size);
            instance->py_state_data = pickle.attr("loads")(data);
        } catch (py::error_already_set &e) {
            std::cerr << "[PY-BRIDGE-CPP] Unpack State Error: " << e.what() << std::endl;
        }
    }


}
