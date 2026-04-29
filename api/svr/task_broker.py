import os
import sys
import time
import uuid
import logging

# Add project root to path
sys.path.append(os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..')))

from api.db.runtime_config import RuntimeConfig
from api.db.services.document_service import DocumentService
from common import settings
from rag.utils.redis_conn import RedisDistributedLock
from common.log_utils import init_root_logger

def update_progress():
    lock_value = str(uuid.uuid4())
    redis_lock = RedisDistributedLock("update_progress", lock_value=lock_value, timeout=60)
    logging.info(f"update_progress lock_value: {lock_value}")
    while True:
        try:
            if redis_lock.acquire():
                DocumentService.update_progress()
                redis_lock.release()
        except Exception:
            logging.exception("update_progress exception")
        time.sleep(6)

if __name__ == '__main__':
    init_root_logger("task_broker")
    settings.init_settings()
    RuntimeConfig.init_env()
    RuntimeConfig.init_config()
    logging.info("Task Broker (Scheduler) started...")
    update_progress()
