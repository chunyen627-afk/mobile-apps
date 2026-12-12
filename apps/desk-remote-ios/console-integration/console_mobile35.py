"""Validate one paired phone request before handing it to the existing daily switch."""
import os
import time

def confirm_daily(panel, request, miners):
    now = time.time()
    stamp = request.get('at')
    ident = request.get('id')
    if (type(stamp) not in (float, int) or not 0 <= now-stamp < 30
            or type(ident) is not str or len(ident) != 32
            or request.get('action') != 'mobile_daily'
            or request.get('pid') != os.getpid() or panel.mode != request.get('mode')
            or panel.mode not in ('light','mining','ai35','game','quiet','stop')
            or panel.pending_login or panel.changing or panel.switch.lock.locked()
            or not panel.prepared):
        raise RuntimeError('狀態已改變，請重新確認切回日常。')
    seen = {key:t for key,t in getattr(panel,'phone_seen',{}).items() if now-t < 30}
    if ident in seen:
        raise RuntimeError('此切換要求已處理。')
    panel.phone_seen = dict(seen, **{ident:stamp})
    start = request.get('start_mining')
    if type(start) is not bool or start == bool(miners()):
        raise RuntimeError('挖礦狀態已改變，請在手機重新確認。')
    return start
