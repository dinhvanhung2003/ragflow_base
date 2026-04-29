#!/bin/bash
set -e

# Retrieval profile: run API routes and skip task executors.
export RUN_API_SERVER=1
export RUN_TASK_EXECUTOR=0

bash docker/launch_backend_service.sh
