import io
import sqlite3
from types import SimpleNamespace
import pytest
from fastapi import HTTPException
from reportlab.pdfgen import canvas
from quality import job_documents as docs


def test_documents_persist_replace_render_and_access(tmp_path,monkeypatch):
    path=tmp_path/'docs.db'
    def db():
        con=sqlite3.connect(path);con.row_factory=sqlite3.Row;con.execute('PRAGMA foreign_keys=ON');return con
    monkeypatch.setattr(docs.legacy,'db',db)
    with db() as con:
        con.execute('CREATE TABLE jobs(id INTEGER PRIMARY KEY)');con.execute('INSERT INTO jobs VALUES(1)')
    docs.initialize();docs.initialize()
    out=io.BytesIO();c=canvas.Canvas(out);c.drawString(30,700,'Instruction page 1');c.showPage();c.drawString(30,700,'Page 2');c.save()
    docs.save(1,'instruction','návod.pdf',out.getvalue(),5)
    item=docs.listing(1)['documents'][0]
    assert item['pages']==2 and 'content' not in item
    assert docs.render_page(1,'instruction',2,item['revision']).startswith(b'\x89PNG')
    with pytest.raises(HTTPException) as exc:docs.render_page(1,'instruction',3,item['revision'])
    assert exc.value.status_code==404
    image=docs.render_page(1,'instruction',1,item['revision'])
    docs.save(1,'instruction','new.png',image,5)
    assert len(docs.listing(1)['documents'])==1
    with pytest.raises(HTTPException) as exc:docs.render_page(1,'instruction',1,item['revision'])
    assert exc.value.status_code==409
    docs.save(1,'alert','alert.png',image,5)
    assert len(docs.listing(1)['documents'])==2
    with db() as con:con.execute('DELETE FROM jobs WHERE id=1')
    assert not docs.listing(1)['documents']
    job={'active':1,'location_id':3}
    docs.check_access(job,'operator',[3])
    for role,locations,write in [('operator',[4],False),('operator',[3],True)]:
        with pytest.raises(HTTPException) as exc:docs.check_access(job,role,locations,write)
        assert exc.value.status_code==403
    docs.check_access(job,'admin',[],True)
    with pytest.raises(HTTPException):docs.check_access({'active':0,'location_id':3},'operator',[3])


def test_reject_invalid_documents():
    for content in [b'',b'<html>bad</html>',b'%PDF-broken',b'a'*(docs.MAX_BYTES+1)]:
        with pytest.raises(HTTPException):docs.inspect(content)

def test_routes_require_admin_and_assigned_job(tmp_path,monkeypatch):
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from quality import integration
    path=tmp_path/'routes.db'
    def db():
        con=sqlite3.connect(path);con.row_factory=sqlite3.Row;return con
    monkeypatch.setattr(docs.legacy,'db',db)
    with db() as con:con.execute('CREATE TABLE jobs(id INTEGER PRIMARY KEY)');con.execute('INSERT INTO jobs VALUES(1)')
    docs.initialize()
    monkeypatch.setattr(docs.legacy,'get_job',lambda con,jid,*args:{'id':1,'active':1,'location_id':3} if jid==1 else None)
    user=SimpleNamespace(id=9,role='admin')
    host=SimpleNamespace(app=FastAPI(),get_current_user=lambda:user,db=lambda:None,assigned_location_ids=lambda u:[3])
    integration.register(host)
    client=TestClient(host.app)
    out=io.BytesIO();c=canvas.Canvas(out);c.drawString(20,700,'Test');c.save()
    url='/quality/api/jobs/1/documents'
    assert client.put(url+'/instruction',content=out.getvalue(),headers={'X-Filename':'test.pdf'}).status_code==200
    item=client.get(url).json()['documents'][0]
    user.role='operator'
    assert client.get(url).status_code==200
    assert client.put(url+'/instruction',content=out.getvalue()).status_code==403
    page=url+'/instruction/pages/1?revision='+item['revision']
    assert client.get(page).headers['content-type']=='image/png'
    host.assigned_location_ids=lambda u:[4]
    assert client.get(url).status_code==403
    assert client.get(page).status_code==403
    assert client.get('/quality/api/jobs/99/documents').status_code==404
    assert client.get('/quality/job-documents.js').status_code==200
    assert 'no-store' in client.get('/quality/').headers['cache-control']
    assert 'no-store' in client.get('/quality/app.js').headers['cache-control']
