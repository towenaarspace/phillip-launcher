"""Experimental, local VS only. The Intel host requests inference from the arm64 process."""
import json, logging, os, shutil, socket, struct, subprocess, tempfile, threading
from pathlib import Path

def validate_game(app):
    import hashlib, platform
    exe=Path(app)/'Contents/MacOS/MeleeUnlocked'
    if not app or not exe.is_file() or not os.access(exe,os.X_OK):
        raise ValueError('Choose the standalone MeleeUnlocked.app in Settings.')
    if int(platform.mac_ver()[0].split('.')[0])<15:
        raise ValueError('Melee Unlocked requires macOS 15 or later.')
    # This adapter implements only the calls made by the tested Intel host.
    with exe.open('rb') as stream:
        digest=hashlib.file_digest(stream,'sha256').hexdigest()
    if digest!='311693d5b28a84446df7dae34943bf91a54a9f227ce738ac6df1f6e19dc7ab36':
        raise ValueError('Unsupported game build. Choose the standalone 1.0.19 Mac build supplied locally or switch to Slippi Dolphin.')
    library=exe.parent.parent/'Resources/melee_game.so'
    if not library.is_file():
        raise ValueError('Missing Melee Unlocked Mac game library. Check the game path in Settings.')
    with library.open('rb') as stream:
        if hashlib.file_digest(stream,'sha256').hexdigest()!='893c707fde5865943aba572985c657efc9bcdb3f63948eb88fab063309054d8f':
            raise ValueError('Incompatible game library. Select the corrected Mac 1.0.19 build beside Phillip Launcher.')
    logging.info('Selected Melee Unlocked: %s',exe)
    return exe

def packet(data):
    return struct.pack('<I',len(data))+data

def serve(conn,session,metadata,status):
    import numpy as np
    inputs={i.name:i for i in session.get_inputs()}
    outputs={i.name:i for i in session.get_outputs()}
    types={'tensor(float)':np.float32,'tensor(int32)':np.int32,'tensor(bool)':np.bool_,'tensor(int64)':np.int64}
    with conn.makefile('rb') as reader:
        def take(n):
            if n>16777216: raise ValueError('Invalid tensor size')
            data=reader.read(n)
            if len(data)!=n: raise EOFError
            return data
        def number(): return struct.unpack('<I',take(4))[0]
        def name(): return take(number()).decode()
        if number()!=0: raise ValueError('Invalid handshake')
        conn.sendall(packet(metadata.encode())+struct.pack('<I',len(inputs))+b''.join(packet(k.encode()) for k in inputs))
        status('Unlocked connected · Set P2 to CPU in local VS and choose the selected fighter')
        first=True
        while True:
            if number()!=len(inputs): raise ValueError('Incorrect number of model inputs')
            feed={}
            for _ in inputs:
                key=name()
                desc=inputs[key]
                feed[key]=np.frombuffer(take(number()),dtype=types[desc.type]).reshape(desc.shape)
            if number()!=len(outputs): raise ValueError('Incorrect number of model outputs')
            order=[name() for _ in outputs]
            if set(order)!=set(outputs): raise ValueError('Unexpected model outputs')
            result=session.run(order,feed)
            conn.sendall(b''.join(packet(v.tobytes()) for v in result))
            if first:
                status('Melee Unlocked · Phillip is responding on port 2')
                first=False

def prepare(path,folder,fighter,info):
    import melee, onnxruntime as ort
    options=ort.SessionOptions()
    options.intra_op_num_threads=3
    options.inter_op_num_threads=1
    options.log_severity_level=3
    session=ort.InferenceSession(str(path),options,providers=['CPUExecutionProvider'])
    metadata=session.get_modelmeta().custom_metadata_map['slippi_ai']
    meta=json.loads(metadata)
    cfg=meta['config']
    player=cfg['embed']['player']
    if (meta['format_version']!=1 or meta['batch_size']!=1 or meta['controller']['type'] not in ('default','custom_v1')
        or cfg['embed']['items'].get('type','skip') not in ('flat','skip') or player.get('with_speeds') or player.get('with_controller')
        or cfg['policy'].get('frame_skip',1)!=1 or cfg.get('observation',{}).get('frame_skip',{}).get('skip',0)):
        raise ValueError('This policy needs Slippi Dolphin. Switch back using the game selector.')
    agent=meta.get('agent_config') or {}
    names=agent.get('name') or []
    code=meta.get('name_map',{}).get(names[0],0) if names else 0
    # Unlocked enables its practice slot only for an installed base ("imitation") entry.
    # Inference uses the actual chosen policy and its embedded settings, including rating.
    entry=dict(file='selected.onnx',kind='imitation',character=melee.Character[fighter].value,
               opponents=[melee.Character[o].value for o in info.opponents],delay=info.delay,
               names={str(i):code for i in range(5)},size=info.size,sha256=info.sha256)
    (folder/'selected.onnx').symlink_to(Path(path).resolve())
    (folder/'catalog.json').write_text(json.dumps(dict(version=1,models=[entry])))
    return session,metadata

