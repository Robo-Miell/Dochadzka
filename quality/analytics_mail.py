"""Previous-day changes trigger a full analytic PDF, independently of daily reports."""
import hashlib
import json
import re
from datetime import datetime, timedelta
from . import analytics, legacy
from .storage import database_url


def fingerprint(records):
    # Raw saved rows avoid transient joins (operator names/job totals) in change detection.
    return hashlib.sha256(json.dumps(records, sort_keys=True, default=str,
                                     ensure_ascii=False).encode('utf-8')).hexdigest()


def validate_time(value):
    value = str(value or "").strip()
    if not re.fullmatch(r"(?:[01]\d|2[0-3]):[0-5]\d", value):
        raise ValueError("Čas odoslania musí byť vo formáte HH:MM")
    return value


def send_due(host, now_local, lock, *, job_id=None, force=False):
    today = now_local.date()
    if force and job_id is None:
        raise ValueError("Manual delivery requires one job")
    day = (today - timedelta(days=1)).isoformat()
    sent, errors = [], []
    with lock, legacy.db() as con:
        ids = [r[0] for r in con.execute("SELECT id FROM jobs WHERE active=1 AND COALESCE(analytics_recipients,'')<>'' ORDER BY id").fetchall()]
    if job_id is not None:
        ids = [jid for jid in ids if jid == job_id]
    for jid in ids:
        try:
            with lock, legacy.db() as con:
                # Serialize cron/fallback workers; acknowledge only successful delivery.
                if database_url():
                    con.execute('SELECT id FROM jobs WHERE id=? FOR UPDATE', (jid,)).fetchone()
                else:
                    con.execute('BEGIN IMMEDIATE')
                job = legacy.get_job(con, jid, True)
                if not job or not job['active'] or not job.get('analytics_recipients'):
                    continue
                if not force:
                    scheduled = validate_time(job.get('analytics_time') or '08:00')
                    if now_local.strftime('%H:%M') < scheduled or job.get('analytics_auto_day') == today.isoformat():
                        continue
                recipients = host.normalize_reporting_recipients(job['analytics_recipients'])
                rows = [dict(r) for r in con.execute('SELECT * FROM records WHERE job_id=? AND record_date=? ORDER BY id', (jid, day)).fetchall()]
                current = fingerprint(rows)
                same_day = job.get('analytics_last_day') == day
                if not force and same_day and job.get('analytics_last_hash') == current:
                    continue
                if not force and not same_day and not any(not r.get('archived') for r in rows):
                    # Baseline lets later insertions/restorations trigger a report.
                    con.execute('UPDATE jobs SET analytics_last_day=?,analytics_last_hash=? WHERE id=?', (day, current, jid))
                    con.commit()
                    continue
                records = legacy.record_query(con, {'id':0,'role':'admin'},
                    {'job_id':[str(jid)], 'date_to':[day], 'record_status':['active']})
                location_name = ''
                if job.get('location_id'):
                    with host.SessionLocal() as session:
                        location = session.get(host.Location, job['location_id'])
                        location_name = location.name if location else ''
                data = analytics.build(job, records, today-timedelta(days=1), 'Celá zákazka / všetky diely', location_name)
                payload = analytics.export_pdf(data)
                filename = f"MIELL_Analytics_{legacy.safe(job['order_number'])}_{day}.pdf"
                host.microsoft_graph_send_email(
                    f"Analytický report – {job['order_number']} – {day}",
                    f"Aktualizovaný analytický report zákazky {job['order_number']} ku dňu {day}.\n"
                    "Obsahuje TOTAL, posledných 30 dní, Pareto a grafy OK/NOK.\n" +
                    ("Odoslané na žiadosť administrátora." if force else "Odoslané na základe nových alebo zmenených údajov za predchádzajúci deň."),
                    [r.strip() for r in recipients.split(',') if r.strip()],
                    [(filename, payload, 'application', 'pdf')])
                con.execute("UPDATE jobs SET analytics_last_day=?,analytics_last_hash=?,analytics_last_sent_at=?,analytics_last_error='' WHERE id=?",
                            (day,current,datetime.utcnow().isoformat(timespec='seconds'),jid))
                if not force:
                    con.execute('UPDATE jobs SET analytics_auto_day=? WHERE id=?',(today.isoformat(),jid))
                con.commit()
                sent.append({'job_id':jid,'date':day})
        except Exception as exc:
            with lock, legacy.db() as con:
                con.execute('UPDATE jobs SET analytics_last_error=? WHERE id=?',(str(exc)[:1500],jid))
                con.commit()
            errors.append({'job_id':jid,'error':str(exc),'type':'analytics'})
    return {'sent':sent,'errors':errors}
