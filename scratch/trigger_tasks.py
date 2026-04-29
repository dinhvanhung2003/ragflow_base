import os
import sys

# Add project root to path
sys.path.append(os.path.abspath(os.path.join(os.path.dirname(__file__))))

from api.db.runtime_config import RuntimeConfig
from api.db.services.document_service import DocumentService
from api.db.services.task_service import queue_tasks
from common import settings
from api.db.db_models import Knowledgebase, Document

def trigger_all():
    print("Initializing settings...")
    settings.init_settings()
    RuntimeConfig.init_env()
    RuntimeConfig.init_config()
    
    kb_name = "Vietnamese Law"
    try:
        kb = Knowledgebase.get(Knowledgebase.name == kb_name)
        print(f"Found Knowledgebase: {kb.name} (ID: {kb.id})")
    except Exception as e:
        print(f"Knowledgebase {kb_name} not found! {e}")
        return

    docs = Document.select().where(Document.kb_id == kb.id)
    print(f"Triggering tasks for {len(docs)} documents...")
    
    for doc in docs:
        try:
            _, doc_obj = DocumentService.get_by_id(doc.id)
            doc_dict = doc_obj.to_dict()
            bucket = kb.id
            name = doc.location
            queue_tasks(doc_dict, bucket, name, 0)
            print(f"Queued: {doc.name}")
        except Exception as e:
            print(f"Failed to queue {doc.name}: {e}")

if __name__ == '__main__':
    trigger_all()
