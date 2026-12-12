"""Load 35B through the existing controller. Never start or stop a miner."""
def load35(panel, miners, model_key, status, reload_engine, restore_power):
    machine = panel.machine
    if panel.pending_login or panel.mode == 'protected':
        raise RuntimeError('請先在電腦確認開機狀態。')
    if not panel.switch.lock.acquire(blocking=False):
        raise RuntimeError('控制台正在切換模式。')
    try:
        machine.cancel.clear()
        if machine.job:
            current = status()
            if machine.profile != model_key:
                raise RuntimeError('其他模型使用中，未變更服務。')
            if current.get('loaded'):
                return
            if current.get('loading') or (current.get('activity') or {}).get('in_flight'):
                raise RuntimeError('模型正在處理請求。')
            reload_engine()
            if not status().get('loaded'):
                raise RuntimeError('模型尚未完成載入。')
        else:
            machine.profile = model_key
            machine.model_ready()
            machine.prepare_model_memory(panel.say)
            machine.shared = bool(miners())
            try:
                machine.start_model(panel.say)
            except Exception:
                machine.shared = False
                raise
        panel.released = False
        panel.events.put(('mode','daily' if miners() else model_key))
        panel.say('35B 已載入，挖礦狀態未變更。')
        restore_power(False)
    finally:
        panel.switch.lock.release()
