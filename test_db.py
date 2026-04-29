import sqlite3
import json

conn = sqlite3.connect(r'd:\Work\ragfl\ragflow\law\luat\database\documents.sqlite3')
cursor = conn.cursor()
cursor.execute('SELECT * FROM documents LIMIT 1')
columns = [col[0] for col in cursor.description]
row = cursor.fetchone()
d = dict(zip(columns, row))

# try to parse structure_map_json and outline_json if they exist
for k in ['structure_map_json', 'outline_json', 'law_fields_json', 'organ_ids_json', 'signer_ids_json', 'link_downloads_json', 'link_scans_json']:
    if d.get(k):
        try:
            d[k] = json.loads(d[k])
        except Exception:
            pass

with open(r'd:\Work\ragfl\ragflow\test_doc.json', 'w', encoding='utf-8') as f:
    json.dump(d, f, ensure_ascii=False, indent=2)

conn.close()
