import os
import sys
import gzip
import sqlite3
import json
import shutil
import argparse

# Add local RAGFlow SDK to path
sys.path.append(os.path.abspath(os.path.join(os.path.dirname(__file__), 'sdk', 'python')))
from ragflow_sdk import RAGFlow

def extract_article_metadata(outline_json):
    """
    Extracts structured article, section, chapter details from outline_json.
    """
    if not outline_json:
        return {}
        
    try:
        outline = outline_json if isinstance(outline_json, list) else json.loads(outline_json)
    except Exception:
        return {}
        
    structure = []
    for node in outline:
        # Extract node details
        role = node.get("role")
        anchor = node.get("anchor")
        text = node.get("text")
        start_char = node.get("start_char")
        end_char = node.get("end_char")
        
        item = {
            "role": role,
            "anchor": anchor,
            "text": text,
            "start_char": start_char,
            "end_char": end_char
        }
        
        # Add quick access properties for articles/clauses/points
        if role == "article":
            # Trying to extract article number if it's an article
            # Typically text is "Điều 1. Phạm vi điều chỉnh"
            if text and text.lower().startswith("điều"):
                parts = text.split(".", 1)
                item["article_number"] = parts[0].replace("Điều", "").replace("điều", "").strip()
        
        structure.append(item)
    
    return {"structure_nodes": structure}

def create_dataset_if_not_exists(ragflow, dataset_name="Vietnamese Law"):
    datasets = ragflow.list_datasets()
    for ds in datasets:
        if ds.name == dataset_name:
            print(f"Dataset '{dataset_name}' already exists (ID: {ds.id})")
            return ds
    print(f"Creating new dataset: '{dataset_name}'")
    return ragflow.create_dataset(dataset_name)

def ingest_document(ragflow, dataset, db_row):
    law_id = db_row['law_id']
    title = db_row['title'] or f"Document {law_id}"
    text_path = db_row['content_text_path']
    
    if not text_path:
        print(f"[{law_id}] No text path, skipping.")
        return
    
    full_text_path = os.path.join(os.path.dirname(__file__), "law", "luat", text_path)
    if not os.path.exists(full_text_path):
        print(f"[{law_id}] File not found: {full_text_path}")
        return
        
    # Unzip .txt.gz
    txt_filename = os.path.basename(full_text_path).replace(".gz", "")
    temp_txt_path = os.path.join(os.path.dirname(__file__), "scratch", txt_filename)
    os.makedirs(os.path.dirname(temp_txt_path), exist_ok=True)
    
    with gzip.open(full_text_path, 'rt', encoding='utf-8') as f_in:
        with open(temp_txt_path, 'w', encoding='utf-8') as f_out:
            shutil.copyfileobj(f_in, f_out)
            
    print(f"[{law_id}] Unzipped to {temp_txt_path}")
    
    # Read outline and fields
    outline_json = db_row.get("outline_json") or db_row.get("structure_map_json")
    structure_meta = extract_article_metadata(outline_json)
    
    law_type = db_row.get("law_type", "")
    document_number = db_row.get("document_number", "")
    
    # Construct canonical citation
    canonical_citation = title
    if law_type and document_number:
         canonical_citation = f"{title} ({document_number})"
         
    # Prepare meta_fields
    meta_fields = {
        "title": title,
        "document_number": document_number,
        "law_type": law_type,
        "organ": db_row.get("organ", ""),
        "issue_date": db_row.get("issue_date", ""),
        "effective_date": db_row.get("effective_date", ""),
        "canonical_citation": canonical_citation,
        "law_id": law_id,
        "language": db_row.get("language", "VN")
    }
    
    if structure_meta and "structure_nodes" in structure_meta:
        # Save as JSON string because meta_fields usually accepts strings/basic types in RAGFlow
        meta_fields["structure_nodes"] = json.dumps(structure_meta["structure_nodes"], ensure_ascii=False)
    
    print(f"[{law_id}] Uploading document to RAGFlow...")
    # Prepare file for upload
    with open(temp_txt_path, 'rb') as f:
        file_content = f.read()
        
    # display_name is title + .txt to help parsers
    display_name = f"{title}.txt".replace("/", "-").replace("\\", "-")
    doc_list = [{"display_name": display_name, "blob": file_content}]
    
    try:
        docs = dataset.upload_documents(doc_list)
        if not docs:
            print(f"[{law_id}] Failed to upload document.")
            return
            
        doc = docs[0]
        print(f"[{law_id}] Uploaded! Document ID: {doc.id}. Updating metadata...")
        
        doc.update({"meta_fields": meta_fields})
        
        print(f"[{law_id}] Metadata updated. Triggering parsing...")
        dataset.async_parse_documents([doc.id])
        
        print(f"[{law_id}] Ingestion complete!")
    except Exception as e:
        print(f"[{law_id}] Error during RAGFlow API call: {e}")
    finally:
        # Cleanup
        if os.path.exists(temp_txt_path):
            os.remove(temp_txt_path)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--test", action="store_true", help="Run ingestion for only 1 specific file (ID 6915)")
    args = parser.parse_args()

    api_key = "ragflow-dinhhung-api-key"
    base_url = "http://127.0.0.1:9380"
    
    print(f"Initializing RAGFlow SDK (URL: {base_url})")
    ragflow = RAGFlow(api_key=api_key, base_url=base_url)
    
    dataset = create_dataset_if_not_exists(ragflow, "Vietnamese Law")
    
    db_path = os.path.join(os.path.dirname(__file__), "law", "luat", "database", "documents.sqlite3")
    print(f"Connecting to DB: {db_path}")
    conn = sqlite3.connect(db_path)
    conn.row_factory = sqlite3.Row
    cursor = conn.cursor()
    
    if args.test:
        print("TEST MODE: Fetching document 6915...")
        cursor.execute("SELECT * FROM documents WHERE law_id = 6915 LIMIT 1")
    else:
        print("PROD MODE: Fetching all documents...")
        cursor.execute("SELECT * FROM documents WHERE content_text_path IS NOT NULL")
        
    rows = cursor.fetchall()
    print(f"Found {len(rows)} documents to process.")
    
    for idx, row in enumerate(rows):
        row_dict = dict(row)
        print(f"\n--- Processing {idx+1}/{len(rows)}: Law ID {row_dict['law_id']} ---")
        ingest_document(ragflow, dataset, row_dict)
        
    conn.close()

if __name__ == "__main__":
    main()
