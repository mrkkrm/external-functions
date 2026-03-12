#include <pybind11/embed.h>
#include <pybind11/numpy.h>
#include <iostream>
#include <optional>
#include <algorithm>

namespace py = pybind11;

// Global objects managed via optional to control destruction order
static std::optional<py::scoped_interpreter> guard;
static std::optional<py::object> python_state_object;
static std::optional<py::object> python_update_function;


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
        std::cout << "----------------------------------------" << std::endl;
        std::cout << "--- Python Interpreter Introspection ---" << std::endl;
        std::cout << "----------------------------------------" << std::endl;
        std::cout << "Python Executable: " << py_executable << std::endl;
        std::cout << "Python Version:    " << py_version << std::endl;
        std::cout << "Numpy Version:     " << np_version << std::endl;
        std::cout << "Search Paths (sys.path): " << std::endl;
        for (auto item : py_path) {
            std::cout << "   " << item.cast<std::string>() << std::endl;
        }
        std::cout << "----------------------------------------" << std::endl;
        std::cout << " " << std::endl;
    }

    // ********************************************************
    // Main interface functions to be called from Fortran
    // ********************************************************

    void cpp_initialize_python( const char* py_module_name,       // python module name
                                const char* py_func_initialize,   // python initialization function name
                                const char* py_func_update,       // python transient update function name
                                const char* py_func_finalize,     // python finalization function name
                                const char* py_data_init ) {      // json initialization data

        try {
            if (!guard) guard.emplace();
            py::module_ user_module = py::module_::import(py_module_name);

            cpp_print_interpreter_info();

            python_update_function = user_module.attr(py_func_update);

            if (py::hasattr(user_module, py_func_initialize)){
                python_state_object = user_module.attr(py_func_initialize)(py_data_init);
            }

            std::cout << "[CPP-Bridge] Python initialized for module: " << py_module_name << std::endl;
        } catch (py::error_already_set &e) {
            std::cerr << "[CPP-Bridge] Python Initialization Error: " << e.what() << std::endl;
            exit(1); // TODO: pass error status back to Fortran instead of exiting
        }
    }

    void cpp_update_python(double* inputs, double* outputs, int ni, int no) {
        try {
            // Wrap pointers as views with py::none() as base to prevent copying
            auto py_inputs  = py::array_t<double>({ni}, {sizeof(double)}, inputs,  py::none());
            auto py_outputs = py::array_t<double>({no}, {sizeof(double)}, outputs, py::none());

            // Ensure that py_outputs is writeable
            py_outputs.mutable_unchecked<1>();

            // Call Python: state, inputs, outputs
            (*python_update_function)(*python_state_object, py_inputs, py_outputs);

        } catch (py::error_already_set &e) {
            std::cerr << "[CPP-Bridge] Python Update Error: " << e.what() << std::endl;
            exit(1); // TODO: pass error status back to Fortran instead of exiting
        }
    }

    void cpp_finalize_python() {
        try {
            // 1. Clear Python objects while the interpreter is still alive
            python_state_object.reset();
            python_update_function.reset();

            // 2. Shut down the interpreter
            guard.reset();

            std::cout << "[CPP-Bridge] Python finalized successfully." << std::endl;
        } catch (py::error_already_set &e) {
            std::cerr << "[CPP-Bridge] Finalize Error: " << e.what() << std::endl;
            exit(1); // TODO: pass error status back to Fortran instead of exiting
        }
    }

    // ********************************************************
    // State packing/unpacking functions for checkpointing
    // ********************************************************

    int get_state_size() {
        try {
            py::module_ pickle = py::module_::import("pickle");
            py::bytes serialized = pickle.attr("dumps")(*python_state_object);
            return static_cast<int>(py::len(serialized));
        } catch (py::error_already_set &e) {
            std::cerr << "[CPP-Bridge] Get State Size Error: " << e.what() << std::endl;
            return -1;
        }
    }

    void pack_state(char* buffer, int buffer_size) {
        try {
            py::module_ pickle = py::module_::import("pickle");
            py::bytes serialized = pickle.attr("dumps")(*python_state_object);

            std::string temp = serialized;
            size_t copy_size = std::min((size_t)buffer_size, temp.size());
            std::memcpy(buffer, temp.data(), copy_size);
        } catch (py::error_already_set &e) {
            std::cerr << "[CPP-Bridge] Pack State Error: " << e.what() << std::endl;
        }
    }

    void unpack_state(const char* buffer, int buffer_size) {
        try {
            py::module_ pickle = py::module_::import("pickle");
            py::bytes data(buffer, (size_t)buffer_size);

            // Re-assign the state object from the loaded bytes
            python_state_object = pickle.attr("loads")(data);
        } catch (py::error_already_set &e) {
            std::cerr << "[CPP-Bridge] Unpack State Error: " << e.what() << std::endl;
        }
    }

}
