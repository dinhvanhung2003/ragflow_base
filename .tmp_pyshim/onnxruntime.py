"""Minimal onnxruntime shim for non-ONNX test environments."""

from __future__ import annotations


class ExecutionMode:
    ORT_SEQUENTIAL = 0


class SessionOptions:
    def __init__(self):
        self.enable_cpu_mem_arena = False
        self.execution_mode = ExecutionMode.ORT_SEQUENTIAL
        self.intra_op_num_threads = 1
        self.inter_op_num_threads = 1


class RunOptions:
    def add_run_config_entry(self, key: str, value: str) -> None:
        return None


class _Input:
    def __init__(self):
        self.shape = [1, 3, 48, 320]


class InferenceSession:
    def __init__(self, model_file_path, options=None, providers=None, provider_options=None):
        self.model_file_path = model_file_path

    def get_inputs(self):
        return [_Input()]

    def run(self, outputs, input_feed, run_options=None):
        return []
