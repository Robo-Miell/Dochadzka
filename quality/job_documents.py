"""Job instructions and quality alerts stored durably with quality data."""
import base64
import hashlib
import threading
from datetime import datetime, timezone
from fastapi import HTTPException
from . import legacy

KINDS = {'instruction', 'alert'}
MAX_BYTES = 10 * 1024 * 1024
_render_lock = threading.Lock()


def initialize():
    with legacy.db() as con:
        con.execute('''CREATE TABLE IF NOT EXISTS job_documents (
            job_id INTEGER NOT NULL REFERENCES jobs(id) ON DELETE CASCADE,
            kind TEXT NOT NULL, filename TEXT NOT NULL, content_type TEXT NOT NULL,
            content TEXT NOT NULL, size_bytes INTEGER NOT NULL, pages INTEGER NOT NULL,
            revision TEXT NOT NULL, uploaded_at TEXT NOT NULL, uploaded_by INTEGER NOT NULL,
            PRIMARY KEY(job_id,kind))''')
        con.commit()


def check_access(job, role, locations, write=False):
    if not job:raise HTTPException(404,'Zákazka neexistuje')
    if write and role!='admin':raise HTTPException(403,'Len pre administrátora')
    if role!='admin' and (not job['active'] or not job.get('location_id') or job['location_id'] not in locations):
        raise HTTPException(403,'K zákazke nemáš prístup')


def inspect(content):
    import pymupdf
    if not content or len(content)>MAX_BYTES:raise HTTPException(400,'Súbor musí mať najviac 10 MB a nesmie byť prázdny')
    if content.startswith(b'%PDF-'):kind,mime='pdf','application/pdf'
    elif content.startswith(b'\x89PNG\r\n\x1a\n'):kind,mime='png','image/png'
    elif content.startswith(b'\xff\xd8\xff'):kind,mime='jpeg','image/jpeg'
    else:raise HTTPException(400,'Podporované sú PDF, JPG a PNG')
    try:
        with _render_lock, pymupdf.open(stream=content,filetype=kind) as doc:
            if doc.needs_pass or not 1<=len(doc)<=50:raise ValueError()
            for page in doc:
                if page.rect.is_empty or page.rect.is_infinite:raise ValueError()
            return mime,len(doc)
    except Exception:
        raise HTTPException(400,'Súbor je poškodený, chránený heslom alebo má viac než 50 strán')


def save(jid,kind,filename,content,uid):
    mime,pages=inspect(content)
    name=filename.replace('\\','/').split('/')[-1]
    name=''.join(c for c in name if ord(c)>=32)[:180] or 'Dokument'
    revision=hashlib.sha256(content).hexdigest()
    with legacy.db() as con:
        con.execute('''INSERT INTO job_documents(job_id,kind,filename,content_type,content,size_bytes,pages,revision,uploaded_at,uploaded_by)
            VALUES(?,?,?,?,?,?,?,?,?,?) ON CONFLICT(job_id,kind) DO UPDATE SET
            filename=excluded.filename,content_type=excluded.content_type,content=excluded.content,
            size_bytes=excluded.size_bytes,pages=excluded.pages,revision=excluded.revision,
            uploaded_at=excluded.uploaded_at,uploaded_by=excluded.uploaded_by''',
            (jid,kind,name,mime,base64.b64encode(content).decode('ascii'),len(content),pages,revision,datetime.now(timezone.utc).isoformat(),uid))
        con.commit()
    return {'ok':True}


def listing(jid):
    with legacy.db() as con:
        return {'documents':[dict(r) for r in con.execute('SELECT kind,filename,content_type,size_bytes,pages,revision,uploaded_at FROM job_documents WHERE job_id=? ORDER BY kind',(jid,)).fetchall()]}


def render_page(jid,kind,page_number,revision):
    import pymupdf
    with legacy.db() as con:
        row=con.execute('SELECT content,content_type,revision,pages FROM job_documents WHERE job_id=? AND kind=?',(jid,kind)).fetchone()
    if not row:raise HTTPException(404,'Dokument nebol nahraný')
    if revision!=row['revision']:raise HTTPException(409,'Dokument sa zmenil. Zavri náhľad a otvor ho znova.')
    if page_number<1 or page_number>row['pages']:raise HTTPException(404,'Strana neexistuje')
    content=base64.b64decode(row['content'])
    with _render_lock, pymupdf.open(stream=content,filetype={'application/pdf':'pdf','image/png':'png','image/jpeg':'jpeg'}[row['content_type']]) as doc:
        page=doc[page_number-1]
        scale=min(2.5,1800/max(page.rect.width,page.rect.height))
        return page.get_pixmap(matrix=pymupdf.Matrix(scale,scale),alpha=False).tobytes('png')
