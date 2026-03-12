import numpy as np
import json

def initialize(init_data):
    """
    State initialization function

    Args:
        init_data: JSON formatted initialization data

    Returns:
        Arbitrary state data object
    """

    print("*******************************")
    print("*******************************")
    print("Initializing user function")

    # Default state
    state = {
        "mult"        : 1.0,
        "div"         : 1.0,
        "initialized" : True,
        "count"       : -1,
        "old"         : 0
    }

    # Update state from init_data
    state = state | json.loads(init_data)

    # Print state
    print("*******************************")
    print("*******************************")
    print("state = ")
    print(json.dumps(state,indent=2))
    print("*******************************")
    print("*******************************")

    return state

def init_restart():
    return 0

def update(state, inputs, outputs):
    """
    Transient update function

    Args:
        state:   Arbitrary state data object
        inputs:  Numpy array of input data
        outputs: Numpy array of output data
    """

    state["count"] = state["count"] + 1

    outputs[0] = np.sin(inputs[0])
    outputs[1] = np.cos(inputs[0])
    outputs[2] = state["count"]
    outputs[3] = np.sum(inputs)**0.2 #* state["mult"] / state["div"]

    # state["old"] = outputs.copy()