def run_host(command,folder,session,metadata,stopped,status):
    parent,child=socket.socketpair()
    env={k:v for k,v in os.environ.items() if not k.startswith(('MELEE_','YOUGAME_'))}
    env.update(MELEE_PRO_AI_DIR=str(folder),MELEE_PRO_AI_NO_DOWNLOAD='1',MELEE_PRO_AI_LIGHT='1',
               MELEE_PC_ANY_MODE='1',MELEE_TEST_PC_PORT='1',MELEE_TEST_PRACTICE_GHOST='0',
               PHILLIP_MODEL_FD=str(child.fileno()))
    errors=[]
    def worker():
        with parent:
            try: serve(parent,session,metadata,status)
            except (EOFError,ConnectionError): pass
            except Exception as exc:
                logging.exception('Model connection')
                errors.append(exc)
    with child:
        proc=subprocess.Popen(command,env=env,cwd=folder,pass_fds=(child.fileno(),))
    thread=threading.Thread(target=worker,daemon=True)
    thread.start()
    try:
        while proc.poll() is None:
            if stopped.wait(0.2) or errors:
                proc.terminate()
                try: proc.wait(timeout=3)
                except subprocess.TimeoutExpired: proc.kill()
                break
        rc=proc.wait()
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()
        thread.join(timeout=1)
    if errors: raise errors[0]
    if rc and not stopped.is_set(): raise RuntimeError(f'Melee Unlocked exited ({rc}). See Settings → Launch log.')

def play_unlocked(exe,iso,path,fighter,info,stopped,status):
    source=Path(exe).parent.parent
    if not (source/'Resources/melee_game.so').is_file():
        raise ValueError('Select the MeleeUnlocked.app game in Settings, not its launcher.')
    with tempfile.TemporaryDirectory(prefix='PhillipUnlocked-') as tmp:
        folder=Path(tmp)
        status('Preparing Melee Unlocked and the selected model…')
        session,metadata=prepare(path,folder,fighter,info)
        game=folder/'MeleeUnlocked.app/Contents'
        shutil.copytree(source,game,symlinks=True)
        host=game/'MacOS/MeleeUnlocked'
        if stopped.is_set(): return
        shutil.copy2(Path(__file__).with_name('libonnxruntime.so'),host.parent)
        base=Path.home()/'Library/Application Support/MeleeUnlocked'
        settings=folder/'port-settings.ini'
        if (base/settings.name).is_file(): shutil.copy2(base/settings.name,settings)
        for sub in ('User','CardA','Replays','shaders'): (folder/sub).mkdir()
        if (base/'GC/CardA').is_dir():
            for save in (base/'GC/CardA').glob('*GALE*.gci'):
                if save.is_file() and not save.is_symlink(): shutil.copy2(save,folder/'CardA')
        log=folder/'port.log'
        command=[str(host),'--iso',iso,'--threaded-renderer','--settings-path',str(settings),
                 '--user-dir',str(folder/'User'),'--card-dir',str(folder/'CardA'),'--sys-dir',str(game/'Resources/Sys'),
                 '--replay-dir',str(folder/'Replays'),'--log-file',str(log),'--shader-cache',str(folder/'shaders'),
                 '--vanilla-only']
        if stopped.is_set(): return
        status('Opening Melee Unlocked · choose local VS and set port 2 to CPU')
        try: run_host(command,folder,session,metadata,stopped,status)
        finally:
            if log.is_file():
                for line in log.read_text(errors='replace').splitlines():
                    if 'pro ai:' in line or 'practice test:' in line or 'error:' in line.lower(): logging.info('%s',line[:400])
