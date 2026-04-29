
import os
import sys
import asyncio
import logging

# Set up path
sys.path.append("/ragflow")

from api.db.services.dialog_service import DialogService
from api.db.db_models import Dialog, Knowledgebase, Tenant
from api.db.services.llm_service import LLMBundle
from common.constants import LLMType

async def test_retrieval():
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
    async for ans in DialogService.async_chat(dia, msg, True):
        if isinstance(ans, dict) and "answer" in ans:
            print(f"Delta: {ans['answer']}")
        if isinstance(ans, dict) and ans.get("final"):
            print("FINAL RECEIVED")
            print(f"Answer: {ans['answer']}")

if __name__ == "__main__":
    asyncio.run(test_retrieval())
