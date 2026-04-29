#!/bin/bash
set -e

# Ingestion profile: run API routes and task executors.
export RUN_API_SERVER=1
export RUN_TASK_EXECUTOR=1

# Keep default WS behavior from launch_backend_service.sh (minimum 1)
bash docker/launch_backend_service.sh
