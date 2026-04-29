
import os
import sys
import asyncio
import logging

# Set up path
sys.path.append("/ragflow")

from api.db.services.dialog_service import async_chat
from api.db.db_models import Dialog, DB

async def test_retrieval():
    DB.connect()
    # Try to find a dialog
    dialogs = Dialog.select()
    if not dialogs:
        print("No dialogs found")
        return
    
    dia = dialogs[0]
    print(f"Testing dialog: {dia.name} (ID: {dia.id})")
    
    # Mock message
    msg = [{"role": "user", "content": "Luật Đấu thầu 2005"}]
    
    print("Calling async_chat...")
    try:
        async for ans in async_chat(dia, msg, True):
            if isinstance(ans, dict) and "answer" in ans:
                print(f"Delta: {ans['answer']}")
    except Exception as e:
        import traceback
        traceback.print_exc()

if __name__ == "__main__":
    asyncio.run(test_retrieval())
