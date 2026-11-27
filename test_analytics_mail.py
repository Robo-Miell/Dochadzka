import sqlite3
import threading
from datetime import datetime
from types import SimpleNamespace
from quality import analytics_mail as mail


def test_delivery_changes_retry_and_disable(tmp_path, monkeypatch):
    path=tmp_path/'mail.db'
    def db():
        con=sqlite3.connect(path);con.row_factory=sqlite3.Row;return con
    with db() as con:
        con.executescript("""CREATE TABLE jobs(id INTEGER PRIMARY KEY,active INTEGER,order_number TEXT,analytics_recipients TEXT,analytics_last_day TEXT,analytics_last_hash TEXT,analytics_last_sent_at TEXT,analytics_last_error TEXT,analytics_time TEXT,analytics_auto_day TEXT);
        INSERT INTO jobs VALUES(1,1,'TEST','test@example.com','','','','','08:30','');
        CREATE TABLE records(id INTEGER PRIMARY KEY,job_id INTEGER,record_date TEXT,archived INTEGER,checked_items INTEGER);
        """)
    monkeypatch.setattr(mail.legacy,'db',db)
    monkeypatch.setattr(mail,'database_url',lambda:None)
    monkeypatch.setattr(mail.legacy,'get_job',lambda con,jid,*args:dict(con.execute('SELECT * FROM jobs WHERE id=?',(jid,)).fetchone()))
    monkeypatch.setattr(mail.legacy,'record_query',lambda *args:[])
    monkeypatch.setattr(mail.analytics,'build',lambda *args: {})
    monkeypatch.setattr(mail.analytics,'export_pdf',lambda data:b'%PDF-test')
    sent=[]
    host=SimpleNamespace(normalize_reporting_recipients=lambda value:value,microsoft_graph_send_email=lambda *args:sent.append(args))
    run=lambda hour=9,minute=0:mail.send_due(host,datetime(2026,11,28,hour,minute),threading.RLock())
    assert not run()['sent']
    with db() as con:con.execute("INSERT INTO records VALUES(1,1,'2026-11-27',0,100)")
    assert not run(8,29)['sent']
    def fail(*args):raise RuntimeError('Mail unavailable')
    host.microsoft_graph_send_email=fail
    assert run(8,30)['errors']
    host.microsoft_graph_send_email=lambda *args:sent.append(args)
    assert len(run(8,31)['sent'])==1  # Failed delivery retries after scheduled time.
    assert not run()['sent']
    with db() as con:con.execute('UPDATE records SET checked_items=110')
    assert not run(12)['sent']  # Same-day corrections cannot send a second automatic email.
    assert mail.send_due(host,datetime(2026,11,28,7),threading.RLock(),job_id=1,force=True)['sent']
    assert not run(13)['sent']  # Manual delivery cannot reset the automatic guard.
    with db() as con:
        con.execute("UPDATE jobs SET analytics_time='14:00'")
        con.execute('UPDATE records SET archived=1')
    assert not run(15)['sent']  # Changing time cannot reset the guard either.
    with db() as con:
        con.execute("INSERT INTO records VALUES(2,1,'2026-11-28',0,20)")
    assert mail.send_due(host,datetime(2026,11,29,14),threading.RLock())['sent']
    with db() as con:
        con.execute("UPDATE jobs SET analytics_recipients=''")
        con.execute("INSERT INTO records VALUES(3,1,'2026-11-29',0,20)")
    assert not mail.send_due(host,datetime(2026,11,30,14),threading.RLock())['sent']


def test_time_validation():
    import pytest
    for value in ['00:00','08:30','23:59']:
        assert mail.validate_time(value)==value
    for value in ['24:00','8:30','12:60','',None,'abcd']:
        with pytest.raises(ValueError):mail.validate_time(value)


def test_schema_migration_is_repeatable(tmp_path, monkeypatch):
    monkeypatch.setattr(mail.legacy,'DATA_DIR',str(tmp_path))
    monkeypatch.setattr(mail.legacy,'DB_PATH',str(tmp_path/'schema.db'))
    monkeypatch.setattr(mail.legacy,'TEMPLATE_PATH',str(tmp_path/'template.xlsm'))
    monkeypatch.delenv('QUALITY_DATABASE_URL',raising=False)
    monkeypatch.delenv('DATABASE_URL',raising=False)
    mail.legacy.init_db()
    mail.legacy.init_db()
    with mail.legacy.db() as con:
        cols=mail.legacy.table_columns(con,'jobs')
    assert {'analytics_time','analytics_auto_day','analytics_recipients','analytics_last_day','analytics_last_hash','analytics_last_sent_at','analytics_last_error'} <= cols
