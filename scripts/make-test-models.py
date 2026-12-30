"""Writes the small models of the tests to tests/models. Needs: pip install onnx numpy"""
import os
import numpy as np
from onnx import TensorProto as T, checker, helper as h, numpy_helper as nh, save

TARGET = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tests", "models")


def write(name, nodes, inputs, outputs, values=()):
    graph = h.make_graph(nodes, name, inputs, outputs, list(values))
    model = h.make_model(graph, opset_imports=[h.make_opsetid("", 13)], ir_version=8, producer_name="arti-learning")
    checker.check_model(model)
    save(model, os.path.join(TARGET, name + ".onnx"))


# scores = rows * weights + shift, best = the place of the largest score of every row
write(
    "rows",
    [
        h.make_node("Gemm", ["rows", "weights", "shift"], ["scores"]),
        h.make_node("ArgMax", ["scores"], ["best"], axis=1, keepdims=0),
    ],
    [h.make_tensor_value_info("rows", T.FLOAT, ["n", 3])],
    [h.make_tensor_value_info("scores", T.FLOAT, ["n", 2]), h.make_tensor_value_info("best", T.INT64, ["n"])],
    [
        nh.from_array(np.array([[1, 0], [0, 2], [-1, 1]], np.float32), "weights"),
        nh.from_array(np.array([0.5, -1], np.float32), "shift"),
    ],
)

# Every kind of number goes through as it is, and one / zero is there
KINDS = {
    "single": T.FLOAT, "byte": T.UINT8, "shortint": T.INT8, "word": T.UINT16, "smallint": T.INT16,
    "integer": T.INT32, "int64": T.INT64, "boolean": T.BOOL, "double": T.DOUBLE, "cardinal": T.UINT32,
    "qword": T.UINT64,
}
write(
    "kinds",
    [h.make_node("Identity", [k], [k + "_out"]) for k in KINDS]
    + [h.make_node("Reciprocal", ["single"], ["inverse"])],
    [h.make_tensor_value_info(k, t, [2]) for k, t in KINDS.items()],
    [h.make_tensor_value_info(k + "_out", t, [2]) for k, t in KINDS.items()]
    + [h.make_tensor_value_info("inverse", T.FLOAT, [2])],
)

# A text, which the unit does not take
write(
    "text",
    [h.make_node("Identity", ["text"], ["same"])],
    [h.make_tensor_value_info("text", T.STRING, [1])],
    [h.make_tensor_value_info("same", T.STRING, [1])],
)
